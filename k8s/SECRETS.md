# 시크릿 관리 (Sealed Secrets)

GitOps에서는 모든 상태를 Git에 둡니다. 그러나 DB 비밀번호·토큰 같은 시크릿을
**평문으로 커밋할 수 없습니다.** 그래서 Bitnami Sealed Secrets로 암호화합니다.

> 핵심: SealedSecret(암호문)은 Git에 커밋해도 안전합니다. 클러스터 안의
> 컨트롤러만 복호화할 수 있기 때문입니다. **클러스터마다 키가 다르므로,
> 클러스터를 새로 만들면 SealedSecret을 다시 생성해야 합니다.** (운영은 AWS primary)

## 1) 컨트롤러 설치 (클러스터마다 1회)
```bash
helm repo add sealed-secrets https://bitnami.github.io/sealed-secrets
helm install sealed-secrets sealed-secrets/sealed-secrets -n kube-system
# kubeseal CLI 설치: https://github.com/bitnami-labs/sealed-secrets/releases
```

> **kubeseal 컨트롤러 지정.** Helm 릴리스명이 `sealed-secrets`라 컨트롤러 서비스도
> `sealed-secrets`(kube-system)입니다. kubeseal 기본값(`sealed-secrets-controller`)과 달라,
> 아래 명령엔 `--controller-name sealed-secrets --controller-namespace kube-system`을 붙입니다.
> 그래도 `not found`/무응답이면(EKS에서 API 서버 프록시 경로가 막힌 경우) 공개 인증서를
> 받아 오프라인 seal 하세요:
> ```bash
> kubectl -n kube-system port-forward svc/sealed-secrets 8080:8080   # 별도 터미널 유지
> curl -s http://localhost:8080/v1/cert.pem > pub-cert.pem
> ```
> 이후 각 kubeseal의 `--controller-name sealed-secrets --controller-namespace kube-system` 대신 `--cert pub-cert.pem` 사용.

## 2) 앱 시크릿 SealedSecret 생성 (DB 등)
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
```

## 3) (private 레포) ArgoCD Git 자격증명 SealedSecret
이 레포가 private이면 ArgoCD가 매니페스트를 clone하기 위한 PAT가 필요합니다
(→ `../argocd/install-notes.md` 4번). 이 PAT도 Sealed Secrets로 암호화해 커밋합니다.

> **최소 권한:** private 레포 **읽기(clone)** 만 필요. **Fine-grained PAT** 권장 —
> 대상 레포 1개만 선택 + **Repository permissions**(Account permissions 아님) 목록에서
> **Contents → Read-only**(이게 실제 clone 권한). **Metadata**는 저장소 선택 시 자동으로 Read-only로
> 잠기며, 이것만으론 clone이 안 됩니다 → 반드시 **Contents**를 켜야 합니다. 나머지 전부 No access.
> (Classic PAT는 private 레포 read-only가 없어 `repo` 전체 제어가 필요해 과합니다.)
> 만료일(expiration) 설정 권장. public 레포면 이 PAT 자체가 불필요합니다.

> 주의: ArgoCD가 인식하려면 복호화된 Secret에 `argocd.argoproj.io/secret-type: repository`
> 라벨이 있어야 합니다. `kubectl label --local`로 먼저 라벨을 붙이면 kubeseal이 보존합니다.

```bash
kubectl create secret generic repo-mcgp -n argocd \
  --from-literal=type=git \
  --from-literal=url=https://github.com/OWNER/multicloud-gitops.git \
  --from-literal=username=<github-username> \
  --from-literal=password=<PAT> \
  --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubeseal --controller-name sealed-secrets --controller-namespace kube-system --format yaml \
  > argocd/repo-mcgp-sealed-aws.yaml
```
- 이 SealedSecret은 `argocd` 네임스페이스 리소스라 앱 오버레이와 경로가 다릅니다.
  `kubectl apply -f argocd/repo-mcgp-sealed-aws.yaml` 로 직접 적용하거나 별도 Application으로 관리합니다.
- **클러스터별 분리:** SealedSecret은 클러스터 키 전용이므로 repo 자격증명 파일도 클러스터별로 둡니다.
  AWS는 `repo-mcgp-sealed-aws.yaml`, NCP는 NCP 클러스터에서 같은 절차로 봉인해 `repo-mcgp-sealed-ncp.yaml`을 만듭니다(→ §7).

## 4) (private 패키지) GHCR imagePullSecret SealedSecret
GHCR 패키지를 private로 둘 경우 클러스터가 이미지를 pull하려면 필요합니다
(→ `../argocd/install-notes.md` 5번 방법 B). 패키지를 public으로 전환하면 이 단계는 생략합니다.

> **최소 권한:** GHCR 이미지 **읽기(pull)** 만 필요. **Classic PAT에 `read:packages` 스코프만**
> 부여합니다(`repo`·`write:packages` 등 다른 스코프 금지). 만료일 설정 권장.
> (패키지를 public으로 돌리면 이 secret 자체가 불필요합니다.)

```bash
kubectl create secret docker-registry ghcr-pull -n mcgp \
  --docker-server=ghcr.io \
  --docker-username=<github-username> \
  --docker-password=<PAT> \
  --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets --controller-namespace kube-system --format yaml \
  > k8s/overlays/aws/ghcr-pull-sealed.yaml
```
- `k8s/overlays/aws/kustomization.yaml` 의 `resources` 에 `ghcr-pull-sealed.yaml` 을 추가하면
  ArgoCD가 함께 배포합니다. 파드가 이 secret을 쓰게 하려면 mcgp 네임스페이스의 default
  ServiceAccount에 `imagePullSecrets: [{name: ghcr-pull}]` 를 연결합니다.

## 5) 오버레이에서 활성화
`k8s/overlays/aws/kustomization.yaml` 의 `resources` 에서
`# - sealed-secret.yaml` (및 추가한 `ghcr-pull-sealed.yaml`) 줄의 **주석을 해제**합니다.

## 6) 커밋
```bash
git add k8s/overlays/aws/*.yaml argocd/repo-mcgp-sealed-aws.yaml
git commit -m "feat: add sealed secrets (app / repo / ghcr)"
git push   # ArgoCD가 감지해 배포
```

> 평문 Secret(`kubectl create secret ...`)을 **파일로 저장하지 마세요.**
> 위처럼 `--dry-run` 출력을 곧장 kubeseal로 파이프해 암호문만 남깁니다.
> (`.gitignore`가 `*.key`, `.env` 등을 막아두었습니다.)

## 7) NCP 트랙 재봉인

SealedSecret은 **클러스터별 공개키**로 암호화되므로, NCP NKS에서는 AWS overlay의 봉인값을
그대로 쓸 수 없습니다. `k8s/overlays/ncp/`의 placeholder(`sealed-secret.yaml`,
`ghcr-pull-sealed.yaml`)를 **NCP 클러스터 키로 다시 봉인**해 교체합니다.

```bash
# 0) NCP 클러스터로 kubectl 컨텍스트 전환 + sealed-secrets 컨트롤러 설치(위 1) 참고)

# 1) 앱 시크릿 (2) 절차와 동일, 출력 경로만 ncp)
PW=$(openssl rand -base64 16)
kubectl create secret generic app-secrets -n mcgp \
  --from-literal=PG_USER=app \
  --from-literal=PG_PASSWORD="$PW" \
  --from-literal=PG_DB=app \
  --from-literal=DATABASE_URL="postgres://app:${PW}@postgres:5432/app" \
  --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets --controller-namespace kube-system --format yaml \
  > k8s/overlays/ncp/sealed-secret.yaml

# 2) GHCR imagePullSecret ((4) 절차와 동일, 자격증명은 AWS와 같아도 봉인값은 새로)
kubectl create secret docker-registry ghcr-pull -n mcgp \
  --docker-server=ghcr.io \
  --docker-username=<github-username> \
  --docker-password=<PAT: read:packages> \
  --dry-run=client -o yaml \
  | kubeseal --controller-name sealed-secrets --controller-namespace kube-system --format yaml \
  > k8s/overlays/ncp/ghcr-pull-sealed.yaml

# 3) (private 레포) ArgoCD Git 자격증명 — (3) 절차와 동일, NCP 클러스터에서 봉인
#    출력 경로만 argocd/repo-mcgp-sealed-ncp.yaml 로 저장 후 kubectl apply
```
> GHCR 패키지를 public으로 전환했다면 2)는 생략하고, `k8s/overlays/ncp/kustomization.yaml`의
> `resources`에서 `ghcr-pull-sealed.yaml` 줄을 제거하면 됩니다.
