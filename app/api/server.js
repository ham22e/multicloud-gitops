// ──────────────────────────────────────────────────────────────
// URL 단축 서비스 (api)
//
// 작은 URL 단축 서비스. 주요 특성:
//   - PostgreSQL에 실제 읽기/쓰기
//   - Redis 캐시 (히트율 메트릭 생성)
//   - 명확한 장애 모드 (DB 다운 → 503, 캐시 다운 → graceful degradation, 404)
//   - Prometheus 메트릭으로 모든 동작 관측 가능
//
// 엔드포인트:
//   POST /api/shorten   {url}      → 단축 코드 생성
//   GET  /api/links                → 최근 링크 목록 (프론트 표시용)
//   GET  /:code                    → 캐시→DB 조회 후 원본으로 302 리다이렉트
//   GET  /healthz                  → DB·Redis 상태 점검 (K8s readiness)
//   GET  /metrics                  → Prometheus 스크레이프
// ──────────────────────────────────────────────────────────────

const crypto = require("crypto");
const express = require("express");
const client = require("prom-client");
const { Pool } = require("pg");
const { createClient } = require("redis");

const app = express();
app.use(express.json());
const PORT = process.env.PORT || 3000;
const BASE_URL = process.env.BASE_URL || `http://localhost:${PORT}`;
const CACHE_TTL_SECONDS = 3600;

// ---- Prometheus 메트릭 ----
const register = new client.Registry();
client.collectDefaultMetrics({ register });

const httpRequestDuration = new client.Histogram({
  name: "http_request_duration_seconds",
  help: "HTTP 요청 처리 시간(초)",
  labelNames: ["method", "route", "status"],
  buckets: [0.005, 0.01, 0.05, 0.1, 0.3, 0.5, 1, 2],
  registers: [register],
});
const cacheHits = new client.Counter({
  name: "url_cache_hits_total", help: "Redis 캐시 히트 수", registers: [register],
});
const cacheMisses = new client.Counter({
  name: "url_cache_misses_total", help: "Redis 캐시 미스 수", registers: [register],
});
const redirects = new client.Counter({
  name: "url_redirects_total", help: "성공한 리다이렉트 수", registers: [register],
});
const notFound = new client.Counter({
  name: "url_not_found_total", help: "존재하지 않는 코드 조회(404) 수", registers: [register],
});
const deletes = new client.Counter({
  name: "url_deletes_total", help: "삭제된 링크 수", registers: [register],
});
const dbQueryDuration = new client.Histogram({
  name: "db_query_duration_seconds", help: "DB 쿼리 시간(초)",
  labelNames: ["op"], buckets: [0.001, 0.005, 0.01, 0.05, 0.1, 0.5],
  registers: [register],
});

app.use((req, res, next) => {
  const end = httpRequestDuration.startTimer();
  res.on("finish", () =>
    end({ method: req.method, route: req.route?.path || req.path, status: res.statusCode })
  );
  next();
});

// ---- DB / 캐시 연결 ----
const pool = new Pool({ connectionString: process.env.DATABASE_URL });

let redisReady = false;
const redis = createClient({ url: process.env.REDIS_URL });
redis.on("error", () => { redisReady = false; }); // 캐시 장애는 치명적이지 않게 처리
redis.on("ready", () => { redisReady = true; });

// ---- 헬퍼 ----
function genCode() {
  // base62 7자리
  const alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
  const bytes = crypto.randomBytes(7);
  return Array.from(bytes, (b) => alphabet[b % 62]).join("");
}

async function timedQuery(op, text, params) {
  const end = dbQueryDuration.startTimer({ op });
  try {
    return await pool.query(text, params);
  } finally {
    end();
  }
}

// ---- 엔드포인트 ----
app.post("/api/shorten", async (req, res) => {
  const { url } = req.body || {};
  try {
    new URL(url); // 유효성 검사 (잘못된 URL이면 throw)
  } catch {
    return res.status(400).json({ error: "유효한 url이 필요합니다" });
  }
  try {
    const code = genCode();
    await timedQuery("insert", "INSERT INTO links(code, url) VALUES($1, $2)", [code, url]);
    return res.status(201).json({ code, url, shortUrl: `${BASE_URL}/${code}` });
  } catch (e) {
    return res.status(500).json({ error: "단축 실패", detail: e.message });
  }
});

app.get("/api/links", async (req, res) => {
  try {
    const r = await timedQuery(
      "list",
      "SELECT code, url, hits, created_at FROM links ORDER BY created_at DESC LIMIT 20"
    );
    res.json({ links: r.rows, base: BASE_URL });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

app.delete("/api/links/:code", async (req, res) => {
  const { code } = req.params;
  try {
    const r = await timedQuery("delete", "DELETE FROM links WHERE code=$1", [code]);
    if (r.rowCount === 0) return res.status(404).json({ error: "존재하지 않는 코드" });
    // 캐시 무효화: 안 하면 삭제 후에도 최대 TTL(1h) 동안 리다이렉트가 계속됨
    if (redisReady) { try { await redis.del(`u:${code}`); } catch { /* 무시 */ } }
    deletes.inc();
    return res.status(200).json({ deleted: code });
  } catch (e) {
    return res.status(500).json({ error: "삭제 실패", detail: e.message });
  }
});

app.get("/healthz", async (req, res) => {
  // DB가 죽으면 readiness 실패(503) → K8s가 트래픽 차단, 알림 발동 가능
  try {
    await pool.query("SELECT 1");
  } catch {
    return res.status(503).json({ status: "db-unavailable" });
  }
  return res.status(200).json({ status: "ok", redis: redisReady ? "up" : "down" });
});

app.get("/metrics", async (req, res) => {
  res.set("Content-Type", register.contentType);
  res.end(await register.metrics());
});

// 단축 코드 리다이렉트 (와일드카드는 맨 마지막에)
app.get("/:code", async (req, res) => {
  const { code } = req.params;
  let url = null;

  // 1) 캐시 우선 (Redis 장애 시에도 죽지 않고 DB로 폴백 = graceful degradation)
  if (redisReady) {
    try {
      url = await redis.get(`u:${code}`);
      if (url) cacheHits.inc();
      else cacheMisses.inc();
    } catch { cacheMisses.inc(); }
  } else {
    cacheMisses.inc();
  }

  // 2) 캐시 미스 → DB 조회
  if (!url) {
    try {
      const r = await timedQuery("lookup", "SELECT url FROM links WHERE code=$1", [code]);
      if (r.rowCount === 0) {
        notFound.inc();
        return res.status(404).json({ error: "존재하지 않는 코드" });
      }
      url = r.rows[0].url;
      if (redisReady) {
        try { await redis.set(`u:${code}`, url, { EX: CACHE_TTL_SECONDS }); } catch { /* 무시 */ }
      }
    } catch (e) {
      return res.status(503).json({ error: "조회 불가", detail: e.message });
    }
  }

  // 3) 히트 카운트 증가(비동기, 실패해도 리다이렉트엔 영향 없음)
  timedQuery("hit", "UPDATE links SET hits = hits + 1 WHERE code=$1", [code]).catch(() => {});
  redirects.inc();
  res.redirect(302, url);
});

// ---- 부팅: DB 스키마 준비(재시도 포함) ----
async function initDb(retries = 10) {
  for (let i = 0; i < retries; i++) {
    try {
      await pool.query(`
        CREATE TABLE IF NOT EXISTS links (
          code TEXT PRIMARY KEY,
          url TEXT NOT NULL,
          hits BIGINT NOT NULL DEFAULT 0,
          created_at TIMESTAMPTZ NOT NULL DEFAULT now()
        )`);
      console.log("[api] DB 준비 완료");
      return;
    } catch (e) {
      console.log(`[api] DB 대기 중... (${i + 1}/${retries}) ${e.message}`);
      await new Promise((r) => setTimeout(r, 2000));
    }
  }
  console.error("[api] DB 초기화 실패 — DB 없이 기동(헬스체크 503)");
}

(async () => {
  redis.connect().catch(() => console.log("[api] Redis 연결 실패 — 캐시 없이 동작"));
  // 리스닝을 DB 준비와 분리: DB가 늦거나 불통이어도 서버는 즉시 뜬다.
  // (liveness는 프로세스 생존만, DB 상태는 readiness /healthz가 반영)
  app.listen(PORT, () => console.log(`api(shortener) listening on :${PORT}`));
  initDb().catch(() => {});
})();
