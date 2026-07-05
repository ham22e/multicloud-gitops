variable "profile" {
  description = "AWS 프로파일"
  type        = string
}

variable "region" {
  description = "AWS 리전"
  type        = string
  default     = "ap-northeast-2" # 서울
}

variable "cluster_name" {
  description = "EKS 클러스터 이름"
  type        = string
  default     = "mcgp-aws"
}

variable "kubernetes_version" {
  description = "EKS 쿠버네티스 버전"
  type        = string
  default     = "1.35"
}

variable "vpc_cidr" {
  description = "VPC CIDR 블록"
  type        = string
  default     = "10.10.0.0/16"
}

variable "node_instance_type" {
  description = "워커 노드 인스턴스 타입"
  type        = string
  default     = "t3.medium"
}

variable "node_desired_size" {
  # 기반 앱은 2로 충분. Stage 6 관측성 스택(kube-prometheus-stack + Loki)까지 올리면 t3.medium의
  # 파드 개수 상한(노드당 17개, VPC CNI ENI/IP 제약)에 걸려 DaemonSet(promtail 등)이 Pending 된다 → 3 필요.
  # 단, EKS 모듈이 desired_size를 ignore_changes로 무시하므로 "실행 중" 클러스터는 이 값을 바꿔 apply해도
  # 안 늘어난다 → `aws eks update-nodegroup-config ... desiredSize=3` 으로 직접 올린다(신규 생성 시엔 반영됨).
  # 근본 대안: VPC CNI prefix delegation으로 max-pods 상향(노드 재생성 필요). 상세: docs/getting-started.md Stage 6
  description = "워커 노드 기본 개수"
  type        = number
  default     = 2
}

variable "node_min" {
  description = "워커 노드 최소 개수"
  type        = number
  default     = 1
}

variable "node_max" {
  description = "워커 노드 최대 개수"
  type        = number
  default     = 3
}
