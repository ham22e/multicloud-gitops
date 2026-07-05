# ---- 공통 계약 출력 ----
output "cluster_name" {
  description = "EKS 클러스터 이름"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API 서버 엔드포인트"
  value       = module.eks.cluster_endpoint
}

# ---- AWS 고유 출력 ----
output "kubeconfig_command" {
  description = "kubectl 접속 설정 명령"
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

# AWS Load Balancer Controller helm 설치 시 ServiceAccount에 주입할 Role ARN
output "lb_controller_role_arn" {
  description = "AWS Load Balancer Controller IRSA Role ARN"
  value       = module.lb_controller_irsa.arn
}

output "vpc_id" {
  description = "VPC ID (LB Controller helm 설치 시 필요)"
  value       = module.vpc.vpc_id
}
