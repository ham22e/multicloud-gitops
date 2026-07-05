terraform {
  required_version = ">= 1.6"
  required_providers {
    ncloud = {
      source  = "NaverCloudPlatform/ncloud"
      version = "~> 4.0" # KVM(server_spec_code 등) 지원
    }
  }
}
# provider 설정은 root(infra/ncp)에서 주입한다. 모듈은 default provider를 상속.
