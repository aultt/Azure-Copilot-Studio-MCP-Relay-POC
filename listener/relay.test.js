// Runs the real hyco-https library against a small stand-in for Azure Relay.
const assert = require('node:assert');
const http = require('node:http');
const test = require('node:test');
const WebSocket = require('ws');
const { health, start } = require('./listener');

function status(url) {
  let code;
  health({ url }, { writeHead: (s) => (code = s), end() {} });
  return code;
}

async function until(condition) {
  for (let i = 0; i < 100; i++) {
    if (condition()) return;
    await new Promise((resolve) => setTimeout(resolve, 50));
  }
  assert.fail('timed out');
}

test('answers requests and recovers from a dropped connection', async (t) => {
  const target = http.createServer((req, res) => res.end(`target saw ${req.url}`));
  await new Promise((resolve) => target.listen(0, '127.0.0.1', resolve));

  const sockets = [];
  const messages = [];
  const relay = new WebSocket.Server({ port: 0, host: '127.0.0.1' });
  relay.on('connection', (socket) => {
    sockets.push(socket);
    socket.on('message', (data) => messages.push(data.toString()));
  });
  await new Promise((resolve) => relay.on('listening', resolve));

  const stop = start(`http://127.0.0.1:${target.address().port}`, 'mcp', {
    uri: `ws://127.0.0.1:${relay.address().port}/$hc/mcp?sb-hc-action=listen`,
    keyName: 'listener',
    key: 'example',
  });
  t.after(() => {
    stop();
    relay.close();
    target.close();
  });

  await until(() => status('/healthz') === 200);
  sockets[0].send(
    JSON.stringify({
      request: { id: 'one', method: 'GET', requestTarget: '/mcp/mcp', requestHeaders: {}, body: false },
    })
  );
  await until(() => messages.some((m) => m.includes('target saw /mcp')));
  assert.equal(JSON.parse(messages[0]).response.requestId, 'one');
  assert.equal(Number(JSON.parse(messages[0]).response.statusCode), 200);

  sockets[0].terminate();
  await until(() => sockets.length === 2);
  await until(() => status('/healthz') === 200);
});
