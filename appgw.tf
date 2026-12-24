resource "azurerm_public_ip" "appgw" {
  name                = "pip-appgw-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags

  lifecycle {
    # Azure can add its own tags, which would otherwise force a new address.
    ignore_changes = [ip_tags]
  }
}

resource "azurerm_web_application_firewall_policy" "this" {
  name                = "waf-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags

  policy_settings {
    enabled                     = true
    mode                        = var.waf_mode
    request_body_check          = true
    max_request_body_size_in_kb = 128
  }

  managed_rules {
    managed_rule_set {
      type    = "OWASP"
      version = "3.2"
    }
  }
}

# HTTPS only: there is no listener on port 80, not even a redirect.
resource "azurerm_application_gateway" "this" {
  name                = "agw-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  firewall_policy_id  = azurerm_web_application_firewall_policy.this.id
  tags                = var.tags

  sku {
    name = "WAF_v2"
    tier = "WAF_v2"
  }

  # With a minimum of 0, an idle gateway was stopped completely.
  autoscale_configuration {
    min_capacity = 1
    max_capacity = 2
  }

  gateway_ip_configuration {
    name      = "gateway"
    subnet_id = azurerm_subnet.appgw.id
  }

  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.appgw.id
  }

  frontend_port {
    name = "https"
    port = 443
  }

  ssl_certificate {
    name     = "public"
    data     = var.tls_certificate_pfx_base64
    password = var.tls_certificate_password
  }

  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101"
  }

  http_listener {
    name                           = "https"
    frontend_ip_configuration_name = "public"
    frontend_port_name             = "https"
    protocol                       = "Https"
    ssl_certificate_name           = "public"
    host_name                      = var.public_hostname
  }

  backend_address_pool {
    name  = "apim"
    fqdns = [local.apim_hostnames.gateway]
  }

  # API Management's default certificate is publicly trusted, so the connection
  # is verified without adding a root certificate.
  backend_http_settings {
    name                  = "apim"
    protocol              = "Https"
    port                  = 443
    host_name             = local.apim_hostnames.gateway
    cookie_based_affinity = "Disabled"
    request_timeout       = 60
    probe_name            = "apim"
  }

  probe {
    name                = "apim"
    protocol            = "Https"
    host                = local.apim_hostnames.gateway
    path                = "/status-0123456789abcdef"
    interval            = 30
    timeout             = 30
    unhealthy_threshold = 3
  }

  request_routing_rule {
    name                       = "apim"
    priority                   = 100
    rule_type                  = "Basic"
    http_listener_name         = "https"
    backend_address_pool_name  = "apim"
    backend_http_settings_name = "apim"
  }

  # It needs the subnet rules to start, and DNS to find API Management.
  depends_on = [
    azurerm_subnet_network_security_group_association.appgw,
    azurerm_private_dns_a_record.apim,
    azurerm_private_dns_zone_virtual_network_link.apim,
  ]
}
