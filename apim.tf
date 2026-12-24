# Internal mode: API Management answers only on a private address in the VNet.
# The Application Gateway is the only way in from the internet.
resource "azurerm_api_management" "this" {
  name                = "apim-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  publisher_name      = var.publisher_name
  publisher_email     = var.publisher_email
  sku_name            = var.apim_sku
  tags                = var.tags

  virtual_network_type = "Internal"
  virtual_network_configuration {
    subnet_id = azurerm_subnet.apim.id
  }

  # The service cannot activate until its subnet has the required rules.
  depends_on = [azurerm_subnet_network_security_group_association.apim]
}

resource "azurerm_api_management_api" "mcp" {
  name                  = "mcp"
  resource_group_name   = azurerm_resource_group.this.name
  api_management_name   = azurerm_api_management.this.name
  revision              = "1"
  display_name          = "MCP server"
  path                  = var.api_path
  protocols             = ["https"]
  api_type              = "http"
  subscription_required = true

  subscription_key_parameter_names {
    header = "X-API-Key"
    query  = "subscription-key"
  }
}

# Copilot Studio only needs POST, which carries every JSON-RPC call.
resource "azurerm_api_management_api_operation" "mcp" {
  operation_id        = "mcp-post"
  api_name            = azurerm_api_management_api.mcp.name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this.name
  display_name        = "MCP"
  method              = "POST"
  url_template        = "/mcp"
}

resource "azurerm_api_management_named_value" "relay_sender_key" {
  name                = "relay-sender-key"
  resource_group_name = azurerm_resource_group.this.name
  api_management_name = azurerm_api_management.this.name
  display_name        = "relay-sender-key"
  secret              = true
  value               = azurerm_relay_hybrid_connection_authorization_rule.sender.primary_key
}

resource "azurerm_api_management_api_policy" "mcp" {
  api_name            = azurerm_api_management_api.mcp.name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this.name

  xml_content = templatefile("${path.module}/policies/mcp.xml.tftpl", {
    relay_url        = local.relay_url
    sender_key_name  = azurerm_relay_hybrid_connection_authorization_rule.sender.name
    calls_per_minute = var.rate_limit_calls_per_minute
  })

  # The policy names this value only inside its text.
  depends_on = [azurerm_api_management_named_value.relay_sender_key]
}

resource "azurerm_api_management_product" "mcp" {
  product_id            = "mcp"
  api_management_name   = azurerm_api_management.this.name
  resource_group_name   = azurerm_resource_group.this.name
  display_name          = "MCP"
  description           = "On-premises MCP server through Azure Relay"
  subscription_required = true
  approval_required     = true
  subscriptions_limit   = 1
  published             = true
}

resource "azurerm_api_management_product_api" "mcp" {
  api_name            = azurerm_api_management_api.mcp.name
  product_id          = azurerm_api_management_product.mcp.product_id
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this.name
}

# One key per client, so each can be limited and revoked on its own.
resource "azurerm_api_management_subscription" "copilot_studio" {
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this.name
  product_id          = azurerm_api_management_product.mcp.id
  display_name        = "copilot-studio"
  state               = "active"
  allow_tracing       = false
}
