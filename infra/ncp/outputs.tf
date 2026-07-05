output "cluster_name" {
  description = "NKS 클러스터 이름"
  value       = module.platform.cluster_name
}

output "cluster_uuid" {
  description = "NKS 클러스터 UUID"
  value       = module.platform.cluster_uuid
}

output "cluster_endpoint" {
  description = "NKS 컨트롤플레인 API 엔드포인트"
  value       = module.platform.cluster_endpoint
}

# 적용 후 kubeconfig 발급:
#   ncloud-k8s 또는 콘솔에서 kubeconfig 다운로드
# (NCP는 AWS처럼 단일 CLI 명령으로 kubeconfig를 갱신하지 않는 경우가 있어
#  콘솔/CLI 가이드를 따르세요.)
