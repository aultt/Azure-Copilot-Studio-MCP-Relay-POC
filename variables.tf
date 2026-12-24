# ── Required ─────────────────────────────────────────────────────────────────

variable "publisher_email" {
  description = "Contact address API Management shows for the publisher. Azure sends service notices to it."
  type        = string
}

variable "public_hostname" {
  description = "Hostname Copilot Studio calls, for example mcp.example.com. You create its DNS record after the first apply."
  type        = string

  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.public_hostname))
    error_message = "public_hostname must be a lowercase DNS name such as mcp.example.com."
  }
}

variable "tls_certificate_pfx_base64" {
  description = "Base64 of a PFX with the certificate for public_hostname, its chain and its private key. The issuer must be publicly trusted. Set it with TF_VAR_tls_certificate_pfx_base64. It is stored in state."
  type        = string
  sensitive   = true
}

variable "tls_certificate_password" {
  description = "Password of the PFX. Set it with TF_VAR_tls_certificate_password. It is stored in state."
  type        = string
  sensitive   = true
}

variable "listener_public_ips" {
  description = "Public IPv4 addresses or CIDR blocks the on-premises listener connects from. Only these may reach Azure Relay over the internet. An empty list closes public access: the listener then needs its own private route to the VNet."
  type        = list(string)

  validation {
    condition     = alltrue([for ip in var.listener_public_ips : can(cidrhost(strcontains(ip, "/") ? ip : "${ip}/32", 0)) && !endswith(ip, "/0")])
    error_message = "listener_public_ips must be IPv4 addresses or CIDR blocks, and not a /0."
  }
}

variable "listener_image" {
  description = "Image you built from the listener folder, for example registry.example.com/relay-listener:1.0.0."
  type        = string
}

# ── Optional ─────────────────────────────────────────────────────────────────

variable "subscription_id" {
  description = "Azure subscription. Null uses ARM_SUBSCRIPTION_ID."
  type        = string
  default     = null
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "centralus"
}

variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
  default     = "mcprelay"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{2,11}$", var.name_prefix))
    error_message = "name_prefix must be 3-12 lowercase letters and digits, starting with a letter."
  }
}

variable "vnet_address_space" {
  description = "Address block for the VNet, /16 to /22. Subnets are cut from it."
  type        = string
  default     = "10.100.0.0/16"

  validation {
    condition     = can(cidrhost(var.vnet_address_space, 0)) && try(tonumber(split("/", var.vnet_address_space)[1]) >= 16 && tonumber(split("/", var.vnet_address_space)[1]) <= 22, false)
    error_message = "vnet_address_space must be a CIDR block between /16 and /22."
  }
}

variable "publisher_name" {
  description = "Publisher name API Management shows."
  type        = string
  default     = "Example"
}

variable "apim_sku" {
  description = "API Management SKU. Internal VNet mode needs Developer or Premium; Developer has no SLA."
  type        = string
  default     = "Developer_1"

  validation {
    condition     = can(regex("^(Developer_1|Premium_[1-9][0-9]*)$", var.apim_sku))
    error_message = "Internal VNet mode needs Developer_1 or Premium_<units>."
  }
}

variable "waf_mode" {
  description = "Prevention blocks requests that match a WAF rule. Detection only logs them."
  type        = string
  default     = "Prevention"

  validation {
    condition     = contains(["Prevention", "Detection"], var.waf_mode)
    error_message = "waf_mode must be Prevention or Detection."
  }
}

variable "extra_client_cidrs" {
  description = "More sources allowed to reach the public endpoint, for example your own address for testing. Copilot Studio's service tags are always allowed."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.extra_client_cidrs : can(cidrhost(c, 0)) && !endswith(c, "/0")])
    error_message = "extra_client_cidrs must be CIDR blocks, and not a /0."
  }
}

variable "api_path" {
  description = "Path the API is published under: Copilot Studio POSTs to /<api_path>/mcp."
  type        = string
  default     = "proxmox"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]*$", var.api_path))
    error_message = "api_path must be lowercase letters, digits and hyphens."
  }
}

variable "mcp_backend_url" {
  description = "Base URL of the MCP server as the listener pod sees it, without /mcp and without a trailing slash."
  type        = string
  default     = "http://proxmox-mcp.mcp.svc.cluster.local:8080"

  validation {
    condition     = can(regex("^http://[A-Za-z0-9.:-]+$", var.mcp_backend_url))
    error_message = "mcp_backend_url must look like http://name.namespace.svc.cluster.local:8080, with no path. The listener does not support HTTPS."
  }
}

variable "rate_limit_calls_per_minute" {
  description = "Calls allowed per minute for each subscription key."
  type        = number
  default     = 120

  validation {
    condition     = var.rate_limit_calls_per_minute >= 1 && floor(var.rate_limit_calls_per_minute) == var.rate_limit_calls_per_minute
    error_message = "rate_limit_calls_per_minute must be a whole number of at least 1."
  }
}

variable "tags" {
  description = "Tags for all resources that support them."
  type        = map(string)
  default     = {}
}
