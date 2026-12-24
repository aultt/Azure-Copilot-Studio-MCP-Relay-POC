# Copilot Studio to On-Premises MCP PoC

Terraform/OpenTofu example that lets a Microsoft Copilot Studio agent call an MCP
server on your own network, **without opening any inbound port there**. Requests go
through a web application firewall, API Management and Azure Relay. A small listener
in your Kubernetes cluster picks them up over a connection it opened itself.

⚠️ This exact stack has only been tested offline. An earlier version ran in a home
lab in 2026. See [what has been tested](DEPLOYMENT.md#what-has-been-tested).

This is a proof of concept, not a production baseline or compliance
certification. All names, IDs and addresses here are examples.

## Architecture

![Copilot Studio to MCP architecture](architecture.png)

The image is rendered from [architecture.mmd](architecture.mmd):

```sh
npx --yes --package @mermaid-js/mermaid-cli mmdc -i architecture.mmd -o architecture.png -b white -s 2
```

## Layout

| Path | Purpose |
|------|---------|
| `main.tf` | Names and resource group |
| `network.tf` | VNet, subnets, network security groups, API Management DNS |
| `appgw.tf` | Public address, WAF policy, Application Gateway |
| `apim.tf`, [policies](policies/mcp.xml.tftpl) | API Management, API, client key, policy that signs Relay tokens |
| `relay.tf` | Relay, its network rules and private endpoint |
| [listener](listener/README.md) | Node.js listener, Dockerfile, Kubernetes manifest, tests |
| [copilot](copilot/README.md) | Connector definition for Copilot Studio |
| [examples](examples/README.md) | Variable files for common setups |
| [tests](tests/poc.tftest.hcl) | Offline tests with mocked providers |
| [DEPLOYMENT.md](DEPLOYMENT.md) | Prerequisites, deploy, verify, troubleshooting |

## Validate offline

No Azure credentials needed:

```sh
tofu init -backend=false
tofu fmt -check -recursive
tofu validate
tofu test
(cd listener && npm ci --omit=dev && npm test)
```

## Deploy

⚠️ Application Gateway, API Management and Relay bill by the hour, even when idle.
API Management can take 45 minutes or more to create.

You also need a public hostname with a certificate, a container registry, and a
Kubernetes cluster that runs an MCP server. Follow [DEPLOYMENT.md](DEPLOYMENT.md): the
Azure part is only one step.

`terraform` works in place of `tofu`. State is local by default and holds the
certificate's private key, the Relay keys and the API key: configure a protected
backend for anything shared, and never commit it.

## Design choices

- **Relay instead of a VPN or port forward.** The listener only makes outbound
  connections on TCP 443.
- **API Management in internal mode.** The Application Gateway is the only public entry.
- **Relay is not open to the internet.** API Management uses a private endpoint, and
  only the listener's public address is allowed in besides that.
- **Two Relay keys.** The listener's key cannot send requests, and API Management's
  cannot listen.
- **Short-lived tokens.** API Management signs a five-minute Relay token per request.
- **One DNS zone per hostname.** A zone for all of `azure-api.net` would break name
  resolution for every other API Management service used from the VNet.

## Security notes

- **The API key is what identifies you.** The firewall admits Microsoft's
  `PowerPlatformPlex` and `AzureConnectors` ranges, and those serve every Power
  Platform customer. Anyone there can reach the endpoint, so treat the key as a
  password and rotate it.
- API Management does not know which user is behind a call: every user of the agent
  has the same access. Give the MCP server a read-only Proxmox token.
- Text returned by tools reaches the agent's model. Do not expose data there that the
  agent's users must not see.

## Not covered

The MCP server itself, certificate renewal, per-user authorization, monitoring, and
Power Platform VNet integration.

## License

[MIT](LICENSE)
