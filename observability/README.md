# 관측성 / SRE

관측 스택. AWS 클러스터(운영 primary)에 설치하며, 동일 구성으로 다른 클라우드에도 이식 가능.

- **values-kube-prometheus-stack.yaml** — Prometheus + Grafana + Alertmanager Helm 값
- **values-loki.yaml** — Loki + Promtail Helm 값
- **k8s/** — 우리 앱의 관측 리소스 (kustomize)
  - `servicemonitor-api.yaml` / `podmonitor-worker.yaml` — 메트릭 수집
  - `prometheusrule-slo.yaml` — SLO 레코딩 룰 + 알림 룰
  - `dashboard-configmap.yaml` — Grafana 대시보드 자동 임포트
- **dashboards/mcgp-overview.json** — 대시보드 원본 JSON
- **slo.md** — SLO 정의·근거
- **install-notes.md** — 설치 + 장애 훈련(Chaos Drill) 가이드

설치/운영은 install-notes.md 참고.
