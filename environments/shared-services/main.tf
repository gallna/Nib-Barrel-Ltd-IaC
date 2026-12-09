terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
}


module "observability_security" {
  source = "../../modules/observability-security"

  environment              = "shared-services"
  enable_chaos_experiments = false
}
provider "aws" {
  alias  = "dr"
  region = "eu-west-1"
}

module "foundation" {
  source = "../../modules/foundation"

  environment           = "shared-services"
  project               = "gm"
  create_organization   = false
  enable_service_quotas = false
  enable_dr_replicas    = false
  github_org            = "Nib-Barrel-Ltd"
  github_repo           = "Nib-Barrel-Ltd-IaC"

  providers = {
    aws    = aws
    aws.dr = aws.dr
  }
}
