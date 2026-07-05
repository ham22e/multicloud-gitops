terraform {
  required_version = ">= 1.6"
  required_providers {
    ncloud = {
      source  = "NaverCloudPlatform/ncloud"
      version = "~> 4.0" # KVM(server_spec_code 등) 지원. 최신: 4.0.5
    }
  }
}

# 인증: 환경변수로 주입 (provider 블록에 키를 넣지 않는다)
#   export NCLOUD_ACCESS_KEY="..."
#   export NCLOUD_SECRET_KEY="..."
provider "ncloud" {
  region      = var.region
  site        = "public"
  support_vpc = true # NKS는 VPC 환경 필수
}
