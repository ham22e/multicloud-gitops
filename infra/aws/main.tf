# ──────────────────────────────────────────────────────────────
# AWS EKS — 공통 플랫폼 모듈 호출
# 실제 리소스 정의는 ../modules/aws-eks 에 있으며, ncp와 동일한 공통 계약을 따른다.
# ──────────────────────────────────────────────────────────────

module "platform" {
  source = "../modules/aws-eks"

  # 공통 계약
  cluster_name       = var.cluster_name
  kubernetes_version = var.kubernetes_version
  vpc_cidr           = var.vpc_cidr
  node_desired       = var.node_desired_size
  node_min           = var.node_min
  node_max           = var.node_max

  # AWS 고유
  node_instance_type = var.node_instance_type
  region             = var.region
}
