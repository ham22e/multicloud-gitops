# ---- 공통 계약 출력 ----
output "cluster_name" {
  description = "NKS 클러스터 이름"
  value       = ncloud_nks_cluster.this.name
}

output "cluster_endpoint" {
  description = "NKS 컨트롤플레인 API 엔드포인트"
  value       = ncloud_nks_cluster.this.endpoint
}

# ---- NCP 고유 출력 ----
output "cluster_uuid" {
  description = "NKS 클러스터 UUID"
  value       = ncloud_nks_cluster.this.uuid
}
