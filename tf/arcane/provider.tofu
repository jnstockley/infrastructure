terraform {
  required_providers {
    arcane = {
      source  = "HellsCrimson/arcane"
      version = "2.0.0"
    }
  }

  backend "http" {}
}

provider "arcane" {
  endpoint = var.arcane_endpoint
  api_key  = var.arcane_api_key
}

variable "arcane_endpoint" {
  description = "Arcane manager API URL"
  type        = string
  default     = "https://arcane.local.jstockley.com/api"
}

variable "arcane_api_key" {
  description = "Arcane API key"
  type        = string
  sensitive   = true
  ephemeral   = true
}
