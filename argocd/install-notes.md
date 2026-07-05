# ArgoCD 설치 & GitOps (AWS primary)

> 운영은 AWS 클러스터를 primary로 합니다. IaC(`infra/`)는 AWS·NCP 동등 계약으로
> 추상화돼 있어, 다른 클라우드로 옮길 때는 해당 클러스터를 `argocd cluster add`로
> 등록하고 overlay/Application을 추가하면 동일하게 동작합니다.

## 1) ArgoCD 설치 (AWS EKS 인클러스터)
```bash
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
# CLI 로그인 (초기 admin 비밀번호 확인)
argocd admin initial-password -n argocd
```

## 2) AWS Load Balancer Controller 설치 (ALB Ingress)
AWS 운영은 `k8s/overlays/aws`에서 Ingress를 `ingressClassName: alb`로 패치한다.
이를 처리할 컨트롤러를 설치한다. IAM 권한(IRSA Role)은 이미 Terraform이 만들어 둔다.

```bash
# 전제: infra/aws apply 완료 → Role ARN / 값들을 terraform output으로 확보
cd infra/aws
LBC_ROLE_ARN=$(terraform output -raw lb_controller_role_arn)
CLUSTER_NAME=$(terraform output -raw cluster_name)
REGION=$(terraform output -raw region)
VPC_ID=$(terraform output -raw vpc_id)
cd -

helm repo add eks https://aws.github.io/eks-charts
helm repo update

# IRSA ServiceAccount: Terraform이 만든 Role ARN을 주입 (컨트롤러가 직접 생성하지 않음)
kubectl create serviceaccount aws-load-balancer-controller -n kube-system
kubectl annotate serviceaccount aws-load-balancer-controller -n kube-system \
  eks.amazonaws.com/role-arn="$LBC_ROLE_ARN"

helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName="$CLUSTER_NAME" \
  --set region="$REGION" \
  --set vpcId="$VPC_ID" \
  --set serviceAccount.create=false \
  --set serviceAccount.name=aws-load-balancer-controller

# 컨트롤러 Ready 확인
kubectl -n kube-system get deploy aws-load-balancer-controller
```
> 서브넷 자동 디스커버리는 VPC public/private 서브넷의 `kubernetes.io/role/elb`·
> `internal-elb` 태그(Terraform이 부여)로 동작하므로 별도 태깅이 필요 없다.
> 다른 클라우드로 이식할 때는 base의 `ingressClassName: nginx`(이식 기본값) 그대로
> ingress-nginx만 설치하면 된다.

## 3) Sealed Secrets 준비
→ ../k8s/SECRETS.md 참고 (SealedSecret 생성 후 오버레이에서 활성화)

## 4) (private 레포) ArgoCD에 Git 자격증명 등록
이 레포가 **private**이면 ArgoCD가 매니페스트를 clone하려면 자격증명이 필요하다.
public 레포면 이 단계는 건너뛴다.

GitOps 원칙상 평문 Secret을 직접 만들지 않고 **SealedSecret으로 암호화해 커밋**한다.
→ 생성 방법은 `../k8s/SECRETS.md` **3)** 참고 (repo PAT sealing + `repository` 라벨 보존).

만든 SealedSecret을 적용하면 controller가 복호화해 ArgoCD가 그 자격증명을 사용한다:
```bash
kubectl apply -f argocd/repo-mcgp-sealed-aws.yaml
```
> SealedSecret은 클러스터별 키로 봉인되므로 repo 자격증명도 클러스터별로 파일을 나눈다:
> AWS는 `repo-mcgp-sealed-aws.yaml`, NCP는 `repo-mcgp-sealed-ncp.yaml`(→ NCP 트랙 N4).
> 이건 "ArgoCD가 Git을 읽기 위한 자격증명" 자체라 부트스트랩 단계에서 한 번은
> `kubectl apply`가 필요하다(이 시점엔 ArgoCD가 아직 이 레포를 못 읽으므로).
> 빠른 로컬 테스트만 할 거면 `argocd repo add <url> --username .. --password ..` 로
> 클러스터에 직접 등록할 수도 있으나, Git에 남지 않으므로 운영에는 비권장.

## 5) GHCR 이미지 접근 (private 패키지)
클러스터(kubelet)가 `ghcr.io` 이미지를 pull한다. 패키지가 private면 둘 중 택1.

**방법 A — 패키지를 public으로 전환 (가장 간단, 데모 권장)**
GHCR 패키지는 레포 가시성과 **별개**다. 첫 CI 빌드로 패키지가 생성된 뒤:
1. GitHub → 프로필(또는 조직) → **Packages** 탭 → `mcgp-api` 선택
2. 우측 **Package settings** → 맨 아래 **Danger Zone** → **Change visibility** → **Public** 선택 후 확인
3. `mcgp-worker`, `mcgp-frontend`도 동일하게 전환 (총 3개)
→ public이면 imagePullSecret 없이 바로 pull된다.

**방법 B — imagePullSecret 사용 (private 유지)**
GitOps 원칙상 평문 대신 **SealedSecret으로 imagePullSecret을 생성해 커밋**한다.
→ 생성 방법은 `../k8s/SECRETS.md` **4)** 참고. overlay `resources`에 추가하면 ArgoCD가 함께 배포한다.

파드가 이 secret을 쓰도록 mcgp 네임스페이스 default ServiceAccount에 연결:
```bash
kubectl patch serviceaccount default -n mcgp \
  -p '{"imagePullSecrets":[{"name":"ghcr-pull"}]}'
```
> 이 SA 연결까지 GitOps로 두려면 base의 ServiceAccount 매니페스트에 `imagePullSecrets`를
> 선언한다. 데모에서는 위 patch 한 줄로 충분하다.

## 6) Application 등록
```bash
# application-aws.yaml의 repoURL을 본인 레포로 교체한 뒤:
kubectl apply -f argocd/application-aws.yaml
```

이후 `git push` 한 번이면 CI가 이미지를 빌드/스캔/푸시하고 매니페스트 태그를
갱신하며, ArgoCD가 이를 감지해 **AWS 클러스터에 자동 배포**합니다.

---

# NCP 트랙 — NKS 배포 + Argo Rollouts Blue-Green

> AWS와 동일한 GitOps 흐름을 NCP NKS에서 재현하고, 마지막에 **api 서비스에 Argo Rollouts
> Blue-Green(자동 분석 + 수동 승격)**까지 검증합니다. IaC(`infra/ncp`)는 이미 apply되어 NKS 클러스터가
> 준비된 전제입니다. `k8s/base`는 공통이고, NCP 차이는 전부 `k8s/overlays/ncp`에 격리됩니다.

## N1) 전제조건 (사용자가 이미/직접 세팅)
- **kubeconfig** — NKS 접속 설정 완료. `kubectl get nodes`로 노드풀 Ready 확인.
- **ALB Ingress Controller** — NCP NKS의 ALB Ingress Controller 사용(`ingressClassName: alb`,
  `alb.ingress.kubernetes.io/*` 어노테이션). overlay Ingress를 sync하면 NCP Load Balancer가 생성됩니다.
- **TLS 인증서** — cert-manager가 아니라 **NCP Certificate Manager**에 인증서를 미리 올리고, 그
  번호를 `k8s/overlays/ncp/kustomization.yaml`의 `alb.ingress.kubernetes.io/ssl-certificate-no`에
  반영합니다(예: `<SSL_CERT_NO>` → 본인 인증서 번호로 교체). TLS는 ALB에서 종단됩니다.

## N2) out-of-band 애드온 설치 (ArgoCD로 자기관리 부적합 → 부트스트랩)
```bash
# Sealed Secrets 컨트롤러 (NCP 클러스터 전용 키 생성)
helm repo add sealed-secrets https://bitnami.github.io/sealed-secrets
helm install sealed-secrets sealed-secrets/sealed-secrets -n kube-system

# Argo Rollouts 컨트롤러 + kubectl 플러그인
kubectl create namespace argo-rollouts
kubectl apply -n argo-rollouts -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
# 플러그인: https://argoproj.github.io/argo-rollouts/installation/#kubectl-plugin-installation

# ArgoCD (NKS 인클러스터)
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# 관측성 전체 재현 (기존 values 재사용)
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace -f observability/values-kube-prometheus-stack.yaml
helm repo add grafana https://grafana.github.io/helm-charts
helm install loki grafana/loki-stack -n monitoring -f observability/values-loki.yaml
# ServiceMonitor/PrometheusRule/대시보드 적용 (AWS와 동일 매니페스트)
kubectl apply -k observability/k8s
```
> AnalysisTemplate(`k8s/overlays/ncp/analysis-template.yaml`)이 인클러스터 Prometheus를 쿼리하므로
> **관측성 스택을 먼저 설치**해야 Blue-Green 자동 분석이 동작합니다. AnalysisTemplate의 Prometheus
> `address`는 릴리스명/네임스페이스(`monitoring`)에 맞게 확인하세요.

## N3) Sealed Secrets 재봉인 (NCP 키)
SealedSecret은 클러스터별 키로 암호화됩니다. `k8s/overlays/ncp/`의 `sealed-secret.yaml`·
`ghcr-pull-sealed.yaml`은 **NCP 클러스터 키로 봉인**되어 있어야 합니다. 다른 클러스터에서
가져왔거나 키가 바뀌었다면 재봉인하세요. → `../k8s/SECRETS.md` **"NCP 트랙 재봉인"** 참고.

GHCR imagePullSecret을 파드가 쓰도록 mcgp 네임스페이스 default SA에 연결:
```bash
kubectl patch serviceaccount default -n mcgp \
  -p '{"imagePullSecrets":[{"name":"ghcr-pull"}]}'
```

## N4) ArgoCD Git 자격증명 (private 레포)
`../k8s/SECRETS.md` **3)** 절차를 NCP 클러스터에서 수행해 만든 `repo-mcgp-sealed-ncp.yaml`을 적용:
```bash
kubectl apply -f argocd/repo-mcgp-sealed-ncp.yaml
```

## N5) Application 등록 → NCP LB까지 GitOps로 배포
```bash
# application-ncp.yaml의 repoURL을 본인 레포로 교체한 뒤:
kubectl apply -f argocd/application-ncp.yaml
```
이 Application이 `k8s/overlays/ncp` 전체(앱 + TLS Ingress → **NCP Load Balancer** + api Rollout +
preview Service + AnalysisTemplate)를 동기화합니다. sync 후:
```bash
kubectl get ingress -n mcgp           # NCP LB 공인 IP 확인 → ncp.example.com A레코드 매핑
kubectl argo rollouts get rollout api -n mcgp   # Rollout 상태(Healthy) 확인
```

## N6) Blue-Green 배포: 승격(promote)과 롤백(rollback)

api는 Argo Rollouts Blue-Green이다. `autoPromotionEnabled: false` + `prePromotionAnalysis`라,
분석이 통과해도 **자동 전환되지 않고 `BlueGreenPause`로 멈춰 수동 승격을 기다린다.**

### 새 버전 배포
1. 코드 변경 후 `git push`(또는 Actions `Run workflow` → target `ncp`/`both`) → CI가 이미지
   빌드·스캔·푸시하고 `k8s/overlays/ncp` 태그를 SHA로 갱신 커밋.
2. ArgoCD가 감지해 Rollout 업데이트 → **preview RS 생성**, `api-preview` Service로 신버전만 검증 가능.
3. `prePromotionAnalysis`가 Prometheus에서 preview(`service="api-preview"`) 5xx 에러율을 자동 판정
   (약 60~120초). 진행 관찰:
```bash
kubectl argo rollouts get rollout api -n mcgp --watch
```

### 승격 (수동)
분석 통과 후 Rollout은 `Paused (BlueGreenPause)`로 멈춘다. 수동으로 승격한다:
```bash
kubectl argo rollouts promote api -n mcgp     # active(api) Service를 신버전으로 전환
```
구 RS는 `scaleDownDelaySeconds`(현재 600초) 동안 유지되어 즉시 롤백 창이 열린다.

### 롤백
auto-sync `selfHeal: true` 환경이므로 imperative 명령과 git 상태의 관계에 주의한다.

- **승격 전 거부**(분석 실패 또는 수동 중단):
  ```bash
  kubectl argo rollouts abort api -n mcgp     # preview 축소, active는 구버전 유지
  ```
  `abort`는 status 레벨이라 selfHeal과 충돌하지 않는다. 단 git 태그는 여전히 신버전이므로,
  그 버전을 완전히 폐기하려면 아래 git revert도 함께 수행한다.

- **승격 후 롤백**(신버전이 이미 active인데 문제 발견) - GitOps = **태그 커밋 되돌리기**:
  ```bash
  # revert 커밋 메시지에 [skip ci]를 반드시 넣는다 (아래 주의 참고)
  git revert --no-commit <이미지 태그 bump 커밋>   # 또는 k8s/overlays/ncp 의 newTag를 이전 SHA로 직접
  git commit -m "revert: rollback ncp image tag [skip ci]"
  git push
  ```
  → ArgoCD가 sync → Rollout이 이전 이미지로 전환된다. 전환 속도는 구 RS 생존 여부로 갈린다:
  - **`scaleDownDelaySeconds` 창 안**(구 RS 아직 생존): 그 RS를 재사용해 **분석/pause 없이 거의 즉시** 롤백된다.
  - **창 밖**(구 RS가 이미 축소됨): 이전 이미지로 새 blue-green 사이클(preview→분석→pause)을 다시
    돌리고 `promote`로 확정해야 한다.
  > 주의 1 - **`[skip ci]` 필수**: 이 레포 CI는 `k8s/**` 변경마다 이미지 태그를 자동 bump한다.
  > revert 커밋에 `[skip ci]`가 없으면 그 push가 CI를 트리거해 태그를 **새 SHA로 다시 bump**,
  > 롤백이 곧바로 무효화된다.
  > 주의 2 - **imperative undo 금지**: `kubectl argo rollouts undo`는 Rollout **spec**을 직접 바꾸므로
  > selfHeal이 곧 git 상태(신버전)로 되돌린다. GitOps에서는 undo 대신 위 git revert를 쓴다.

### 의도적 실패(abort) 검증
preview에는 실사용 트래픽이 없어 에러율 0이라 분석은 통과한다. 롤백/abort를 보려면
`api-preview` Service로 5xx를 유발하는 부하를 주입한 뒤, 분석이 `failureLimit` 초과로
abort되는지 관찰한다.

> ArgoCD는 Rollout에 대한 내장 health check를 가지므로 auto-sync(prune+selfHeal)와 정상 공존합니다.
