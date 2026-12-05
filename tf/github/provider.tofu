terraform {
  required_providers {
    github = {
      source  = "integrations/github"
      version = "6.13.0"
    }
  }

  backend "http" {

  }
}

variable "github_webhook_secret" {
  type      = string
  sensitive = true
}

provider "github" {
  owner = "jnstockley"
}