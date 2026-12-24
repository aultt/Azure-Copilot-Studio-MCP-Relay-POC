# Relay listener

A small Node.js program that connects to an Azure Relay hybrid connection and
forwards the requests it receives to one HTTP server.

| File | Purpose |
|------|---------|
| `listener.js` | The listener |
| `listener.test.js`, `relay.test.js` | Tests. The second runs the real Relay library against a local stand-in |
| `Dockerfile` | Image that runs as a non-root user |
| `kubernetes.yaml.tftpl` | Manifest, filled in by the `listener_manifest` output |

## Settings

| Variable | Meaning |
|----------|---------|
| `RELAY_NAMESPACE` | `<name>.servicebus.windows.net` |
| `RELAY_HC_NAME` | Hybrid connection name |
| `RELAY_KEY_NAME`, `RELAY_KEY` | Authorization rule with only the Listen right |
| `TARGET_URL` | Server to forward to, `http://` only |
| `HEALTH_PORT` | Default 3000 |

## Health

`/healthz` answers 200 only while connected. `/livez` fails after five minutes
without a connection, so Kubernetes restarts the pod.

The Relay library reconnects by itself, but it has no event for a lost connection.
The listener therefore checks the socket's state every second.

## Dependencies

[hyco-https](https://www.npmjs.com/package/hyco-https) is Microsoft's Relay library
for Node.js. It brings in old packages, and `npm` warns about one of them. Scan the
image before you rely on it.
