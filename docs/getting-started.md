# 실행 가이드 (Getting Started)

이 문서는 **multicloud-gitops-platform을 처음부터 끝까지 직접 띄워 보기 위한 단일 실행 가이드**입니다.
흩어져 있는 각 문서(`argocd/install-notes.md`, `k8s/SECRETS.md`, `observability/install-notes.md`,
`infra/aws/iam/README.md`)의 명령을 **실행 순서대로** 엮고, 마지막에 [복붙용 치트시트](#3-명령어-치트시트-복붙용)로 모았습니다.

> **이 가이드는 따라하기용입니다.** 실제 `terraform apply`·`helm install`은 사용자가 직접 실행합니다.
> 각 단계는 **목적 → 명령 → 검증 → 정리** 순으로 구성됩니다.

---

## 0. 전체 절차 한눈에

```
[Stage 1] 로컬 앱 스모크 테스트 (docker compose)        ← 클라우드 비용 0, 컨테이너 검증
   │
[Stage 2] AWS 인프라 (Terraform → EKS)  ★운영 primary    ← 여기서부터 과금 시작
   │   └ (선택) Stage 2b: NCP 인프라 (이식성 검증용)
   │
[Stage 3] 플랫폼 애드온 (LB Controller · Sealed Secrets · ArgoCD)
   │
[Stage 4] 시크릿 생성 & 커밋 (kubeseal → Git)
   │
[Stage 5] 앱 배포 (git push → CI → ArgoCD 자동 동기화)
   │
[Stage 6] 관측성 스택 (Prometheus · Grafana · Loki)
   │
[Stage 7] 테스트 / SLO 검증 / 장애 드릴
```

**반드시 알아둘 핵심 사실:**

- **AWS(EKS)가 운영 primary**, NCP(NKS)는 "동일 Terraform 계약으로 이식 가능함"을 검증하는 보조 트랙입니다. 운영을 원하면 AWS만 하면 됩니다.
- **인프라는 CI가 만들지 않습니다.** `.github/workflows/ci.yaml`은 `app/**`·`k8s/**` 변경만 다루며, EKS/NKS는 **로컬에서 수동 `terraform apply`** 가 전제입니다.
- **앱은 자동 배포됩니다.** 코드를 push하면 CI가 빌드→Trivy 스캔→GHCR 푸시→매니페스트 태그 갱신을 하고, ArgoCD가 그 커밋을 감지해 EKS에 동기화합니다.
- **💰 비용 주의:** EKS/NKS·NAT GW·ALB는 시간당 과금됩니다. 확인이 끝나면 **반드시 [Stage별 정리](#4-정리--비용-차단-teardown)** 로 `terraform destroy` 하세요. 현재 `infra/aws/terraform.tfstate`는 비어 있습니다.

---

## 1. 사전 준비 (Prerequisites)

### 1-1. 필요한 CLI 도구

| 도구 | 용도 | 설치 확인 |
|------|------|-----------|
| Terraform (≥1.6) | 인프라 프로비저닝 | `terraform version` |
| AWS CLI | EKS 인증·kubeconfig | `aws --version` |
| kubectl | 클러스터 조작 | `kubectl version --client` |
| Helm | 애드온 설치 | `helm version` |
| Docker | 로컬 앱·이미지 빌드 | `docker version` |
| kubeseal | 시크릿 암호화 | `kubeseal --version` |
| argocd CLI | GitOps 관리(선택) | `argocd version --client` |
| ab (Apache Bench) | 부하 테스트(선택) | `ab -V` |

> kubeseal 설치: <https://github.com/bitnami-labs/sealed-secrets/releases>
> NCP를 쓸 경우 추가로 `NCLOUD_ACCESS_KEY`, `NCLOUD_SECRET_KEY` 환경변수가 필요합니다.

### 1-2. AWS 전용 IAM 사용자 + 정책 부착

`terraform apply`는 클러스터/노드 IAM 역할을 만들고 EKS에 넘기므로(`iam:PassRole`) 강력한 권한이 필요합니다.
**일상 계정과 분리된 전용 IAM 사용자**에 아래 정책을 부착하세요. (상세: [`infra/aws/iam/README.md`](../infra/aws/iam/README.md))

```bash
# 1) 관리형 정책 생성 (관리자 프로파일로)
aws iam create-policy \
  --policy-name mcgp-terraform-deploy \
  --policy-document file://infra/aws/iam/terraform-deploy-policy.json \
  --profile <admin-profile>

# 2) Terraform 실행 전용 사용자에 부착
aws iam attach-user-policy \
  --user-name <terraform-user> \
  --policy-arn arn:aws:iam::<ACCOUNT_ID>:policy/mcgp-terraform-deploy \
  --profile <admin-profile>
```

### 1-3. Terraform 변수 파일 작성

```bash
cp infra/aws/terraform.tfvars.example infra/aws/terraform.tfvars
# profile = "<위 전용 사용자를 가리키는 AWS CLI 프로파일>"
# region / cluster_name / kubernetes_version / node_* 값 확인·수정
```

### 1-4. GitHub / 레지스트리 준비

- 이 레포에 **push 권한**(본인 fork 또는 원본). 현재 이미지 네임스페이스는 `ghcr.io/OWNER/mcgp-*` 입니다.
- [`argocd/application-aws.yaml`](../argocd/application-aws.yaml)의 `repoURL`을 **본인 레포 URL로 교체**.
- GHCR 패키지를 **public으로 전환**하면 imagePullSecret이 필요 없습니다(데모 권장 — [Stage 3-4](#3-4-private-레포패키지-분기--선택) 참고).

---

## 2. 단계별 절차 + 명령어

### Stage 1 — 로컬 앱 스모크 테스트 (docker compose)

**목적:** K8s에 올리기 전에 컨테이너화가 제대로 됐는지 로컬에서 검증. 클라우드 비용 0.

```bash
cd app && docker compose up --build
```

**검증:**
```bash
# 프론트엔드: http://localhost:8080  (단축 생성 + 목록)
# 메트릭:     http://localhost:3000/metrics
curl -X POST localhost:3000/api/shorten \
  -H 'content-type: application/json' \
  -d '{"url":"https://anthropic.com"}'
# 반환된 단축 코드로 리다이렉트 확인: curl -i localhost:3000/<code>
```

**정리:**
```bash
docker compose down -v   # 컨테이너 + 볼륨 제거
```

---

### Stage 2 — AWS 인프라 (Terraform → EKS) ★운영 primary

**목적:** VPC + EKS 클러스터 + 관리형 노드그룹 + AWS LB Controller용 IRSA Role 생성.

```bash
cd infra/aws
terraform init
terraform plan      # 권한 부족 시 AccessDenied/UnauthorizedOperation으로 누락 IAM 액션이 드러남
terraform apply
```

**kubeconfig 연결:**
```bash
# apply 출력의 kubeconfig_command 그대로 실행하거나:
aws eks update-kubeconfig --region <region> --name <cluster_name> --profile <terraform-user>
# 예: --region ap-northeast-2 --name mcgp-aws
```

**검증:**
```bash
kubectl get nodes          # 노드가 Ready 인지
kubectl cluster-info
```

**정리(확인 끝나면 반드시):**
```bash
cd infra/aws && terraform destroy
```

---

### Stage 2b — NCP 인프라 (이식성 검증, 선택)

**목적:** 동일 Terraform 계약으로 NCP NKS도 동작함을 검증. 운영이 아니라면 **건너뛰어도 됩니다.**

```bash
cp infra/ncp/terraform.tfvars.example infra/ncp/terraform.tfvars   # 값 확인·수정
export NCLOUD_ACCESS_KEY="..."
export NCLOUD_SECRET_KEY="..."
cd infra/ncp && terraform init && terraform apply
# 검증: 동일 계약(cluster_name/vpc_cidr/node_*)으로 plan/apply가 통과하는지
terraform destroy   # 과금 차단
```

---

### Stage 3 — 플랫폼 애드온

ArgoCD가 앱을 배포하기 전에, 클러스터에 공통 애드온을 설치합니다. (상세: [`argocd/install-notes.md`](../argocd/install-notes.md), [`k8s/SECRETS.md`](../k8s/SECRETS.md))

#### 3-1. AWS Load Balancer Controller (ALB Ingress)

`k8s/overlays/aws`가 Ingress를 `ingressClassName: alb`로 패치하므로 이를 처리할 컨트롤러가 필요합니다.
IAM 권한(IRSA Role)은 이미 Terraform이 만들어 두었습니다.

```bash
# Terraform output에서 값 확보
cd infra/aws
LBC_ROLE_ARN=$(terraform output -raw lb_controller_role_arn)
CLUSTER_NAME=$(terraform output -raw cluster_name)
REGION=$(terraform output -raw region)
VPC_ID=$(terraform output -raw vpc_id)
cd -

helm repo add eks https://aws.github.io/eks-charts
helm repo update

# Terraform이 만든 Role ARN을 SA에 주입 (컨트롤러가 직접 만들지 않음)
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

kubectl -n kube-system get deploy aws-load-balancer-controller   # Ready 확인
```

#### 3-2. Sealed Secrets 컨트롤러

```bash
helm repo add sealed-secrets https://bitnami.github.io/sealed-secrets
helm install sealed-secrets sealed-secrets/sealed-secrets -n kube-system
```

> ⚠️ Sealed Secrets 키는 **클러스터마다 다릅니다.** 클러스터를 새로 만들면 SealedSecret을 [Stage 4](#stage-4--시크릿-생성--커밋)에서 **다시 생성**해야 합니다.

#### 3-3. ArgoCD 설치 (AWS EKS 인클러스터)

```bash
kubectl create namespace argocd
# --server-side: install.yaml의 큰 CRD(applicationsets)가 client-side apply의
# 어노테이션 한도(256KiB) 초과로 거부되는 문제를 피함
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deploy/argocd-server   # 설치 완료 대기(선택)
```

**로컬에서 UI 보기 (port-forward):**
```bash
kubectl -n argocd port-forward svc/argocd-server 8080:443
# 브라우저 → https://localhost:8080  (self-signed 인증서 경고는 그냥 진행)
```

**초기 admin 비밀번호 조회 (아이디: `admin`):**
```bash
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d; echo
# 또는: argocd admin initial-password -n argocd
# (선택) CLI 로그인: argocd login localhost:8080 --username admin --password <위-비밀번호> --insecure
```

#### 3-4. (private 레포/패키지) 분기 — 선택

레포·GHCR 패키지를 **private**으로 둘 경우에만 필요합니다. **public이면 건너뜁니다.**

- **GHCR 패키지가 private:** 가장 간단한 방법은 GitHub → Packages → `mcgp-api`/`mcgp-worker`/`mcgp-frontend` 3개를 **public으로 전환**. (private 유지 시 [Stage 4](#stage-4--시크릿-생성--커밋)에서 `ghcr-pull` SealedSecret 생성 → SA 연결)
- **레포가 private:** ArgoCD가 clone하려면 Git 자격증명(PAT)이 필요합니다. [Stage 4](#stage-4--시크릿-생성--커밋)에서 repo PAT SealedSecret을 만들어 부트스트랩으로 `kubectl apply` 합니다.

---

### Stage 4 — 시크릿 생성 & 커밋

**목적:** DB 비밀번호 등 시크릿을 평문 대신 **SealedSecret(암호문)으로 만들어 Git에 커밋**. (상세: [`k8s/SECRETS.md`](../k8s/SECRETS.md))

> **kubeseal 컨트롤러 지정 필요.** Helm으로 설치한 컨트롤러는 서비스명이 `sealed-secrets`(kube-system)라
> kubeseal 기본값(`sealed-secrets-controller`)과 달라, 그냥 실행하면
> `services "sealed-secrets-controller" not found`가 납니다. 그래서 아래 명령들엔
> `--controller-name sealed-secrets --controller-namespace kube-system`을 붙였습니다.
>
> **막히면(폴백).** 그래도 `not found`가 나거나 응답이 없으면 — EKS에서 kubeseal이 API 서버
> 프록시로 컨트롤러에 붙는 경로가 RBAC/네트워크로 막힌 경우입니다. **공개 인증서를
> port-forward로 받아 오프라인 seal**하면 확실합니다. 아래 두 줄로 인증서를 받은 뒤,
> 이후 kubeseal 명령의 `--controller-name sealed-secrets --controller-namespace kube-system`을
> **`--cert pub-cert.pem`으로 바꿔** 실행하세요.
> ```bash
> # 터미널 A: 컨트롤러로 port-forward (인증서 받는 동안 유지)
> kubectl -n kube-system port-forward svc/sealed-secrets 8080:8080
> # 터미널 B: 공개 인증서 저장 (공개키라 커밋해도 안전, 받은 뒤 port-forward는 꺼도 됨)
> curl -s http://localhost:8080/v1/cert.pem > pub-cert.pem
> ```

#### 4-1. 앱 시크릿 (DB)

```bash
# AWS 클러스터로 kubectl 컨텍스트 전환 후 실행
PW=$(openssl rand -base64 16)

kubectl create secret generic app-secrets -n mcgp \
  --from-literal=PG_USER=app \
  --from-literal=PG_PASSWORD="$PW" \
  --from-literal=PG_DB=app \
  --from-literal=DATABASE_URL="postgres://app:${PW}@postgres:5432/app" \
  --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets --controller-namespace kube-system --format yaml \
  > k8s/overlays/aws/sealed-secret.yaml
# ── 프록시가 막혔으면(폴백) 위 kubeseal 줄을 아래로 교체 (pub-cert.pem 은 상단에서 받은 공개 인증서) ──
#   | kubeseal --cert pub-cert.pem --format yaml \
```

#### 4-2. (선택) private 레포 PAT / GHCR pull SealedSecret

> **PAT 최소 권한(least privilege).**
> - **repo-mcgp (ArgoCD clone)** → private 레포 **읽기만**. **Fine-grained PAT** 권장: 대상 레포 1개 선택 + **Repository permissions**(Account permissions 아님) 목록에서 **Contents → Read-only**(이게 실제 clone 권한). Metadata는 자동으로 Read-only 잠김이라 이것만으론 clone 안 됨 → 반드시 Contents여야 함. 나머지 No access. (Classic은 read-only가 없어 `repo` 전체가 필요 → 과함. public 레포면 PAT 자체 불필요.)
> - **ghcr-pull (이미지 pull)** → **Classic PAT에 `read:packages` 스코프만** (그 외 금지). 패키지를 public으로 돌리면 secret 자체가 불필요.
> - 공통: **만료일 설정**, 두 용도는 스코프가 다르니 **토큰 분리** 권장.

```bash
# (private 레포) ArgoCD Git 자격증명 — argocd.argoproj.io/secret-type: repository 라벨 보존 필요
kubectl create secret generic repo-mcgp -n argocd \
  --from-literal=type=git \
  --from-literal=url=https://github.com/OWNER/multicloud-gitops.git \
  --from-literal=username=<github-username> \
  --from-literal=password=<PAT> \
  --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubeseal --controller-name sealed-secrets --controller-namespace kube-system --format yaml \
  > argocd/repo-mcgp-sealed-aws.yaml

# (private 패키지) GHCR imagePullSecret
kubectl create secret docker-registry ghcr-pull -n mcgp \
  --docker-server=ghcr.io \
  --docker-username=<github-username> \
  --docker-password=<PAT> \
  --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets --controller-namespace kube-system --format yaml \
  > k8s/overlays/aws/ghcr-pull-sealed.yaml
# ── 프록시 막힘(폴백)이면 위 두 kubeseal 의 --controller-name... --controller-namespace... 부분을
#    --cert pub-cert.pem 으로 교체 ──
```

#### 4-3. 오버레이에서 활성화 & 커밋

[`k8s/overlays/aws/kustomization.yaml`](../k8s/overlays/aws/kustomization.yaml)의 `resources`에
SealedSecret 파일을 등록합니다. **`- ../../base`와 정확히 같은 들여쓰기**여야 합니다:

```yaml
resources:
  - ../../base
  - sealed-secret.yaml        # 원래 `# -`로 주석 처리돼 있음 → 주석만 해제
  - ghcr-pull-sealed.yaml     # (private 패키지인 경우만) kustomization에 없으니 이 줄을 직접 추가
```

> ⚠️ `- ../../base`보다 더 들여쓰면 YAML이 앞 항목에 붙어(`../../base - sealed-secret.yaml`)
> `kustomize build`가 깨집니다. 목록 항목은 모두 같은 열에 맞추세요.

```bash
git add k8s/overlays/aws/*.yaml argocd/repo-mcgp-sealed-aws.yaml
git commit -m "feat: add sealed secrets (app / repo / ghcr)"
git push   # ArgoCD가 감지해 배포

# (private 레포 부트스트랩) ArgoCD가 아직 레포를 못 읽으므로 자격증명은 한 번 직접 적용
kubectl apply -f argocd/repo-mcgp-sealed-aws.yaml

# (private 패키지) 파드가 pull secret을 쓰도록 default SA에 연결
kubectl patch serviceaccount default -n mcgp \
  -p '{"imagePullSecrets":[{"name":"ghcr-pull"}]}'
```

> 평문 Secret을 **파일로 저장하지 마세요.** 위처럼 `--dry-run` 출력을 곧장 kubeseal로 파이프해 암호문만 남깁니다.

---

### Stage 5 — 앱 배포 (GitOps)

**목적:** ArgoCD Application을 등록하면 이후 `git push` 한 번으로 빌드→배포가 자동으로 흐릅니다.

> **"앱 배포 = Application 등록"입니다.** 앱을 `kubectl apply`로 직접 배포하지 않습니다 —
> Application을 등록하면 ArgoCD가 `k8s/overlays/aws`(base + 시크릿)를 **통째로 동기화**하는 것이
> 곧 앱 배포입니다. 그래서 **Stage 4에서 시크릿을 먼저 Git에 넣고** 여기서 Application을 등록하는
> 순서입니다(첫 동기화부터 시크릿이 있어 파드가 안 깨짐). ArgoCD는 `targetRevision: main`을 보므로
> 매니페스트가 **`main`에 있어야** 반영됩니다.

```bash
# application-aws.yaml의 repoURL을 본인 레포로 교체했는지 확인 후:
kubectl apply -f argocd/application-aws.yaml

# 코드/매니페스트를 push하면 CI가 빌드·Trivy·GHCR 푸시·이미지 태그 bump → ArgoCD가 동기화
git push
```

**검증:**
```bash
argocd app get mcgp-aws                 # Sync/Health 상태 (또는 ArgoCD UI)
kubectl get pods -n mcgp                 # api/worker/frontend/postgres/redis Running
kubectl get ingress mcgp -n mcgp \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'   # ALB DNS
curl -i http://<ingress-host>/           # 프론트 응답 확인
```

> CI 파이프라인 동작: 3개 서비스(api/worker/frontend) 매트릭스 빌드 → Trivy(**CRITICAL이면 빌드 실패**) → GHCR 푸시 → `kustomize edit set image`로 AWS overlay 태그를 커밋 SHA로 갱신·커밋(`[skip ci]`). 자세히는 [`.github/workflows/ci.yaml`](../.github/workflows/ci.yaml).

#### 5-1. (선택) HTTPS(443)로 전환 — ALB TLS

ALB가 TLS를 종료합니다. **전제:** 도메인용 **ACM 인증서가 같은 리전(ap-northeast-2)에 발급·검증**돼 있어야 하고 그 ARN이 필요합니다(다른 리전 인증서는 불가).

`k8s/overlays/aws/kustomization.yaml`의 **Ingress 패치 `annotations`**를 수정:
```yaml
alb.ingress.kubernetes.io/listen-ports: '[{"HTTP":80},{"HTTPS":443}]'   # 443 추가
alb.ingress.kubernetes.io/certificate-arn: arn:aws:acm:ap-northeast-2:<ACCOUNT_ID>:certificate/<CERT_ID>
alb.ingress.kubernetes.io/ssl-redirect: '443'                            # 80→443 리다이렉트
# healthcheck-protocol 은 HTTP 유지 (파드는 HTTP 서빙 → ALB가 TLS 종료)
```
그리고 **ConfigMap 패치의 `BASE_URL`**을 https로 (생성 단축링크가 https가 되도록):
```yaml
- { op: replace, path: /data/BASE_URL, value: "https://<도메인>" }
```
커밋·푸시(→ ArgoCD 동기화) 후 DNS 연결 + 검증:
```bash
kubectl get ingress mcgp -n mcgp -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
# ↑ ALB DNS를 <도메인>에 Route53 alias(또는 CNAME)로 연결
curl -I http://<도메인>    # → 301/308 (443 리다이렉트)
curl -I https://<도메인>   # → 200
```
> `certificate-arn`을 생략해도 LB 컨트롤러가 host와 매칭되는 ACM 인증서를 자동 탐색하지만, 명시가 확실합니다.

---

### Stage 6 — 관측성 스택

**목적:** Prometheus + Grafana + Alertmanager + Loki 설치 후, 앱의 ServiceMonitor/PodMonitor/SLO 룰/대시보드 적용. (상세: [`observability/install-notes.md`](../observability/install-notes.md))

> **워커 노드 3개 필요 (파드 개수 상한).** `t3.medium`은 VPC CNI(ENI/IP) 제약으로
> **노드당 파드 17개**가 상한이다. 기반 앱은 2노드로 충분하지만, 관측성 스택
> (operator·prometheus·grafana·alertmanager·kube-state-metrics·node-exporter·Loki·promtail)까지
> 얹으면 2노드가 포화돼 `loki-promtail`(DaemonSet) 등이 `FailedScheduling`(`Too many pods`)으로
> Pending 된다.
> - **실행 중인 클러스터를 3노드로:** EKS 관리형 노드그룹은 terraform 모듈이 `desired_size`를
>   `ignore_changes`로 무시한다. 그래서 tfvars를 바꿔 `terraform apply` 해도 **노드가 안 늘어난다.**
>   AWS API로 직접 올린다:
>   ```bash
>   NG=$(aws eks list-nodegroups --profile <프로파일> --region ap-northeast-2 \
>         --cluster-name mcgp-aws --query 'nodegroups[0]' --output text)
>   aws eks update-nodegroup-config --profile <프로파일> --region ap-northeast-2 \
>     --cluster-name mcgp-aws --nodegroup-name "$NG" \
>     --scaling-config minSize=1,maxSize=3,desiredSize=3
>   ```
> - **자리 확보:** 새 노드가 Ready 되면, 포화된 노드의 **stateless Deployment 파드 1개**
>   (예: `api`·`frontend`·`grafana`)를 `kubectl delete pod`로 재스케줄해 빈 슬롯을 만든다
>   (새 노드로 이동 → 포화 노드가 16으로 내려가면 그 노드에 고정된 DaemonSet 파드가 뜬다).
>   prometheus/alertmanager/loki는 PVC가 AZ에 묶인 StatefulSet이라 재스케줄 대상으로 고르지 않는다.
> - **처음부터 3노드로 만들 거면:** 클러스터 생성 전에 `infra/aws/terraform.tfvars` 의
>   `node_desired_size = 3` 으로 두고 `terraform apply` (desired는 CREATE 시점엔 반영됨).
> - **근본 대안(비용 중립):** VPC CNI **prefix delegation**으로 max-pods를 17→110으로 올린다
>   (`ENABLE_PREFIX_DELEGATION=true`). 단 기존 노드는 재생성해야 상한이 반영된다.

```bash
# Prometheus 스택
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace \
  -f observability/values-kube-prometheus-stack.yaml

# Loki (로그)
helm repo add grafana https://grafana.github.io/helm-charts
helm install loki grafana/loki-stack \
  -n monitoring --create-namespace \
  -f observability/values-loki.yaml

# 우리 앱 관측 리소스 (ServiceMonitor/PodMonitor/Rule/대시보드)
kubectl apply -k observability/k8s
```

**검증 (port-forward):**
```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
#  → http://localhost:3000 (admin/admin, 데모값) · 대시보드 "MCGP — URL 단축 서비스 SRE 개요"

kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090
#  → Status > Targets 에서 api/worker가 UP, Alerts 에서 mcgp 룰 로드 확인

kubectl -n monitoring port-forward svc/kube-prometheus-stack-alertmanager 9093
```

---

### Stage 7 — 테스트 / SLO 검증 / 장애 드릴

**목적:** SLO(가용성 99.5%, 리다이렉트 p95 < 300ms)와 알림·대시보드가 실제로 반응하는지 검증. (배경: [`observability/slo.md`](../observability/slo.md), 회고 흐름: [`docs/runbook.md`](./runbook.md))

```bash
# ── 부하 생성: 단축 몇 개 만들고 리다이렉트에 ab로 부하 ──
# api로 포트포워딩(별도 터미널 유지). 로컬 3000은 Grafana가 쓰므로 18080 사용.
kubectl -n mcgp port-forward svc/api 18080:3000 &
sleep 3   # 포트포워딩 리스너가 뜰 때까지 대기(안 하면 아래 curl이 connection refused)
BASE=http://localhost:18080

# 단축 URL 3개 생성 후 코드 하나 확보
for i in 1 2 3; do
  curl -s -X POST $BASE/api/shorten -H 'content-type: application/json' \
    -d "{\"url\":\"https://example.com/p/$i\"}" >/dev/null
done
CODE=$(curl -s $BASE/api/links | grep -oE '"code":"[^"]+"' | head -1 | cut -d'"' -f4)
echo "부하 대상 코드: $CODE"

# 리다이렉트에 부하 — 302 응답이 정상(ab는 "Non-2xx responses"로 집계, 실패 아님)
ab -c 20 -t 60 -n 1000000 "$BASE/$CODE"   # 60초 지속(동시 20). req/s·p95·캐시 히트율 관찰
ab -c 20 -n 500          "$BASE/nope-load" # 없는 코드 → 404 부하(상태코드/리다이렉트vs404 자극)

# 공개 ALB로 쏘려면: INGRESS=$(kubectl get ingress mcgp -n mcgp -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
#   후 $BASE 대신 http://$INGRESS 사용(프론트가 /:code·/api를 api로 전달하는 경우)
```

**드릴 A — DB 다운 → 에러율↑ → MCGPHighErrorRate 알림**

> 함정: **캐시된 코드는 DB가 죽어도 302로 성공**한다(redis가 서빙 = graceful degradation).
> 그래서 이미 리다이렉트해 본 코드에 ab를 계속 쏘면 DB를 내려도 **에러율이 안 오른다.**
> 5xx를 내려면 **DB 의존 경로**를 때려야 한다 → 캐시 미스(=DB 조회 실패 503) 또는 `POST /api/shorten`(insert 실패 500).
> 아래는 캐시를 비워 모든 리다이렉트가 DB로 가게 하는 방법(캐시에 없는 새 코드에 쏘아도 동일).

```bash
# BASE·CODE는 위 '부하 생성' 블록을 먼저 실행해 둔 값을 이어 쓴다(CODE 미설정이면 아래처럼 아무 코드나 — DB 다운이라 어차피 miss→503).
BASE=http://localhost:18080 ; CODE=${CODE:-drilltest}     # api 포트포워딩(18080:3000) 유지 중

kubectl -n mcgp scale deploy/postgres --replicas=0        # 1) DB 다운
kubectl -n mcgp exec deploy/redis -- redis-cli FLUSHALL   # 2) 캐시 비움 → 모든 리다이렉트가 DB로
ab -c 20 -t 400 -n 2000000 "$BASE/$CODE"                  # 3) 부하 → cache miss → 503 (5xx)
#   대시보드 '에러율'↑ · '가용성'↓ 는 수십 초 내 반응.
#   MCGPHighErrorRate(= api_error_ratio > 0.01, for: 5m)는 1%초과가 5분 지속돼야 Firing
#   (그 전엔 Prometheus > Alerts 에서 Pending). → -t 400(≈6.7분)으로 5분 이상 유지.
kubectl -n mcgp scale deploy/postgres --replicas=1        # 4) 복구(주의: postgres는 emptyDir라 데이터·스키마 소실)
kubectl -n mcgp rollout restart deploy/api               # 5) api 재기동 → initDb가 links 테이블 재생성
```

> ⚠️ 주의: 이 데모 postgres는 `emptyDir`(임시 저장)이라 `scale 0`이면 **DB 데이터·스키마가 통째로 사라진다.**
> `scale 1`로 되살려도 빈 DB라 api가 `relation "links" does not exist`(500/503)를 뱉고, 캐시가 채워질 수 없어
> **캐시 히트율이 계속 0%**가 된다. 반드시 **5) api 재기동**으로 `initDb()`가 테이블을 다시 만들게 해야 정상 복구된다.
> (운영에서 데이터를 지키려면 postgres에 PVC를 붙여야 하지만, 멀티클라우드 StorageClass 차이를 없애려 데모는 emptyDir 사용.)

**드릴 B — Redis 다운 → graceful degradation**

> 관찰하려면 **ab 부하가 흐르는 상태**여야 한다(`ab -c 20 -t 120 "$BASE/$CODE"` 를 옆 터미널에서).
> `BASE`·`CODE`는 위 '부하 생성' 블록에서 만든 값(드릴 B는 DB가 살아 있으니 **실제 존재하는 코드**여야 302가 난다).
> 여기선 DB는 살아 있어 리다이렉트는 302로 계속 성공하되, 매 요청이 캐시 미스→DB 조회가 된다.

```bash
kubectl -n mcgp scale deploy/redis --replicas=0      # 다운
# '캐시 히트율' 0으로 하락 + p95 지연 상승, 그러나 서비스는 302로 계속 동작함을 확인(= graceful degradation)
kubectl -n mcgp scale deploy/redis --replicas=1      # 복구
```

각 드릴 후 `docs/runbook.md`의 "탐지 → 진단 → 복구 → 회고" 흐름으로 회고를 기록하세요.

---

## 3. 명령어 치트시트 (복붙용)

> 아래 placeholder를 먼저 본인 값으로 치환하세요:
> `<admin-profile>` `<terraform-user>` `<ACCOUNT_ID>` `<region>`(예: ap-northeast-2)
> `<cluster_name>`(예: mcgp-aws) `OWNER` `<github-username>` `<PAT>` `<ingress-host>` `<code>`

```bash
# ── [사전 준비] IAM 정책 ───────────────────────────────────────
aws iam create-policy --policy-name mcgp-terraform-deploy \
  --policy-document file://infra/aws/iam/terraform-deploy-policy.json --profile <admin-profile>
aws iam attach-user-policy --user-name <terraform-user> \
  --policy-arn arn:aws:iam::<ACCOUNT_ID>:policy/mcgp-terraform-deploy --profile <admin-profile>
cp infra/aws/terraform.tfvars.example infra/aws/terraform.tfvars   # 값 수정

# ── [Stage 1] 로컬 스모크 테스트 ──────────────────────────────
cd app && docker compose up --build
curl -X POST localhost:3000/api/shorten -H 'content-type: application/json' -d '{"url":"https://anthropic.com"}'
docker compose down -v ; cd -

# ── [Stage 2] AWS 인프라 ──────────────────────────────────────
cd infra/aws && terraform init && terraform plan && terraform apply
aws eks update-kubeconfig --region <region> --name <cluster_name> --profile <terraform-user>
kubectl get nodes ; cd -

# ── [Stage 3-1] AWS Load Balancer Controller ─────────────────
cd infra/aws
LBC_ROLE_ARN=$(terraform output -raw lb_controller_role_arn)
CLUSTER_NAME=$(terraform output -raw cluster_name)
REGION=$(terraform output -raw region)
VPC_ID=$(terraform output -raw vpc_id)
cd -
helm repo add eks https://aws.github.io/eks-charts && helm repo update
kubectl create serviceaccount aws-load-balancer-controller -n kube-system
kubectl annotate serviceaccount aws-load-balancer-controller -n kube-system \
  eks.amazonaws.com/role-arn="$LBC_ROLE_ARN"
helm install aws-load-balancer-controller eks/aws-load-balancer-controller -n kube-system \
  --set clusterName="$CLUSTER_NAME" --set region="$REGION" --set vpcId="$VPC_ID" \
  --set serviceAccount.create=false --set serviceAccount.name=aws-load-balancer-controller

# ── [Stage 3-2] Sealed Secrets ───────────────────────────────
helm repo add sealed-secrets https://bitnami.github.io/sealed-secrets
helm install sealed-secrets sealed-secrets/sealed-secrets -n kube-system

# ── [Stage 3-3] ArgoCD ───────────────────────────────────────
kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
kubectl -n argocd port-forward svc/argocd-server 8080:443   # https://localhost:8080 (admin)

# ── [Stage 4] 앱 시크릿 SealedSecret + 커밋 ──────────────────
# Helm 설치라 --controller-name 필요. 프록시가 막히면 아래로 인증서 받아 --controller-name... 을 --cert pub-cert.pem 로 교체:
#   kubectl -n kube-system port-forward svc/sealed-secrets 8080:8080   (별도 터미널 유지)
#   curl -s http://localhost:8080/v1/cert.pem > pub-cert.pem
PW=$(openssl rand -base64 16)
kubectl create secret generic app-secrets -n mcgp \
  --from-literal=PG_USER=app --from-literal=PG_PASSWORD="$PW" --from-literal=PG_DB=app \
  --from-literal=DATABASE_URL="postgres://app:${PW}@postgres:5432/app" \
  --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets --controller-namespace kube-system --format yaml \
  > k8s/overlays/aws/sealed-secret.yaml
# kustomization.yaml 의 sealed-secret.yaml 주석 해제 후:
git add k8s/overlays/aws/*.yaml && git commit -m "feat: add sealed secrets" && git push

# ── [Stage 5] 앱 배포(GitOps) ────────────────────────────────
# (private 레포만) ArgoCD가 clone하도록 자격증명 부트스트랩:
kubectl apply -f argocd/repo-mcgp-sealed-aws.yaml
# (private 패키지만) 파드가 pull secret 쓰도록 default SA 연결:
kubectl patch serviceaccount default -n mcgp -p '{"imagePullSecrets":[{"name":"ghcr-pull"}]}'
kubectl apply -f argocd/application-aws.yaml   # repoURL 교체 확인
git push
kubectl get pods -n mcgp
kubectl get ingress mcgp -n mcgp -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'

# ── [Stage 6] 관측성 ─────────────────────────────────────────
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts && helm repo update
helm install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace -f observability/values-kube-prometheus-stack.yaml
helm repo add grafana https://grafana.github.io/helm-charts
helm install loki grafana/loki-stack -n monitoring --create-namespace -f observability/values-loki.yaml
kubectl apply -k observability/k8s
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80

# ── [Stage 7] 장애 드릴 ──────────────────────────────────────
ab -c 20 -t 60 -n 1000000 http://<ingress-host>/<code>   # 리다이렉트 부하(302=정상)
kubectl -n mcgp scale deploy/postgres --replicas=0 && kubectl -n mcgp scale deploy/postgres --replicas=1
kubectl -n mcgp scale deploy/redis    --replicas=0 && kubectl -n mcgp scale deploy/redis    --replicas=1
```

---

## 4. 정리 / 비용 차단 (Teardown)

확인이 끝나면 **반드시** 아래로 리소스를 내려 과금을 차단하세요.

```bash
# 앱/관측성/애드온 (인프라를 destroy하면 클러스터째 사라지므로 생략 가능)
helm uninstall kube-prometheus-stack loki -n monitoring
helm uninstall aws-load-balancer-controller sealed-secrets -n kube-system
kubectl delete -f argocd/application-aws.yaml

# 인프라 (핵심 — 과금 리소스 제거)
cd infra/aws && terraform destroy ; cd -
cd infra/ncp && terraform destroy ; cd -   # NCP를 띄웠다면
```

---

## 5. 자주 막히는 지점 (Troubleshooting)

| 증상 | 원인 / 해결 |
|------|-------------|
| `terraform plan/apply`에서 `AccessDenied` / `UnauthorizedOperation` | IAM 정책 누락. 메시지의 액션을 `terraform-deploy-policy.json`에 보강 후 `create-policy-version --set-as-default` ([iam/README](../infra/aws/iam/README.md)) |
| 파드가 `ImagePullBackOff` | GHCR 패키지가 private. public으로 전환하거나 `ghcr-pull` SealedSecret + default SA 연결 ([Stage 4-2](#4-2-선택-private-레포-pat--ghcr-pull-sealedsecret)) |
| Ingress에 ALB가 안 생김 | LB Controller가 Ready인지(`kubectl -n kube-system get deploy aws-load-balancer-controller`), VPC 서브넷 `kubernetes.io/role/elb` 태그(Terraform이 부여) 확인 |
| ArgoCD `OutOfSync` / repo clone 실패 | private 레포면 repo 자격증명 SealedSecret 적용 여부 확인. `application-aws.yaml`의 `repoURL`이 본인 레포인지 확인 |
| ArgoCD `OutOfSync` + `Rollout.argoproj.io "" not found` / `AnalysisTemplate ... not found` (NCP) | Argo Rollouts 컨트롤러/CRD 미설치. NCP overlay만 Rollout/AnalysisTemplate를 쓴다. [섹션 6](#6-ncp-트랙--nks--argo-rollouts-blue-green) N2의 argo-rollouts 설치 필요. `kubectl get crd \| grep rollouts` 로 확인 |
| 파드가 `InvalidImageName` / 이미지가 `ghcr.io/OWNER/...` | kustomize 이미지 치환이 안 됨. `argocd/application-aws.yaml`의 `repoURL` 등 `OWNER` 플레이스홀더를 본인 값으로 교체했는지 확인하고, `kubectl kustomize k8s/overlays/aws \| grep image:` 로 실제 이미지가 `ghcr.io/<owner>/...:<sha>` 인지 검증 |
| SealedSecret 복호화 실패 | 클러스터를 새로 만들면 키가 바뀜 → SealedSecret을 **재생성** 필요 |
| api 파드 CrashLoop(137) + `connect EPERM ...:5432` (NCP) | postgres와 **같은 노드**의 api 파드가 ClusterIP로 postgres에 붙을 때 EPERM(같은 노드 hairpin). cross-node는 정상이라 서비스는 1파드로 동작한다. liveness를 tcpSocket으로 분리해 CrashLoop 자체는 방지했으나(그 파드는 NotReady로 대기), 근본 해결은 NCP 노드 네트워크(CNI/kube-proxy hairpin, 노드 보안그룹/ACL) 확인 필요 |

---

## 6. NCP 트랙 — NKS + Argo Rollouts Blue-Green

AWS 트랙(Stage 1~7)을 완주한 뒤, 동일 GitOps 흐름을 NCP NKS에서 재현하고 **api 서비스에
Blue-Green(자동 분석 + 수동 승격)**까지 검증하는 경로입니다. `k8s/base`는 공통이고 NCP 차이는
전부 `k8s/overlays/ncp`에 격리됩니다. 상세 명령은 [`argocd/install-notes.md`](../argocd/install-notes.md)의
**"NCP 트랙"** 섹션(N1~N6)을 따르세요. 요약 흐름:

```bash
# ── [N1] 전제: kubeconfig / NCP ALB Ingress Controller / NCP Certificate Manager 인증서 번호(ssl-certificate-no)
kubectl get nodes

# ── [N2] out-of-band 애드온 설치(상세 명령은 install-notes N2): sealed-secrets, argocd,
#         kube-prometheus-stack+loki 를 helm/kubectl로 설치.
# Argo Rollouts 컨트롤러 + CRD: NCP overlay의 Rollout/AnalysisTemplate가 이 CRD를 요구한다.
# 빠지면 ArgoCD가 Rollout.argoproj.io "" not found 로 sync 실패 → 전체 OutOfSync.
kubectl create namespace argo-rollouts
kubectl apply -n argo-rollouts -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
# 관측성 매니페스트 (AnalysisTemplate이 쿼리하므로 먼저 설치)
kubectl apply -k observability/k8s

# ── [N3] Sealed Secrets를 NCP 키로 봉인(k8s/SECRETS.md 7) + default SA에 ghcr-pull 연결
kubectl patch serviceaccount default -n mcgp -p '{"imagePullSecrets":[{"name":"ghcr-pull"}]}'

# ── [N4~N5] repo 자격증명 적용 + Application 등록(NCP LB까지 GitOps 배포)
kubectl apply -f argocd/repo-mcgp-sealed-ncp.yaml
kubectl apply -f argocd/application-ncp.yaml
kubectl get ingress -n mcgp                       # NCP LB 공인 IP → ncp.example.com A레코드 매핑

# ── [N6] Blue-Green: 코드 변경 → CI(target=ncp) → preview RS + 자동 분석 → BlueGreenPause
kubectl argo rollouts get rollout api -n mcgp --watch    # preview → 분석 → 일시정지 관찰
# 분석 통과 후에도 자동 전환되지 않는다(autoPromotionEnabled=false) → 수동 승격:
kubectl argo rollouts promote api -n mcgp                # active(api)를 신버전으로 전환
```

> **승격은 수동입니다.** 분석이 통과해도 Rollout은 `BlueGreenPause`로 멈추고, 위 `promote`
> 명령을 실행해야 active로 전환됩니다. 상세 승격/롤백 절차는
> [`argocd/install-notes.md`](../argocd/install-notes.md) **N6**를 참고하세요.
>
> **롤백 (GitOps):** 승격 전 거부는 `kubectl argo rollouts abort api -n mcgp`. 승격 후
> 롤백은 이미지 태그 커밋을 `git revert` 하면 ArgoCD가 이전 버전으로 되돌립니다. 이때 revert
> 커밋에 **`[skip ci]`를 반드시 넣어야** 합니다(안 넣으면 그 push가 CI를 트리거해 태그를 새 SHA로
> 다시 bump → 롤백 무효화). `scaleDownDelaySeconds` 창 안이면 구 RS를 재사용해 분석/pause 없이 거의
> 즉시 롤백됩니다. (auto-sync `selfHeal` 때문에 imperative `undo`는 되돌려지므로 git revert를 씁니다.)
> 상세는 [`install-notes.md`](../argocd/install-notes.md) N6.
>
> **CI 대상 선택:** push 기본 대상은 저장소 변수 `DEFAULT_DEPLOY_TARGET`(현재 `both`)로 정해지며,
> GitHub Actions에서 **Run workflow → target `ncp`**로 NCP만 갱신할 수도 있습니다.
>
> **의도적 abort 검증:** preview에는 트래픽이 없어 에러율 0이라 분석은 통과합니다. 롤백/abort를
> 보려면 `api-preview` Service로 5xx 부하를 주입한 뒤 관찰하세요.

---

> 각 단계의 배경·의사결정은 [`README.md`](../README.md)와 [`docs/architecture.md`](./architecture.md)를 참고하세요.
