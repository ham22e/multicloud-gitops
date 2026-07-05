// 최소 워커 서비스
// 주기적으로 백그라운드 작업을 처리하는 샘플 워크로드.
// /metrics 를 노출해 Prometheus가 워커 상태도 관측할 수 있게 합니다.

const express = require("express");
const client = require("prom-client");

const app = express();
const PORT = process.env.PORT || 3001;

const register = new client.Registry();
client.collectDefaultMetrics({ register });

const jobsProcessed = new client.Counter({
  name: "worker_jobs_processed_total",
  help: "워커가 처리한 작업 수",
  registers: [register],
});

// 5초마다 샘플 작업 처리
let count = 0;
setInterval(() => {
  jobsProcessed.inc();
  count += 1;
  console.log(`[worker] job processed, total=${count}`);
}, 5000);

app.get("/healthz", (req, res) => res.status(200).json({ status: "ok" }));
app.get("/metrics", async (req, res) => {
  res.set("Content-Type", register.contentType);
  res.end(await register.metrics());
});

app.listen(PORT, () => console.log(`worker listening on :${PORT}`));
