resource "random_id" "suffix" {
  byte_length = 3
}

locals {
  # API Management and Relay names are globally unique.
  name = "${var.name_prefix}-${random_id.suffix.hex}"
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${local.name}"
  location = var.location
  tags     = var.tags
}
