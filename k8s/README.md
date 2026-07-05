# Kubernetes 매니페스트

Kustomize 구조:
- `base/`           : 공통 매니페스트 (Deployment, Service 등) — 클라우드 무관
- `overlays/aws/`   : AWS 클러스터 전용 패치 (운영 primary)

→ 공통 `base` + overlay 패치만으로 클라우드 차이를 흡수하는 구조라, 동일 매니페스트를
다른 클라우드(NCP 등)로도 overlay 하나만 추가해 이식할 수 있습니다. 운영은 AWS를 primary로 합니다.

Ingress: base는 `ingressClassName: nginx`(이식 기본값)이고, **AWS overlay는 이를 `alb`로
패치**해 AWS Load Balancer Controller가 ALB를 프로비저닝합니다(EKS 네이티브). 즉 base는
어디서든 ingress-nginx로 동작하고, AWS 운영에서만 ALB로 전환됩니다.
