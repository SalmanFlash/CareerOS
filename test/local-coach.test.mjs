import test from 'node:test';
import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createServer,request} from 'node:http';
import {setTimeout as wait} from 'node:timers/promises';
import {createLocalCoach} from '../tool/local-coach.mjs';

const base = 'http://127.0.0.1:4173';
const path = '/api/local-coach';
const input = {category: 'notice', step: 1, language: 'ur-Latn'};
const model = 'qwen3:1.7b';
const localModel = {name: model, model, details: {format: 'gguf'}};
const answer = {model, done: true, response: 'Write down a short first action.'};
const expectedPaths = ['/api/status', '/api/tags', '/api/generate'];

async function fixture(t, options = {}) {
  const calls = [];
  const coach = createLocalCoach({
    ...options,
    ollama: async (endpoint, signal, body) => {
      calls.push({endpoint, signal, body});
      if (options.handle) return options.handle(endpoint, signal, body);
      if (endpoint === '/api/status') return {cloud: {disabled: true}};
      if (endpoint === '/api/tags') return {models: [localModel]};
      return answer;
    },
  });
  const server = createServer(async (req, res) => {
    if (!await coach.route(req, res, new URL(req.url, base))) {
      res.writeHead(404);
      res.end();
    }
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise(resolve => server.close(resolve)));
  const port = server.address().port;
  const send = ({route = path, method = 'POST', body = JSON.stringify(input), headers = {}} = {}) =>
    new Promise((resolve, reject) => {
      const ordinary = {
        host: '127.0.0.1:4173',
        origin: base,
        'content-type': 'application/json',
        'content-length': Buffer.byteLength(body),
        'x-careeros-local-coach': '1',
      };
      const outgoing = request({
        hostname: '127.0.0.1', port, path: route, method, agent: false,
        headers: {...ordinary, ...headers},
      }, res => {
        let text = '';
        res.setEncoding('utf8');
        res.on('data', chunk => text += chunk);
        res.on('end', () => resolve({
          status: res.statusCode, headers: res.headers, json: text ? JSON.parse(text) : null,
        }));
      });
      outgoing.once('error', reject);
      outgoing.end(body);
    });
  return {calls, send};
}

test('local coach is disabled by default and never contacts Ollama', async t => {
  const {calls, send} = await fixture(t);
  const result = await send();
  assert.equal(result.status, 503);
  assert.deepEqual(result.json, {error: 'disabled'});
  assert.deepEqual(calls, []);
});

test('local coach rejects other origins, wrong headers, and unbounded inputs', async t => {
  const {calls, send} = await fixture(t, {enabled: true});
  assert.equal((await send({route: '/api/local-coach/other'})).status, 404);
  for (const invalid of [
    {method: 'GET'},
    {headers: {host: 'localhost:4173'}},
    {headers: {origin: 'https://example.test'}},
    {headers: {origin: ''}},
    {headers: {'x-careeros-local-coach': '0'}},
  ]) {
    const result = await send(invalid);
    assert.equal(result.status, 403);
    assert.equal(result.headers['access-control-allow-origin'], undefined);
  }
  for (const invalid of [
    {route: path + '?next=example.test'},
    {headers: {'content-type': 'text/plain'}},
    {body: 'not json'},
    {body: JSON.stringify({...input, notes: 'unused extra field'})},
    {body: JSON.stringify({...input, category: '__proto__'})},
    {body: JSON.stringify({...input, step: 3})},
    {body: JSON.stringify({...input, step: '1'})},
    {body: JSON.stringify({...input, language: 'unapproved'})},
    {body: ' '.repeat(257)},
  ]) {
    const result = await send(invalid);
    assert.equal(result.status, 400);
    assert.deepEqual(result.json, {error: 'invalid_input'});
  }
  assert.deepEqual(calls, []);
});

test('local coach sends bundled step text only after local Ollama checks', async t => {
  const {calls, send} = await fixture(t, {enabled: true});
  const result = await send();
  assert.equal(result.status, 200);
  assert.equal(result.headers['cache-control'], 'no-store');
  assert.equal(result.headers['x-frame-options'], 'DENY');
  assert.deepEqual(result.json, {suggestion: answer.response});
  assert.deepEqual(calls.map(call => call.endpoint), expectedPaths);
  assert.equal(calls[0].body, undefined);
  assert.equal(calls[1].body, undefined);
  const body = calls[2].body;
  assert.equal(body.model, model);
  assert.equal(body.prompt, 'Reply in Roman Urdu (Latin script). The current task is to break the requested task into a small action.');
  assert.deepEqual(body.options, {num_ctx: 2048, num_predict: 160});
  assert.equal(body.stream, false);
  assert.equal(body.keep_alive, 0);
  assert.equal(body.think, false);
  assert.equal(body.tools, undefined);
  assert.equal(calls[0].signal, calls[2].signal);
});

test('local coach fails closed on cloud, missing, and invalid model responses', async t => {
  for (const scenario of [
    {cloud: {disabled: false}, paths: ['/api/status']},
    {cloud: undefined, paths: ['/api/status']},
    {models: [], paths: expectedPaths.slice(0, 2)},
    {models: [{...localModel, remote_model: 'cloud model'}], paths: expectedPaths.slice(0, 2)},
    {models: [{...localModel, details: {format: ''}}], paths: expectedPaths.slice(0, 2)},
    {generation: {...answer, remote_host: 'https://example.test'}, paths: expectedPaths},
    {generation: {...answer, response: 'x'.repeat(1201)}, paths: expectedPaths},
    {generation: {...answer, done: false}, paths: expectedPaths},
  ]) {
    const {calls, send} = await fixture(t, {
      enabled: true,
      handle: async endpoint => {
        if (endpoint === '/api/status') {
          return {cloud: Object.hasOwn(scenario, 'cloud') ? scenario.cloud : {disabled: true}};
        }
        if (endpoint === '/api/tags') return {models: scenario.models ?? [localModel]};
        return scenario.generation ?? answer;
      },
    });
    const result = await send();
    assert.equal(result.status, 503);
    assert.deepEqual(result.json, {error: 'unavailable'});
    assert.deepEqual(calls.map(call => call.endpoint), scenario.paths);
  }
});

test('local coach allows one generation at a time and times out without retry', async t => {
  let ready;
  const started = new Promise(resolve => { ready = resolve; });
  const {calls, send} = await fixture(t, {
    enabled: true,
    timeoutMs: 600,
    handle: async (endpoint, signal) => {
      if (endpoint === '/api/status') return {cloud: {disabled: true}};
      if (endpoint === '/api/tags') return {models: [localModel]};
      ready();
      await wait(5000, undefined, {signal});
      return answer;
    },
  });
  const first = send();
  await started;
  const second = await send();
  assert.equal(second.status, 429);
  assert.deepEqual(second.json, {error: 'busy'});
  const timedOut = await first;
  assert.equal(timedOut.status, 503);
  assert.deepEqual(timedOut.json, {error: 'unavailable'});
  assert.deepEqual(calls.map(call => call.endpoint), expectedPaths);
});
