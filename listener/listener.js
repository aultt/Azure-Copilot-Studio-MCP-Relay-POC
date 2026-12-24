// Azure Relay hybrid connection listener. It opens an outbound WebSocket to
// Azure Relay and forwards the HTTP requests that arrive on it to one target.

const http = require('http');

const DISCONNECTED_LIMIT_MS = 5 * 60 * 1000;
// Azure Relay gives up on a request after 60 seconds.
const TARGET_TIMEOUT_MS = 55 * 1000;

const state = { connected: false, since: Date.now() };

function setConnected(connected) {
  if (state.connected !== connected) {
    state.connected = connected;
    state.since = Date.now();
    console.log(connected ? 'Connected to Azure Relay' : 'Disconnected from Azure Relay');
  }
}

// /healthz: connected now. /livez: not disconnected for too long.
function health(req, res, now = Date.now()) {
  const alive = state.connected || now - state.since < DISCONNECTED_LIMIT_MS;
  const checks = { '/healthz': state.connected, '/livez': alive };
  if (!(req.url in checks)) {
    res.writeHead(404);
    res.end();
    return;
  }
  res.writeHead(checks[req.url] ? 200 : 503);
  res.end(checks[req.url] ? 'ok' : 'not connected');
}

// Azure Relay puts the hybrid connection's name in front of the path.
function targetFor(targetUrl, hcName, url) {
  const prefix = `/${hcName}`;
  const hasPrefix = url === prefix || url.startsWith(`${prefix}/`) || url.startsWith(`${prefix}?`);
  const path = hasPrefix ? url.slice(prefix.length) : url;
  return new URL(targetUrl + (path.startsWith('/') ? path : `/${path}`));
}

function createForwarder(targetUrl, hcName) {
  return (relayReq, relayRes) => {
    const target = targetFor(targetUrl, hcName, relayReq.url);
    console.log(`${relayReq.method} ${target.pathname}`);

    const headers = { ...relayReq.headers };
    delete headers.host;
    delete headers.servicebusauthorization;

    const proxyReq = http.request(
      target,
      { method: relayReq.method, headers, timeout: TARGET_TIMEOUT_MS },
      (proxyRes) => {
        relayRes.writeHead(proxyRes.statusCode, proxyRes.headers);
        proxyRes.pipe(relayRes);
      }
    );
    proxyReq.on('timeout', () => proxyReq.destroy(new Error('target timed out')));
    proxyReq.on('error', (err) => {
      console.error(`Forwarding failed: ${err.message}`);
      if (!relayRes.headersSent) relayRes.writeHead(502);
      relayRes.end();
    });
    relayReq.pipe(proxyReq);
  };
}

function main() {
  const { RELAY_NAMESPACE, RELAY_HC_NAME, RELAY_KEY_NAME, RELAY_KEY, TARGET_URL } = process.env;
  if (!RELAY_NAMESPACE || !RELAY_HC_NAME || !RELAY_KEY_NAME || !RELAY_KEY || !TARGET_URL) {
    console.error('Set RELAY_NAMESPACE, RELAY_HC_NAME, RELAY_KEY_NAME, RELAY_KEY and TARGET_URL');
    process.exit(1);
  }

  // One bad request or a dropped socket must not stop the listener. If the
  // connection stays down, /livez fails and Kubernetes restarts the pod.
  process.on('uncaughtException', (err) => console.error(`Uncaught exception: ${err.stack}`));
  process.on('unhandledRejection', (err) => console.error(`Unhandled rejection: ${err}`));

  http.createServer((req, res) => health(req, res)).listen(process.env.HEALTH_PORT || 3000);

  start(TARGET_URL, RELAY_HC_NAME, {
    uri: require('hyco-https').createRelayListenUri(RELAY_NAMESPACE, RELAY_HC_NAME),
    keyName: RELAY_KEY_NAME,
    key: RELAY_KEY,
  });
}

function start(targetUrl, hcName, { uri, keyName, key }) {
  const relay = require('hyco-https');
  const server = relay.createRelayedServer(
    {
      server: uri,
      token: () => relay.createRelayToken(uri, keyName, key),
      // Notices connections that a firewall or NAT dropped silently.
      keepAliveTimeout: { asMilliseconds: () => 30 * 1000 },
    },
    createForwarder(targetUrl, hcName)
  );
  server.on('error', (err) => console.error(`Azure Relay error: ${err.message}`));
  server.listen();

  // hyco-https reconnects on its own and has no event for a lost connection,
  // so look at the socket.
  const OPEN = 1;
  const timer = setInterval(() => setConnected(server.controlChannel?.readyState === OPEN), 1000);
  return () => {
    clearInterval(timer);
    server.close();
  };
}

if (require.main === module) main();

module.exports = { createForwarder, health, setConnected, start, targetFor, DISCONNECTED_LIMIT_MS };
