# 운영 Runbook (SRE)

워크로드: **URL 단축 서비스**. 아래 장애 모드는 실제로 재현 가능하며,
이 중 1개 이상을 실행해 대시보드·알림과 함께 회고를 남깁니다.

## 장애 대응 흐름 (탐지 → 진단 → 복구 → 회고)

### 시나리오 A: DB(Postgres) 다운
- **재현**: `kubectl scale deploy/postgres --replicas=0` (또는 compose에서 postgres 중지)
- **증상**: `/healthz`가 503 반환 → K8s가 파드를 트래픽에서 제외, 단축 생성/조회 실패
- **탐지**: readiness 실패 알림, 에러율 급증
- **복구**: DB 복구 → readiness 회복 확인
- **포인트**: "DB 의존성이 readiness에 반영돼 트래픽이 안전하게 차단됨"

### 시나리오 B: 캐시(Redis) 다운 — graceful degradation
- **재현**: Redis 중지
- **증상**: `url_cache_misses_total` 급증, p95 지연 상승, **그러나 서비스는 계속 동작**
  (캐시 미스 시 DB로 폴백하도록 설계됨)
- **탐지**: 캐시 히트율 대시보드 하락 + 지연 알림
- **복구**: Redis 복구 → 히트율 회복
- **포인트**: "캐시 장애가 전체 장애로 번지지 않는 graceful degradation 설계"

### 시나리오 C: 존재하지 않는 코드 폭증(404)
- **증상**: `url_not_found_total` 급증 (스캐닝/오타/만료 링크)
- **포인트**: 404 비율을 SLI로 모니터링, 임계 초과 시 알림

## SLO
- 가용성(리다이렉트 성공률): 99.5%
- 지연: 리다이렉트 p95 < 300ms
- 관련 메트릭: `url_redirects_total`, `url_not_found_total`,
  `url_cache_hits_total` / `url_cache_misses_total`, `http_request_duration_seconds`
