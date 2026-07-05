# Terraform 배포용 IAM 권한 (infra/aws)

`infra/aws`의 EKS + VPC 스택을 `terraform plan` / `terraform apply`로 배포하는 **로컬 IAM 사용자**에게 부여할 권한 정책입니다.

- 정책 파일: [`terraform-deploy-policy.json`](./terraform-deploy-policy.json)
- 범위: 서비스 단위 커스텀 정책 (`ec2:*`, `eks:*` 등 + IAM은 필요한 액션만 명시)
- 실행 주체: `provider "aws" { profile = var.profile }` 기반 로컬 사용자 → assume-role 신뢰 정책 불필요, **권한 정책만** 부착

> 이 사용자는 `terraform apply`로 클러스터/노드 IAM 역할을 만들고 EKS에 넘기므로(`iam:PassRole`) 사실상 강력한 권한을 가집니다. 일상 작업 계정과 분리된 전용 IAM 사용자에 부착하길 권장합니다.

## 왜 이 권한들이 필요한가

`infra/modules/aws-eks/main.tf`가 호출하는 3개 모듈(`terraform-aws-modules/vpc`, `.../eks`, `.../iam//modules/iam-role-for-service-accounts`)이 만드는 리소스 기준입니다.

| 서비스 | 부여 액션 | 생성/관리 리소스 | 근거 모듈 |
|---|---|---|---|
| EC2 / VPC | `ec2:*` | VPC, 서브넷(2 private/2 public), IGW, NAT GW, EIP, 라우트테이블·라우트, 보안그룹·규칙, Launch Template, 태그, AZ 조회 | `vpc`, `eks` |
| EKS | `eks:*` | 클러스터, 애드온(coredns/vpc-cni/kube-proxy/pod-identity-agent), 관리형 노드그룹, access entry(`enable_cluster_creator_admin_permissions`) | `eks` |
| Auto Scaling | `autoscaling:*` | 노드그룹 ASG describe/tag (실제 ASG는 EKS가 서비스 연결 역할로 생성) | `eks` |
| KMS | `kms:*` | 클러스터 시크릿 암호화 KMS 키 + alias (eks 모듈 v21 `create_kms_key` 기본 true) | `eks` |
| CloudWatch Logs | `logs:*` | 컨트롤플레인 로그 그룹 `/aws/eks/<cluster>/cluster` (`create_cloudwatch_log_group` 기본 true) | `eks` |
| IAM | 역할·정책·인스턴스프로파일·OIDC·SLR·PassRole | 클러스터 역할, 노드 역할, LBC IRSA 역할 + 커스텀 정책, OIDC provider, EC2 인스턴스 프로파일 | `eks`, `lb_controller_irsa` |
| SSM | `ssm:GetParameter(s)` (공개 파라미터 `/aws/service/*`) | 노드 그룹 AMI 버전 조회 (`/aws/service/eks/optimized-ami/...`) | `eks` |
| STS | `sts:GetCallerIdentity` | provider 신원/계정 확인 | aws provider |

**ELB(`elasticloadbalancing:*`)는 불필요합니다.** ALB는 런타임에 AWS Load Balancer Controller가 IRSA 역할로 생성합니다. Terraform은 그 IRSA 역할/정책만 만들며 `iam:CreatePolicy`로 커버됩니다.

### 최소권한 포인트
- `iam:PassRole`, `iam:CreateServiceLinkedRole`은 `Condition`(`iam:PassedToService` / `iam:AWSServiceName`)으로 대상 서비스를 EKS/EC2/AutoScaling으로 제한 → 임의 역할 위임을 통한 권한 상승을 차단합니다.
- 나머지 서비스 와일드카드(`ec2:*` 등)는 모듈 업그레이드 시 액션 누락으로 apply가 깨지는 것을 피하기 위한 실용적 선택입니다.

## 부착 방법

```bash
# 1) 관리형 정책 생성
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

정책을 수정한 뒤 갱신하려면 새 버전을 만들고 기본 버전으로 지정합니다:

```bash
aws iam create-policy-version \
  --policy-arn arn:aws:iam::<ACCOUNT_ID>:policy/mcgp-terraform-deploy \
  --policy-document file://infra/aws/iam/terraform-deploy-policy.json \
  --set-as-default \
  --profile <admin-profile>
```

그다음 `infra/aws/terraform.tfvars`의 `profile`을 이 사용자 자격증명을 가리키는 AWS CLI 프로파일로 지정하면 됩니다.

## (선택) S3 원격 백엔드로 전환할 때

`infra/aws/versions.tf`의 `backend "s3"` 주석을 푸는 경우에만, 아래 statement를 `terraform-deploy-policy.json`의 `Statement` 배열에 추가하세요. (DynamoDB lock 테이블을 함께 쓴다면 lock 블록도 추가)

```json
{
  "Sid": "TerraformStateS3",
  "Effect": "Allow",
  "Action": ["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
  "Resource": [
    "arn:aws:s3:::<TFSTATE_BUCKET>",
    "arn:aws:s3:::<TFSTATE_BUCKET>/aws/eks/*"
  ]
},
{
  "Sid": "TerraformStateLock",
  "Effect": "Allow",
  "Action": ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem"],
  "Resource": "arn:aws:dynamodb:ap-northeast-2:<ACCOUNT_ID>:table/<LOCK_TABLE>"
}
```

## 검증

1. 위 정책을 전용 IAM 사용자에 부착하고, 해당 자격증명으로 `terraform.tfvars`의 `profile`을 설정합니다.
2. `cd infra/aws && terraform init && terraform plan` — 권한 부족 시 `AccessDenied` / `UnauthorizedOperation` 에러로 누락 액션이 드러납니다.
3. 실배포 검증은 `terraform apply` 후 `terraform destroy`까지 한 사이클을 돌려 생성·삭제 양방향 권한을 확인합니다.
4. apply 중 `iam:PassRole` 거부가 나면 `IamPassRoleToAwsServices`의 `iam:PassedToService` 목록을 보강하세요.
