# Deployment

## Prerequisites

**Azure**

- `Contributor` on the subscription.
- Resource providers `Microsoft.ApiManagement`, `Microsoft.Network` and
  `Microsoft.Relay`. Register each with `az provider register --namespace <name>`.
- A DNS name you control, and a certificate for it from a publicly trusted issuer, as
  a password-protected PFX that includes the chain.

**On-premises**

- A Kubernetes cluster with outbound TCP 443, `kubectl`, and a container registry it
  can pull from.
- The public address the cluster's traffic leaves from. If it changes, update
  `listener_public_ips`.
- An MCP server in the cluster that speaks streamable HTTP at `/mcp`. The example
  expects a Service `proxmox-mcp` in namespace `mcp` on port 8080. Any MCP server
  works: set `mcp_backend_url`.

**Copilot Studio**

- Permission to add tools to an agent, and a data policy that allows custom
  connectors. The agent can be in a different Entra tenant from the Azure
  subscription, because it uses the public endpoint.

## 1. Build the listener

```sh
docker build -t registry.example.com/relay-listener:1.0.0 listener
docker push registry.example.com/relay-listener:1.0.0
```

## 2. Azure

```sh
az login
export ARM_SUBSCRIPTION_ID="<your-subscription-id>"
export TF_VAR_tls_certificate_pfx_base64="$(base64 < cert.pfx | tr -d '\n')"
export TF_VAR_tls_certificate_password="<password>"
cp terraform.tfvars.example terraform.tfvars   # change every value
tofu init
tofu plan
tofu apply
```

Create an A record for `public_hostname` with the address from
`tofu output -raw public_ip`.

## 3. Start the listener

```sh
tofu output -raw listener_manifest > listener.generated.yaml
kubectl apply -f listener.generated.yaml
tofu output -raw listener_secret_env |
  kubectl -n relay-listener create secret generic relay-listener --from-env-file=/dev/stdin
kubectl -n relay-listener rollout status deploy/relay-listener
```

The pod waits for the secret, then becomes ready when it is connected to Relay. If the
MCP server's namespace has network policies, allow traffic from namespace
`relay-listener`.

## 4. Verify without Copilot Studio

The firewall admits only Copilot Studio, so first add your own address to
`extra_client_cidrs` ([example](examples/README.md)). Take `URL` from
`tofu output -raw mcp_url` and `API_KEY` from
`tofu output -raw copilot_studio_api_key`:

```sh
curl -sS -i "$URL" -H "X-API-Key: $API_KEY" -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"curl","version":"1"}}}'
```

Expect `200` and the server's name. Without the key, expect `401`.

## 5. Connect Copilot Studio

See [copilot](copilot/README.md).

## Rotate credentials

**API key.** Regenerate the subscription's key in API Management, run `tofu apply`, then
update the Copilot Studio connection.

**Relay listener key.** Regenerate it, run `tofu apply`, replace the Kubernetes secret, and
restart the listener. It reads the key only at start:

```sh
tofu output -raw listener_secret_env |
  kubectl -n relay-listener create secret generic relay-listener \
    --from-env-file=/dev/stdin --dry-run=client -o yaml | kubectl apply -f -
kubectl -n relay-listener rollout restart deploy/relay-listener
```

Do the same whenever the Relay namespace is recreated: its keys change.

**Certificate.** Set the two variables to the new PFX and run `tofu apply`. Nothing
renews it for you.

## Troubleshooting

| Symptom | Cause |
|---------|-------|
| Copilot Studio times out, `curl` from your address works | The network security group does not admit the connector's source. Its traffic has arrived from `AzureConnectors`, in more than one region. |
| 403 from the Application Gateway | A WAF rule matched. Set `waf_mode = "Detection"`, find the rule in the WAF log, and add an exclusion for it. Tool arguments can look like an attack. |
| 502 from the Application Gateway | API Management is still starting, or its probe fails. |
| 401 with a JSON body | Missing or wrong `X-API-Key`. |
| 404 from Relay | No listener is connected. |
| 502 with an empty body | The listener cannot reach the MCP server. Its log has the reason. |
| Listener log shows 401 | Old Relay key. See *Rotate credentials*. |
| Listener cannot connect, or gets 403 | Its public address is not in `listener_public_ips`. |
| 504, or an error after a minute | Relay and the Application Gateway wait at most 60 seconds for a tool. |
| 421 from the MCP server | It checks the `Host` header: allow the name in `mcp_backend_url`. |
| 429 | Over the rate limit. `Retry-After` says how long to wait. |

## Remove

```sh
kubectl delete namespace relay-listener
tofu destroy
```

## What has been tested

**Live, in a home lab, April to August 2026:** Application Gateway WAF_v2 with OWASP
3.2 in Prevention mode and HTTPS, in front of API Management in internal mode, the
Relay token policy, the Relay private endpoint, and an earlier version of the listener on
k3s in front of a Proxmox MCP server. The two service tags come from that time.
There is no saved result of a complete call from Copilot Studio.

**Offline only:**

- this combined stack;
- allowing the listener by public address: the lab's Relay had no public access, and
  its listener connected through a VPN;
- a certificate given directly to the Application Gateway: the lab used Key Vault;
- the generated connector definition, the forced `Accept` header, and one DNS zone per
  hostname;
- the listener's restart after five minutes without a connection.

The Terraform tests use mocked providers. The listener's tests run the real Relay library
against a local stand-in, not Azure.
