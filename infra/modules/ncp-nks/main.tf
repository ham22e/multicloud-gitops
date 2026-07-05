# ──────────────────────────────────────────────────────────────
# NCP NKS 플랫폼 모듈 (VPC + NKS + 노드풀) — KVM 기준
#
# 공식 예제 기준으로 작성:
#   https://registry.terraform.io/providers/NaverCloudPlatform/ncloud/latest/docs/resources/nks_node_pool
#
# 버전/이미지/스펙 코드는 콘솔에서 직접 찾지 않고 data source로 동적 조회한다.
# aws-eks 모듈과 동일한 공통 계약(입력/출력 이름)을 따른다.
# ──────────────────────────────────────────────────────────────

locals {
  name = var.cluster_name
}

# ---- VPC ----
resource "ncloud_vpc" "this" {
  name            = "${local.name}-vpc"
  ipv4_cidr_block = var.vpc_cidr
}

# ---- 노드용 프라이빗 서브넷 ----
resource "ncloud_subnet" "node" {
  vpc_no         = ncloud_vpc.this.id
  name           = "${local.name}-node"
  subnet         = cidrsubnet(var.vpc_cidr, 8, 1) # 10.20.1.0/24
  zone           = var.zone
  network_acl_no = ncloud_vpc.this.default_network_acl_no
  subnet_type    = "PRIVATE"
  usage_type     = "GEN"
}

# ---- 프라이빗 로드밸런서용 서브넷 ----
resource "ncloud_subnet" "lb_private" {
  vpc_no         = ncloud_vpc.this.id
  name           = "${local.name}-lb-priv"
  subnet         = cidrsubnet(var.vpc_cidr, 8, 2) # 10.20.2.0/24
  zone           = var.zone
  network_acl_no = ncloud_vpc.this.default_network_acl_no
  subnet_type    = "PRIVATE"
  usage_type     = "LOADB"
}

# ---- 퍼블릭 로드밸런서용 서브넷 ----
resource "ncloud_subnet" "lb_public" {
  vpc_no         = ncloud_vpc.this.id
  name           = "${local.name}-lb-pub"
  subnet         = cidrsubnet(var.vpc_cidr, 8, 3) # 10.20.3.0/24
  zone           = var.zone
  network_acl_no = ncloud_vpc.this.default_network_acl_no
  subnet_type    = "PUBLIC"
  usage_type     = "LOADB"
}

# ---- 노드 접속용 로그인 키 ----
resource "ncloud_login_key" "this" {
  key_name = "${local.name}-key"
}

# ---- data sources: 버전 / 이미지 / 스펙 동적 조회 (KVM) ----
data "ncloud_nks_versions" "this" {
  hypervisor_code = "KVM"
  filter {
    name   = "value"
    values = [var.kubernetes_version]
    regex  = true
  }
}

data "ncloud_nks_server_images" "this" {
  hypervisor_code = "KVM"
  filter {
    name   = "label"
    values = [var.image_label]
    regex  = true
  }
}

data "ncloud_nks_server_products" "this" {
  software_code = data.ncloud_nks_server_images.this.images[0].value
  zone          = var.zone

  filter {
    name   = "product_type"
    values = [var.product_type]
  }

  filter {
    name   = "cpu_count"
    values = [var.cpu_count]
  }

  filter {
    name   = "memory_size"
    values = [var.memory_size]
  }
}

# ---- NKS 클러스터 (KVM) ----
resource "ncloud_nks_cluster" "this" {
  name                 = local.name
  hypervisor_code      = "KVM"
  cluster_type         = var.cluster_type
  k8s_version          = data.ncloud_nks_versions.this.versions[0].value
  login_key_name       = ncloud_login_key.this.key_name
  zone                 = var.zone
  vpc_no               = ncloud_vpc.this.id
  subnet_no_list       = [ncloud_subnet.node.id]
  lb_private_subnet_no = ncloud_subnet.lb_private.id
  lb_public_subnet_no  = ncloud_subnet.lb_public.id
  kube_network_plugin  = "cilium"
  public_network       = false
}

# ---- 노드풀 ----
resource "ncloud_nks_node_pool" "default" {
  cluster_uuid     = ncloud_nks_cluster.this.uuid
  node_pool_name   = "default"
  node_count       = var.node_desired
  software_code    = data.ncloud_nks_server_images.this.images[0].value
  server_spec_code = data.ncloud_nks_server_products.this.products[0].value
  storage_size     = var.storage_size
  subnet_no_list   = [ncloud_subnet.node.id]

  autoscale {
    enabled = true
    min     = var.node_min
    max     = var.node_max
  }
}
