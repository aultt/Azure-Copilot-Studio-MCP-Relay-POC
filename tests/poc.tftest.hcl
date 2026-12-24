# Offline: every provider is mocked, so no credentials or Azure calls are needed.
mock_provider "azurerm" {
  mock_resource "azurerm_resource_group" {
    defaults = { id = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example" }
  }
  mock_resource "azurerm_virtual_network" {
    defaults = { id = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.Network/virtualNetworks/vnet" }
  }
  mock_resource "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet" }
  }
  mock_resource "azurerm_network_security_group" {
    defaults = { id = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.Network/networkSecurityGroups/nsg" }
  }
  mock_resource "azurerm_public_ip" {
    defaults = {
      id         = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.Network/publicIPAddresses/pip"
      ip_address = "203.0.113.20"
    }
  }
  mock_resource "azurerm_web_application_firewall_policy" {
    defaults = { id = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.Network/applicationGatewayWebApplicationFirewallPolicies/waf" }
  }
  mock_resource "azurerm_private_dns_zone" {
    defaults = { id = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.Network/privateDnsZones/zone" }
  }
  mock_resource "azurerm_relay_namespace" {
    defaults = { id = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.Relay/namespaces/relay" }
  }
  mock_resource "azurerm_relay_hybrid_connection_authorization_rule" {
    defaults = { primary_key = "mock-value" }
  }
  mock_resource "azurerm_api_management" {
    defaults = {
      id                   = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim"
      private_ip_addresses = ["10.100.0.36"]
    }
  }
  mock_resource "azurerm_api_management_product" {
    defaults = { id = "/subscriptions/00000000-0000-4000-8000-000000000003/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim/products/mcp" }
  }
}

mock_provider "azapi" {}

mock_provider "random" {
  mock_resource "random_id" {
    defaults = { hex = "a1b2c3" }
  }
}

variables {
  publisher_email            = "apim@example.com"
  public_hostname            = "mcp.example.com"
  tls_certificate_pfx_base64 = "ZXhhbXBsZQ=="
  tls_certificate_password   = "example"
  listener_public_ips        = ["203.0.113.10"]
  listener_image             = "registry.example.com/relay-listener:1.0.0"
}

run "public_entry" {
  command = apply

  assert {
    condition     = toset([for l in azurerm_application_gateway.this.http_listener : l.protocol]) == toset(["Https"])
    error_message = "The public endpoint must be HTTPS only."
  }
  assert {
    condition     = toset([for r in azurerm_network_security_group.appgw.security_rule : r.source_address_prefix if r.access == "Allow" && r.destination_port_range == "443"]) == toset(["PowerPlatformPlex", "AzureConnectors"])
    error_message = "By default only Copilot Studio's service tags may connect."
  }
  assert {
    condition     = azurerm_web_application_firewall_policy.this.policy_settings[0].mode == "Prevention" && azurerm_application_gateway.this.autoscale_configuration[0].min_capacity == 1
    error_message = "The WAF must block, and the gateway must never scale to zero."
  }
  assert {
    condition     = azurerm_api_management.this.virtual_network_type == "Internal"
    error_message = "API Management must have no public endpoint."
  }
}

run "network" {
  command = apply

  assert {
    condition     = local.subnets == ["10.100.0.0/27", "10.100.0.32/27", "10.100.0.64/27"]
    error_message = "Subnets must be separate /27 blocks."
  }
  assert {
    condition     = !contains([for z in azurerm_private_dns_zone.apim : z.name], "azure-api.net")
    error_message = "DNS zones must cover only this service's hostnames."
  }
}

run "relay" {
  command = apply

  assert {
    condition     = azapi_update_resource.relay_network_rules.body.properties.defaultAction == "Deny" && azapi_update_resource.relay_network_rules.body.properties.ipRules == [{ ipMask = "203.0.113.10", action = "Allow" }]
    error_message = "Only the listener's address may reach Relay over the internet."
  }
  assert {
    condition     = azurerm_relay_hybrid_connection.mcp.requires_client_authorization
    error_message = "Relay must require a token from senders."
  }
  assert {
    condition     = !azurerm_relay_hybrid_connection_authorization_rule.listener.send && !azurerm_relay_hybrid_connection_authorization_rule.sender.listen
    error_message = "Each Relay key must do only its own job."
  }
}

run "policy" {
  command = apply

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.mcp.xml_content, "calls=\"120\"") && strcontains(azurerm_api_management_api_policy.mcp.xml_content, "base-url=\"https://relay-mcprelay-a1b2c3.servicebus.windows.net/mcp\"")
    error_message = "The policy must limit calls and send them to Relay."
  }
  assert {
    condition     = strcontains(azurerm_api_management_api_policy.mcp.xml_content, "name=\"X-API-Key\" exists-action=\"delete\"") && !strcontains(azurerm_api_management_api_policy.mcp.xml_content, "mock-value")
    error_message = "The API key must not be forwarded, and the policy must not contain the Relay key."
  }
}

run "generated_files" {
  command = apply

  assert {
    condition     = yamldecode(output.copilot_studio_connector).paths["/mcp"].post["x-ms-agentic-protocol"] == "mcp-streamable-1.0" && output.mcp_url == "https://${yamldecode(output.copilot_studio_connector).host}${yamldecode(output.copilot_studio_connector).basePath}/mcp"
    error_message = "The connector must describe an MCP server at mcp_url."
  }
  assert {
    condition     = yamldecode(split("---\n", output.listener_manifest)[2]).spec.template.spec.containers[0].image == "registry.example.com/relay-listener:1.0.0" && !strcontains(output.listener_manifest, "mock-value")
    error_message = "The manifest must run your image and hold no secret."
  }
}

run "private_listener" {
  command = apply
  variables { listener_public_ips = [] }

  assert {
    condition     = azapi_update_resource.relay_network_rules.body.properties.publicNetworkAccess == "Disabled"
    error_message = "Without listener addresses, Relay must have no public access."
  }
}

run "rejects_open_relay" {
  command = plan
  variables { listener_public_ips = ["0.0.0.0/0"] }
  expect_failures = [var.listener_public_ips]
}

run "rejects_open_front_door" {
  command = plan
  variables { extra_client_cidrs = ["0.0.0.0/0"] }
  expect_failures = [var.extra_client_cidrs]
}

run "rejects_url_as_hostname" {
  command = plan
  variables { public_hostname = "https://mcp.example.com" }
  expect_failures = [var.public_hostname]
}

run "rejects_backend_with_path" {
  command = plan
  variables { mcp_backend_url = "http://proxmox-mcp.mcp:8080/mcp" }
  expect_failures = [var.mcp_backend_url]
}
