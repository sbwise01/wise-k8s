# setup-terraform@v3 unpinned installs latest 1.x (currently 1.17.2).
# "~> 1.15.0" is 1.15.x only; "~> 1.15" matches bootstrap.
terraform {
  required_version = "~> 1.15"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    bucket = "brad-tf-state"
    key    = "wise-k8s/terraform.tfstate"
    region = "us-east-2"
  }
}
