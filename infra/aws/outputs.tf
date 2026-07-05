output "cluster_name" {
  description = "EKS 클러스터 이름"
  value       = module.platform.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API 서버 엔드포인트"
  value       = module.platform.cluster_endpoint
}

output "region" {
  description = "배포된 리전"
  value       = var.region
}

# 적용 후 아래 명령으로 kubectl 접속 설정:
output "kubeconfig_command" {
  description = "kubectl 접속 설정 명령"
  value       = module.platform.kubeconfig_command
}

# AWS Load Balancer Controller helm 설치 시 ServiceAccount에 주입:
output "lb_controller_role_arn" {
  description = "AWS Load Balancer Controller IRSA Role ARN"
  value       = module.platform.lb_controller_role_arn
}

output "vpc_id" {
  description = "VPC ID (LB Controller helm 설치 시 필요)"
  value       = module.platform.vpc_id
}
