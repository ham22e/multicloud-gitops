# 관측성 스택 설치 & 운영

> AWS 클러스터(운영 primary)에 설치합니다. 동일 절차로 다른 클라우드 클러스터에도
> 그대로 설치할 수 있습니다(이식 가능한 구성).

> **선행: 워커 노드 3개.** 이 스택은 파드가 많아(operator·prometheus·grafana·alertmanager·
> kube-state-metrics·node-exporter·Loki·promtail) `t3.medium` 파드 상한(노드당 17개)에 걸린다.
> 2노드면 `promtail` 등이 Pending 된다. 실행 중 클러스터는 `aws eks update-nodegroup-config ...
> desiredSize=3` 으로 올리고(EKS 모듈이 desired_size를 ignore_changes로 무시하므로 terraform apply로는
> 안 늘어난다), 신규 생성이면 tfvars `node_desired_size=3` 으로 만든다. (자세한 배경·자리 확보 절차:
> [`docs/getting-started.md`](../docs/getting-started.md) Stage 6)

## 1) Prometheus 스택 설치 (Prometheus + Grafana + Alertmanager)
```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace \
  -f observability/values-kube-prometheus-stack.yaml
```

## 2) Loki 설치 (로그)
```bash
helm install loki grafana/loki-stack \
  -n monitoring --create-namespace \
  -f observability/values-loki.yaml
```
> grafana/loki-stack 사용을 위해: `helm repo add grafana https://grafana.github.io/helm-charts`

## 3) 우리 앱의 관측 리소스 적용 (ServiceMonitor/PodMonitor/Rule/대시보드)
```bash
kubectl apply -k observability/k8s
```
> 또는 ArgoCD Application을 하나 더 만들어 `observability/k8s` 경로를 가리키면
> 이 관측 설정도 GitOps로 관리됩니다. (kube-prometheus-stack 설치가 선행 조건)

## 4) Grafana 접속
```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
# http://localhost:3000  (admin / admin — 데모값, 변경 권장)
# 대시보드: "MCGP — URL 단축 서비스 SRE 개요" 가 자동 임포트됨
```

## 5) Prometheus / Alertmanager 접속
```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090
kubectl -n monitoring port-forward svc/kube-prometheus-stack-alertmanager 9093
# Prometheus → Status > Targets 에서 api/worker가 UP인지 확인
# Prometheus → Alerts 에서 mcgp 알림 룰 로드 확인
```

## 6) 장애 훈련(Chaos Drill) — 알림·대시보드가 실제로 반응하는지 검증

### 드릴 A — DB 다운 → 에러율↑ → MCGPHighErrorRate
```bash
kubectl -n mcgp scale deploy/postgres --replicas=0
# 트래픽 발생기(아래) 돌리며 대시보드 '에러율'·'가용성' 변화 관찰, 알림 발동 확인
kubectl -n mcgp scale deploy/postgres --replicas=1   # 복구
```

### 드릴 B — Redis 다운 → 캐시 히트율↓ → graceful degradation
```bash
kubectl -n mcgp scale deploy/redis --replicas=0
# '캐시 히트율' 게이지 하락 + 'p95 지연' 상승, 그러나 서비스는 계속 동작함을 확인
kubectl -n mcgp scale deploy/redis --replicas=1
```

### 트래픽 발생기 (예: hey)
```bash
# <ingress-host> = ALB DNS. 아래로 확인:
#   kubectl get ingress mcgp -n mcgp -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
# 단축 생성 몇 개 후, 리다이렉트에 부하
hey -z 60s -q 20 http://<ingress-host>/<code>
```

각 드릴 후 `docs/runbook.md`의 "탐지→진단→복구→회고" 흐름으로 회고를 기록하세요.
