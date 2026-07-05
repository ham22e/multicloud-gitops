terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # 상태 파일을 원격(S3)으로 옮기는 것을 권장합니다.
  # 처음엔 로컬 상태로 시작하고, 동작 확인 후 아래 주석을 풀어 마이그레이션하세요.
  # backend "s3" {
  #   bucket = "여기에-본인-tfstate-버킷명"
  #   key    = "aws/eks/terraform.tfstate"
  #   region = "ap-northeast-2"
  # }
}

provider "aws" {
  region  = var.region
  profile = var.profile
}
