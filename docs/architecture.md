# 아키텍처

## 데이터 흐름
1. 개발자가 `git push`
2. **GitHub Actions(CI)**: 빌드 → 테스트 → Trivy 스캔 → 이미지 푸시 → 매니페스트 태그 갱신
3. **Git 저장소**가 배포 상태의 단일 진실 공급원(SSOT)
4. **ArgoCD**가 변경을 감지해 AWS 클러스터에 자동 동기화
5. **AWS EKS**에 앱이 배포됨 (Kustomize base 공유 — 동일 매니페스트로 NCP에도 이식 가능)
6. 외부 트래픽은 **ALB**(AWS Load Balancer Controller가 Ingress로 프로비저닝) → frontend로 유입
7. **Prometheus 스택**이 클러스터를 관측, SLO 기반 알림

## 멀티클라우드 추상화 포인트
- Terraform: AWS/NCP를 단일 계약(입출력 통일)으로 추상화 — 네트워크 + 매니지드 K8s + 노드풀
- Kubernetes: `k8s/base` 공통 매니페스트 + overlay로 클라우드별 차이만 분리
  (예: Ingress class — base는 `nginx`(이식 기본값), AWS overlay는 `alb`로 패치)
- 결과: 워크로드 입장에선 "어느 클라우드든 동일하게 동작" → 벤더 락인 없이 이식 가능
- 운영 정책: 멀티클라우드의 목적은 **이식성/락인 회피**이며, 실제 런타임은 **AWS를 primary**로 운영

## 배포 전략 (Progressive Delivery)
- **기본(AWS)**: Kustomize로 렌더된 Deployment를 ArgoCD가 롤링 업데이트.
- **NCP api**: **Argo Rollouts Blue-Green**으로 무중단 배포 + 자동 분석 승격을 구현.
  1. 새 이미지 → preview RS + `api-preview` Service로 신버전만 검증
  2. `prePromotionAnalysis`가 Prometheus로 preview 5xx 에러율을 판정(자동 승격 게이트)
  3. 통과해도 자동 전환하지 않고 `BlueGreenPause` → **수동 promote**로 active 전환
  4. 롤백은 GitOps 정공법: 이미지 태그 커밋 `git revert`(+ `[skip ci]`), `scaleDownDelaySeconds`
     창 안이면 구 RS 재사용으로 즉시 롤백
- 상세: [getting-started.md](getting-started.md) N6 · [install-notes.md](../argocd/install-notes.md) N6
