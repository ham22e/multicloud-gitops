# ──────────────────────────────────────────────────────────────
# AWS EKS 플랫폼 모듈 (VPC + EKS, 공식 terraform-aws-modules 사용)
# ncp-nks 모듈과 동일한 공통 계약(입력/출력 이름)을 따른다.
# ──────────────────────────────────────────────────────────────

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
  tags = {
    Project   = "multicloud-gitops-platform"
    ManagedBy = "terraform"
    Cloud     = "aws"
  }
}

# ---- VPC ----
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "${var.cluster_name}-vpc"
  cidr = var.vpc_cidr
  azs  = local.azs

  private_subnets = [cidrsubnet(var.vpc_cidr, 4, 0), cidrsubnet(var.vpc_cidr, 4, 1)]
  public_subnets  = [cidrsubnet(var.vpc_cidr, 4, 2), cidrsubnet(var.vpc_cidr, 4, 3)]

  enable_nat_gateway   = true
  single_nat_gateway   = true # 데모 단순화(단일 NAT). 운영이라면 AZ별 NAT 권장
  enable_dns_hostnames = true

  # EKS가 서브넷을 인식하도록 태그
  public_subnet_tags  = { "kubernetes.io/role/elb" = 1 }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = 1 }

  tags = local.tags
}

# ---- EKS ----
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = var.cluster_name
  kubernetes_version = var.kubernetes_version

  addons = {
    coredns = {}
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
    }
  }

  endpoint_public_access = true

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # 본인 IAM 사용자에게 클러스터 관리 권한 부여
  enable_cluster_creator_admin_permissions = true

  eks_managed_node_groups = {
    default = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = [var.node_instance_type]
      min_size       = var.node_min
      max_size       = var.node_max
      desired_size   = var.node_desired
    }
  }

  tags = local.tags
}

# ---- AWS Load Balancer Controller IRSA Role ----
# 컨트롤러(helm으로 설치)가 ALB를 만들 AWS 권한만 IaC로 생성한다.
# EKS 모듈이 OIDC provider를 이미 만들므로(enable_irsa 기본 true) 그 위에 IRSA Role을 붙인다.
# 빌트인 정책(attach_load_balancer_controller_policy)을 써서 정책 JSON 관리 불필요.
module "lb_controller_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts"
  version = "~> 6.0" # AWS provider ~> 6.0 (eks ~> 21) 호환

  name                                   = "${var.cluster_name}-aws-lbc"
  attach_load_balancer_controller_policy = true

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-load-balancer-controller"]
    }
  }

  tags = local.tags
}
