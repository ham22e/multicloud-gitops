# ---- 공통 계약 (aws-eks 모듈과 동일한 이름) ----
variable "cluster_name" {
  description = "클러스터 이름"
  type        = string
}

variable "kubernetes_version" {
  description = "ncloud_nks_versions data source의 value 필터(regex prefix). 주의: '1.3'은 1.30/1.31/1.35 등도 매칭됨. AWS 모듈은 정확한 버전 문자열을 받는 점과 다름"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
}

variable "node_desired" {
  description = "노드풀 초기 노드 수"
  type        = number
}

variable "node_min" {
  description = "오토스케일 최소 노드 수"
  type        = number
}

variable "node_max" {
  description = "오토스케일 최대 노드 수"
  type        = number
}

# ---- NCP 고유 입력 ----
variable "zone" {
  description = "NCP 가용 영역(zone)"
  type        = string
}

variable "cluster_type" {
  description = "NKS 클러스터 타입 코드(KVM 계열). 노드 정원에 따라 달라짐"
  type        = string
}

variable "image_label" {
  description = "워커 노드 OS 이미지 라벨 필터 (예: ubuntu-22.04)"
  type        = string
}

variable "product_type" {
  description = "워커 노드 스펙 필터 - 상품 타입 (예: STAND, HICPU, HIMEM 등 사양에 따라 다름)"
  type        = string
}

variable "cpu_count" {
  description = "워커 노드 스펙 필터 - vCPU 수 (문자열)"
  type        = string
}

variable "memory_size" {
  description = "워커 노드 스펙 필터 - 메모리 크기 (예: 8GB)"
  type        = string
}

variable "storage_size" {
  description = "워커 노드 데이터 스토리지 크기(GB). KVM 기본 100"
  type        = number
}
