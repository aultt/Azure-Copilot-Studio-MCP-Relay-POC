# Connect Copilot Studio

The steps below follow Microsoft's documentation and have not been re-run with this
stack. Menu names may differ.

**With the MCP wizard**

1. Open your agent, then **Tools** > **Add a tool** > **New tool** > **Model Context Protocol**.
2. Server URL: `tofu output -raw mcp_url`.
3. Authentication: **API key**, in a **header** named `X-API-Key`.
4. Create the connection with the key from `tofu output -raw copilot_studio_api_key`,
   and add the tool to the agent.

**With a custom connector**

1. Run `tofu output -raw copilot_studio_connector > connector.generated.yaml`.
2. In Power Apps, create a custom connector by importing that file as an OpenAPI
   definition.
3. In Copilot Studio, add the connector's MCP server as a tool and create the
   connection with the same key.

`x-ms-agentic-protocol: mcp-streamable-1.0` in the definition is what marks the
connector as an MCP server.

Then ask the agent something that needs a tool. If it fails, see
[Troubleshooting](../DEPLOYMENT.md#troubleshooting).
