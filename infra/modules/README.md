# 공통 모듈

AWS와 NCP의 "동등 구조(VPC + 매니지드 K8s + 노드풀)"를 cloud별 모듈로 추출하고,
**입력 변수·출력 이름을 통일한 공통 계약**을 부여했다.

> Terraform은 단일 모듈이 두 provider(`aws_*` vs `ncloud_*`)를 동시에 추상화할 수 없다.
> 그래서 cloud별 모듈 2개를 두되, 인터페이스(계약)를 맞춰 일관성을 확보한다.

이 공통 계약 덕분에 동일한 호출 코드로 어느 클라우드로도 이식할 수 있다. 현재 **운영
primary는 AWS**이며, `ncp-nks` 모듈은 벤더 락인 회피·이식성을 보장하는 동등 구현으로 유지한다.

## 모듈

- [`aws-eks/`](./aws-eks) — VPC + EKS (공식 terraform-aws-modules 사용). root: `infra/aws`
- [`ncp-nks/`](./ncp-nks) — VPC + NKS + 노드풀 (KVM). root: `infra/ncp`

provider 설정(인증/리전/backend)은 각 root에 두고, 모듈은 root의 default provider를 상속한다.

## 공통 계약

**공통 입력** (두 모듈 동일한 이름):

| 변수 | 의미 |
|------|------|
| `cluster_name` | 클러스터 이름 |
| `kubernetes_version` | 쿠버네티스 버전 (NCP는 버전 prefix 필터) |
| `vpc_cidr` | VPC CIDR |
| `node_desired` | 워커 노드 기본 개수 (양쪽 root 변수명: `node_desired_size`) |
| `node_min` / `node_max` | 오토스케일 최소/최대 |

**공통 출력** (두 모듈 동일한 이름): `cluster_name`, `cluster_endpoint`

**cloud별 고유**

| | 입력 | 출력 |
|---|------|------|
| aws-eks | `node_instance_type`, `region` | `kubeconfig_command` |
| ncp-nks | `zone`, `cluster_type`, `image_label`, `product_type`, `cpu_count`, `memory_size`, `storage_size` | `cluster_uuid` |

## 사용 예

```hcl
module "platform" {
  source             = "../modules/aws-eks" # 또는 ../modules/ncp-nks
  cluster_name       = var.cluster_name
  kubernetes_version = var.kubernetes_version
  vpc_cidr           = var.vpc_cidr
  node_desired       = var.node_desired_size
  node_min           = var.node_min
  node_max           = var.node_max
  # ... cloud별 고유 입력
}
```
