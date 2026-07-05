terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
# provider 설정은 root(infra/aws)에서 주입한다. 모듈은 default provider를 상속.
