const assert = require('node:assert');
const http = require('node:http');
const test = require('node:test');
const { createForwarder, health, setConnected, targetFor, DISCONNECTED_LIMIT_MS } = require('./listener');

const listen = (server) =>
  new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(`http://127.0.0.1:${server.address().port}`)));

function check(url, now) {
  let status;
  health({ url }, { writeHead: (s) => (status = s), end() {} }, now);
  return status;
}

test('removes only the hybrid connection prefix', () => {
  const path = (url) => targetFor('http://mcp:8080', 'mcp', url).href;
  assert.equal(path('/mcp/mcp'), 'http://mcp:8080/mcp');
  assert.equal(path('/mcp/mcp?a=1'), 'http://mcp:8080/mcp?a=1');
  assert.equal(path('/mcp'), 'http://mcp:8080/');
  assert.equal(path('/mcp-other'), 'http://mcp:8080/mcp-other');
});

test('forwards the body and hides the Relay token', async (t) => {
  let seen;
  const target = http.createServer((req, res) => {
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      seen = { method: req.method, url: req.url, headers: req.headers, body };
      res.writeHead(201, { 'x-from': 'target' });
      res.end('done');
    });
  });
  const front = http.createServer(createForwarder(await listen(target), 'mcp'));
  const url = await listen(front);
  t.after(() => [target, front].forEach((s) => s.close()));

  const res = await fetch(`${url}/mcp/mcp`, {
    method: 'POST',
    body: '{"id":1}',
    headers: { ServiceBusAuthorization: 'token', 'Mcp-Session-Id': 'abc' },
  });
  assert.equal(res.status, 201);
  assert.equal(res.headers.get('x-from'), 'target');
  assert.equal(await res.text(), 'done');
  assert.equal(seen.method, 'POST');
  assert.equal(seen.url, '/mcp');
  assert.equal(seen.body, '{"id":1}');
  assert.equal(seen.headers['mcp-session-id'], 'abc');
  assert.equal(seen.headers.servicebusauthorization, undefined);
});

test('answers 502 without details when the target is down', async (t) => {
  const closed = http.createServer();
  const deadUrl = await listen(closed);
  await new Promise((resolve) => closed.close(resolve));
  const front = http.createServer(createForwarder(deadUrl, 'mcp'));
  const url = await listen(front);
  t.after(() => front.close());

  const res = await fetch(`${url}/mcp/mcp`, { method: 'POST', body: '{}' });
  assert.equal(res.status, 502);
  assert.equal(await res.text(), '');
});

test('health follows the connection', () => {
  setConnected(true);
  assert.equal(check('/healthz'), 200);
  setConnected(false);
  assert.equal(check('/healthz'), 503);
  assert.equal(check('/livez'), 200);
  assert.equal(check('/livez', Date.now() + DISCONNECTED_LIMIT_MS + 1000), 503);
  assert.equal(check('/other'), 404);
});
