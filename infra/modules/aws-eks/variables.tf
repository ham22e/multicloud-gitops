# ---- 공통 계약 (ncp-nks 모듈과 동일한 이름) ----
variable "cluster_name" {
  description = "클러스터 이름"
  type        = string
}

variable "kubernetes_version" {
  description = "쿠버네티스 버전"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR 블록"
  type        = string
}

variable "node_desired" {
  description = "워커 노드 기본 개수"
  type        = number
}

variable "node_min" {
  description = "워커 노드 최소 개수"
  type        = number
}

variable "node_max" {
  description = "워커 노드 최대 개수"
  type        = number
}

# ---- AWS 고유 입력 ----
variable "node_instance_type" {
  description = "워커 노드 인스턴스 타입"
  type        = string
}

variable "region" {
  description = "배포 리전 (kubeconfig 명령 출력용)"
  type        = string
}
