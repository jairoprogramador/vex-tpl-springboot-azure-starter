terraform {
  required_version = ">= 1.9"
  required_providers {
    # Debe satisfacerlo el espejo de providers de la imagen de runtime.
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.57" }
  }
  # Los valores llegan por -backend-config.
  backend "azurerm" {}
}

# Tenant, suscripción, cliente y OIDC llegan por ARM_* (contrato azure/v1).
provider "azurerm" {
  features {}
  # Los espacios de nombres los registra `vex bootstrap` (providers: del manifiesto).
  resource_provider_registrations = "none"
  storage_use_azuread             = true
}

variable "resource_group" { type = string }
variable "location" { type = string }
variable "pull_identity_id" { type = string }
variable "project_name" { type = string }
variable "environment" { type = string }
variable "cpu" { type = number }
variable "memory" { type = string }
variable "min_replicas" { type = number }

data "azurerm_resource_group" "rg" { name = var.resource_group }

locals {
  slug = substr(replace(lower(replace(var.project_name, "_", "-")), " ", "-"), 0, 20)
  base = "${local.slug}-${var.environment}"
  # Estable mientras exista el grupo de recursos: reconectar no crea otro registro.
  name_suffix = substr(sha256(data.azurerm_resource_group.rg.id), 0, 10)
}

resource "azurerm_container_registry" "acr" {
  name                = "acrvex${local.name_suffix}"
  resource_group_name = data.azurerm_resource_group.rg.name
  location            = var.location
  sku                 = "Basic"
  admin_enabled       = false
}

resource "azurerm_container_app_environment" "env" {
  name                = "cae-${local.base}"
  resource_group_name = data.azurerm_resource_group.rg.name
  location            = var.location
}

resource "azurerm_container_app" "app" {
  name                         = local.base
  container_app_environment_id = azurerm_container_app_environment.env.id
  resource_group_name          = data.azurerm_resource_group.rg.name
  revision_mode                = "Single"

  identity {
    type         = "UserAssigned"
    identity_ids = [var.pull_identity_id]
  }

  registry {
    server   = azurerm_container_registry.acr.login_server
    identity = var.pull_identity_id
  }

  ingress {
    external_enabled = true
    target_port      = 80
    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = var.min_replicas
    max_replicas = 3
    container {
      name   = "app"
      image  = "mcr.microsoft.com/k8se/quickstart:latest"
      cpu    = var.cpu
      memory = var.memory
    }
  }

  # La imagen y el puerto los cambia el paso deploy; terraform no los revierte.
  lifecycle {
    ignore_changes = [template[0].container[0].image, ingress[0].target_port]
  }
}

output "app_url" { value = "https://${azurerm_container_app.app.ingress[0].fqdn}" }
output "app_name" { value = azurerm_container_app.app.name }
output "acr_name" { value = azurerm_container_registry.acr.name }
