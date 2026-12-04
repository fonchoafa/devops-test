terraform {
  backend "gcs" {
    bucket = "devops-test-516703-tfstate"
    prefix = "terraform/state"
  }

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.0"
    }
    # Used by the cloud-sql module for the instance name suffix
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
