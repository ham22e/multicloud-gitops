# ──────────────────────────────────────────────────────────────
# NCP NKS — 공통 플랫폼 모듈 호출
# 실제 리소스 정의는 ../modules/ncp-nks 에 있으며, aws와 동일한 공통 계약을 따른다.
# ──────────────────────────────────────────────────────────────

module "platform" {
  source = "../modules/ncp-nks"

  # 공통 계약
  cluster_name       = var.cluster_name
  kubernetes_version = var.kubernetes_version
  vpc_cidr           = var.vpc_cidr
  node_desired       = var.node_desired_size
  node_min           = var.node_min
  node_max           = var.node_max

  # NCP 고유
  zone         = var.zone
  cluster_type = var.cluster_type
  image_label  = var.image_label
  product_type = var.product_type
  cpu_count    = var.cpu_count
  memory_size  = var.memory_size
  storage_size = var.storage_size
}
