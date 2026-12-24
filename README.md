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

## How it works, and where it stops

1. Copilot Studio posts to a public hostname with an API key. The web application firewall
   inspects the request.
2. API Management checks the key, applies the rate limit, removes the key, and signs a
   five-minute token for Azure Relay.
3. Relay passes the request down the connection your listener already opened.
4. The listener forwards it to the MCP server inside the cluster.

| Do not assume | Because |
|---------------|---------|
| No inbound port means no inbound access | Anyone with the API key and an allowed source address can run the MCP server's tools |
| The allowed sources are your tenant | They are Microsoft service ranges shared by every Power Platform customer |
| Traffic is encrypted end to end | Each hop has its own TLS connection, so the Application Gateway, API Management and Relay all see the content. The last hop, listener to MCP server, is plain HTTP inside the cluster |
| A ready listener means the tools work | Its health check covers the connection to Relay, not the MCP server |

## What has been tested

| Check | Result |
|-------|--------|
| Firewall, internal API Management, Relay token and private endpoint | Ran live in a home lab, April to August 2026 |
| Earlier version of the listener in front of an MCP server | Ran live, same period |
| Complete call from Copilot Studio | No saved result |
| Listener allowed by public address | Offline only. The lab's connected through a VPN |
| Current listener | Tested with the real Relay library against a local stand-in |
| This combined stack | Offline validation and mocked tests only |

Details: [what has been tested](DEPLOYMENT.md#what-has-been-tested).

## Before you start

- Azure: `Contributor` on the subscription.
- A DNS name you control, with a publicly trusted certificate as a PFX file.
- A Kubernetes cluster with outbound TCP 443, a container registry it can pull from, and
  the public address its traffic leaves from.
- An MCP server in that cluster that speaks streamable HTTP.
- Copilot Studio: permission to add tools, and a data policy that allows custom connectors.

Full list: [prerequisites](DEPLOYMENT.md#prerequisites).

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

## Lessons learned

The ones most likely to cost you time. More symptoms and causes are in
[DEPLOYMENT.md](DEPLOYMENT.md#troubleshooting).

- **Copilot Studio also connects from `AzureConnectors`**, in more than one region. Allowing
  only `PowerPlatformPlex` makes it time out while your own `curl` works.
- **A tool call has 60 seconds.** Relay and the Application Gateway both stop waiting then.
- **The firewall can mistake tool arguments for an attack.** Use `Detection` mode to find the
  rule, then add an exclusion.
- **Relay's library does not report a lost connection.** The listener watches the socket
  itself, and Kubernetes restarts it after five minutes without one.

## Not covered

The MCP server itself, certificate renewal, per-user authorization, monitoring, and
Power Platform VNet integration.

## License

[MIT](LICENSE)
