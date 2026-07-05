variable "region" {
  description = "NCP 리전"
  type        = string
  default     = "KR" # 한국
}

variable "zone" {
  description = "NCP 가용 영역(zone)"
  type        = string
  default     = "KR-1"
}

variable "cluster_name" {
  description = "NKS 클러스터 이름"
  type        = string
  default     = "mcgp-ncp"
}

variable "cluster_type" {
  description = "NKS 클러스터 타입 코드(KVM 계열). 노드 정원에 따라 달라짐"
  type        = string
  default     = "SVR.VNKS.STAND.C002.M008.G003"
}

variable "kubernetes_version" {
  description = "ncloud_nks_versions data source의 value 필터(regex prefix). 주의: '1.3'은 1.30/1.31/1.35 등도 매칭되므로 정확히 지정하려면 '1.31'처럼 명시"
  type        = string
  default     = "1.35"
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
  default     = "10.20.0.0/16"
}

# ---- 노드 이미지/스펙 (data source 필터 값) ----
variable "image_label" {
  description = "워커 노드 OS 이미지 라벨 필터 (예: ubuntu-22.04)"
  type        = string
  default     = "ubuntu-24.04"
}

variable "product_type" {
  description = "워커 노드 스펙 필터 - 상품 타입 (예: STAND, HICPU, HIMEM 등 사양에 따라 다름)"
  type        = string
  default     = "HICPU"
}

variable "cpu_count" {
  description = "워커 노드 스펙 필터 - vCPU 수 (문자열)"
  type        = string
  default     = "2"
}

variable "memory_size" {
  description = "워커 노드 스펙 필터 - 메모리 크기 (예: 8GB)"
  type        = string
  default     = "4GB"
}

variable "storage_size" {
  description = "워커 노드 데이터 스토리지 크기(GB). KVM 기본 100"
  type        = number
  default     = 100
}

# ---- 노드풀 오토스케일 ----
variable "node_desired_size" {
  description = "워커 노드 기본 개수 (공통 계약: aws root와 동일 이름)"
  type        = number
  default     = 2
}

variable "node_min" {
  description = "오토스케일 최소 노드 수"
  type        = number
  default     = 1
}

variable "node_max" {
  description = "오토스케일 최대 노드 수"
  type        = number
  default     = 3
}
