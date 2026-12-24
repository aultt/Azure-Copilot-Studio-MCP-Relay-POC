locals {
  relay_hostname = "${azurerm_relay_namespace.this.name}.servicebus.windows.net"
  relay_url      = "https://${local.relay_hostname}/${azurerm_relay_hybrid_connection.mcp.name}"
}

resource "azurerm_relay_namespace" "this" {
  name                = "relay-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  sku_name            = "Standard"
  tags                = var.tags
}

# Azure creates this rule set with the namespace and azurerm cannot change it.
# API Management uses the private endpoint, which these rules do not affect.
resource "azapi_update_resource" "relay_network_rules" {
  type        = "Microsoft.Relay/namespaces/networkRuleSets@2021-11-01"
  resource_id = "${azurerm_relay_namespace.this.id}/networkRuleSets/default"

  body = {
    properties = {
      defaultAction       = "Deny"
      publicNetworkAccess = length(var.listener_public_ips) > 0 ? "Enabled" : "Disabled"
      ipRules             = [for ip in var.listener_public_ips : { ipMask = ip, action = "Allow" }]
    }
  }
}

resource "azurerm_relay_hybrid_connection" "mcp" {
  name                          = "mcp"
  resource_group_name           = azurerm_resource_group.this.name
  relay_namespace_name          = azurerm_relay_namespace.this.name
  requires_client_authorization = true
}

# Separate keys: the listener's cannot send, and API Management's cannot listen.
resource "azurerm_relay_hybrid_connection_authorization_rule" "listener" {
  name                   = "listener"
  resource_group_name    = azurerm_resource_group.this.name
  namespace_name         = azurerm_relay_namespace.this.name
  hybrid_connection_name = azurerm_relay_hybrid_connection.mcp.name
  listen                 = true
  send                   = false
  manage                 = false
}

resource "azurerm_relay_hybrid_connection_authorization_rule" "sender" {
  name                   = "sender"
  resource_group_name    = azurerm_resource_group.this.name
  namespace_name         = azurerm_relay_namespace.this.name
  hybrid_connection_name = azurerm_relay_hybrid_connection.mcp.name
  listen                 = false
  send                   = true
  manage                 = false
}

resource "azurerm_private_dns_zone" "relay" {
  name                = "privatelink.servicebus.windows.net"
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "relay" {
  name                  = "link-relay"
  resource_group_name   = azurerm_resource_group.this.name
  private_dns_zone_name = azurerm_private_dns_zone.relay.name
  virtual_network_id    = azurerm_virtual_network.this.id
  tags                  = var.tags
}

resource "azurerm_private_endpoint" "relay" {
  name                = "pe-relay-${local.name}"
  location            = azurerm_virtual_network.this.location
  resource_group_name = azurerm_resource_group.this.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "relay"
    is_manual_connection           = false
    private_connection_resource_id = azurerm_relay_namespace.this.id
    subresource_names              = ["namespace"]
  }

  private_dns_zone_group {
    name                 = "relay"
    private_dns_zone_ids = [azurerm_private_dns_zone.relay.id]
  }
}
