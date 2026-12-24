locals {
  vnet_prefix_length = tonumber(split("/", var.vnet_address_space)[1])
  # Consecutive /27 blocks: 0 = Application Gateway, 1 = API Management, 2 = private endpoints.
  subnets = [for i in range(3) : cidrsubnet(var.vnet_address_space, 27 - local.vnet_prefix_length, i)]
}

resource "azurerm_virtual_network" "this" {
  name                = "vnet-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = [var.vnet_address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "appgw" {
  name                 = "snet-appgw"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [local.subnets[0]]
}

resource "azurerm_subnet" "apim" {
  name                 = "snet-apim"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [local.subnets[1]]
}

resource "azurerm_subnet" "private_endpoints" {
  name                 = "snet-privatelink"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [local.subnets[2]]
}

# ── API Management subnet rules ──────────────────────────────────────────────

locals {
  apim_rules = {
    AllowApimManagement = {
      priority = 100, direction = "Inbound", ports = ["3443"]
      source   = "ApiManagement", destination = "VirtualNetwork"
    }
    AllowAzureLoadBalancer = {
      priority = 110, direction = "Inbound", ports = ["6390"]
      source   = "AzureLoadBalancer", destination = "VirtualNetwork"
    }
    AllowHttpsFromVnet = {
      priority = 120, direction = "Inbound", ports = ["443"]
      source   = "VirtualNetwork", destination = "VirtualNetwork"
    }
    AllowStorage = {
      priority = 100, direction = "Outbound", ports = ["443"]
      source   = "VirtualNetwork", destination = "Storage"
    }
    AllowSql = {
      priority = 110, direction = "Outbound", ports = ["1433"]
      source   = "VirtualNetwork", destination = "Sql"
    }
    AllowKeyVault = {
      priority = 120, direction = "Outbound", ports = ["443"]
      source   = "VirtualNetwork", destination = "AzureKeyVault"
    }
    AllowMonitor = {
      priority = 130, direction = "Outbound", ports = ["443", "1886"]
      source   = "VirtualNetwork", destination = "AzureMonitor"
    }
  }
}

resource "azurerm_network_security_group" "apim" {
  name                = "nsg-apim-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags

  dynamic "security_rule" {
    for_each = local.apim_rules
    content {
      name                       = security_rule.key
      priority                   = security_rule.value.priority
      direction                  = security_rule.value.direction
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_ranges    = security_rule.value.ports
      source_address_prefix      = security_rule.value.source
      destination_address_prefix = security_rule.value.destination
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "apim" {
  subnet_id                 = azurerm_subnet.apim.id
  network_security_group_id = azurerm_network_security_group.apim.id
}

# ── Application Gateway subnet rules ─────────────────────────────────────────

resource "azurerm_network_security_group" "appgw" {
  name                = "nsg-appgw-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags

  # Azure manages Application Gateway v2 through these ports.
  security_rule {
    name                       = "AllowGatewayManager"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "65200-65535"
    source_address_prefix      = "GatewayManager"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "AllowAzureLoadBalancer"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "AzureLoadBalancer"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "AllowPowerPlatform"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "PowerPlatformPlex"
    destination_address_prefix = "*"
  }

  # Copilot Studio's connectors leave through this tag, and not always from the
  # region you expect, so it is not narrowed to one.
  security_rule {
    name                       = "AllowConnectors"
    priority                   = 130
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "AzureConnectors"
    destination_address_prefix = "*"
  }

  dynamic "security_rule" {
    for_each = length(var.extra_client_cidrs) > 0 ? [1] : []
    content {
      name                       = "AllowExtraClients"
      priority                   = 140
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "443"
      source_address_prefixes    = var.extra_client_cidrs
      destination_address_prefix = "*"
    }
  }

  security_rule {
    name                       = "DenyOtherInbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "appgw" {
  subnet_id                 = azurerm_subnet.appgw.id
  network_security_group_id = azurerm_network_security_group.appgw.id
}

# ── Private DNS ──────────────────────────────────────────────────────────────

# One zone per hostname, not one for all of azure-api.net: a shared zone would
# hide every other API Management service from this VNet.
locals {
  apim_hostnames = {
    gateway       = "${azurerm_api_management.this.name}.azure-api.net"
    configuration = "${azurerm_api_management.this.name}.configuration.azure-api.net"
    management    = "${azurerm_api_management.this.name}.management.azure-api.net"
    portal        = "${azurerm_api_management.this.name}.portal.azure-api.net"
    developer     = "${azurerm_api_management.this.name}.developer.azure-api.net"
    scm           = "${azurerm_api_management.this.name}.scm.azure-api.net"
  }
}

resource "azurerm_private_dns_zone" "apim" {
  for_each            = local.apim_hostnames
  name                = each.value
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags
}

resource "azurerm_private_dns_a_record" "apim" {
  for_each            = local.apim_hostnames
  name                = "@"
  zone_name           = azurerm_private_dns_zone.apim[each.key].name
  resource_group_name = azurerm_resource_group.this.name
  ttl                 = 300
  records             = [azurerm_api_management.this.private_ip_addresses[0]]
}

resource "azurerm_private_dns_zone_virtual_network_link" "apim" {
  for_each              = local.apim_hostnames
  name                  = "link-${each.key}"
  resource_group_name   = azurerm_resource_group.this.name
  private_dns_zone_name = azurerm_private_dns_zone.apim[each.key].name
  virtual_network_id    = azurerm_virtual_network.this.id
  tags                  = var.tags
}
