# A null subscription falls back to ARM_SUBSCRIPTION_ID.
provider "azurerm" {
  subscription_id = var.subscription_id

  # Register the resource providers listed in DEPLOYMENT.md yourself.
  resource_provider_registrations = "none"

  features {}
}

provider "azapi" {
  subscription_id = var.subscription_id
}
