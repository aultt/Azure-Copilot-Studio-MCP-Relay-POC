output "public_ip" {
  description = "Address for the DNS A record of public_hostname."
  value       = azurerm_public_ip.appgw.ip_address
}

output "mcp_url" {
  description = "URL Copilot Studio calls."
  value       = "https://${var.public_hostname}/${var.api_path}/mcp"
}

output "copilot_studio_api_key" {
  description = "Subscription key for Copilot Studio. It is sent as X-API-Key."
  value       = azurerm_api_management_subscription.copilot_studio.primary_key
  sensitive   = true
}

output "copilot_studio_connector" {
  description = "OpenAPI definition for a Power Platform custom connector."
  value = templatefile("${path.module}/copilot/connector.yaml.tftpl", {
    hostname = var.public_hostname
    api_path = var.api_path
  })
}

output "relay_hostname" {
  description = "Host the listener connects to on TCP 443."
  value       = local.relay_hostname
}

output "listener_manifest" {
  description = "Kubernetes manifest for the listener. Contains no secret."
  value = templatefile("${path.module}/listener/kubernetes.yaml.tftpl", {
    image             = var.listener_image
    relay_hostname    = local.relay_hostname
    hybrid_connection = azurerm_relay_hybrid_connection.mcp.name
    key_name          = azurerm_relay_hybrid_connection_authorization_rule.listener.name
    target_url        = var.mcp_backend_url
  })
}

output "listener_secret_env" {
  description = "The listener's Relay key as a key=value line for `kubectl create secret --from-env-file`."
  value       = "key=${azurerm_relay_hybrid_connection_authorization_rule.listener.primary_key}"
  sensitive   = true
}
