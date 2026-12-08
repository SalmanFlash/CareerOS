import {request} from 'node:http';

const browserOrigin = 'http://127.0.0.1:4173';
const model = 'qwen3:1.7b';
const steps = new Map([
  ['listing', ['verify location and eligibility', 'check deadline and documents', 'plan the first application action']],
  ['notice', ['verify the original notice', 'break the requested task into a small action', 'check the result against the notice']],
  ['cv', ['select one role requirement', 'pick supporting project evidence', 'draft one truthful CV bullet']],
  ['research', ['choose a research topic', 'connect it to existing coursework', 'describe what to explore']],
  ['readme', ['choose a project', 'find one unclear setup step', 'rewrite and test the setup step']],
  ['contribution', ['review the issue and project guidelines', 'make a small change and test it locally', 'review the diff and draft supporting evidence']],
  ['profile', ['note real education, goals, and evidence', 'draft a professional headline and About section', 'verify claims before saving the draft']],
  ['post', ['choose a real project milestone', 'draft a short project update', 'check facts, credits, and privacy']],
]);

async function readJson(stream, maxBytes, destroyOnReturn = true) {
  const chunks = [];
  let size = 0;
  for await (const chunk of stream.iterator({destroyOnReturn})) {
    size += chunk.length;
    if (size > maxBytes) throw new Error('JSON body too large');
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8'));
}

function requestOllama(path, signal, body) {
  const data = body === undefined ? null : Buffer.from(JSON.stringify(body));
  const headers = data
    ? {accept: 'application/json', 'content-type': 'application/json', 'content-length': data.length}
    : {accept: 'application/json'};
  return new Promise((resolve, reject) => {
    // Use a direct one-shot connection, independent of system HTTP proxies.
    const outgoing = request({
      hostname: '127.0.0.1',
      port: 11434,
      path,
      method: data ? 'POST' : 'GET',
      headers,
      signal,
      agent: false,
    }, async response => {
      try {
        if (response.statusCode !== 200) {
          response.destroy();
          throw new Error('Ollama unavailable');
        }
        resolve(await readJson(response, 64 * 1024));
      } catch (error) {
        reject(error);
      }
    });
    outgoing.once('error', reject);
    outgoing.end(data);
  });
}

function localOnly(value) {
  return value && !Object.hasOwn(value, 'remote_model') &&
    !Object.hasOwn(value, 'remote_host');
}

function send(req, res, status, data) {
  // Unconsumed request bytes are unnecessary for an error response.
  req.resume();
  if (res.destroyed) return true;
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
  });
  res.end(JSON.stringify(data));
  return true;
}

export function createLocalCoach({enabled = false, ollama = requestOllama, timeoutMs = 24000} = {}) {
  let active = false;

  async function route(req, res, url) {
    if (url.pathname !== '/api/local-coach') return false;
    if (req.method !== 'POST' || req.headers.host !== '127.0.0.1:4173' ||
        req.headers.origin !== browserOrigin || req.headers['x-careeros-local-coach'] !== '1') {
      return send(req, res, 403, {error: 'forbidden'});
    }
    if (!enabled) return send(req, res, 503, {error: 'disabled'});
    if (url.search || req.headers['content-type'] !== 'application/json') {
      return send(req, res, 400, {error: 'invalid_input'});
    }
    if (active) return send(req, res, 429, {error: 'busy'});

    active = true;
    const controller = new AbortController();
    const {signal} = controller;
    const cancel = () => controller.abort();
    const timeout = setTimeout(cancel, timeoutMs);
    timeout.unref();
    res.once('close', cancel);
    const stopReading = () => req.destroy();
    try {
      let input;
      signal.addEventListener('abort', stopReading, {once: true});
      try {
        input = await readJson(req, 256, false);
      } catch {
        return send(req, res, 400, {error: 'invalid_input'});
      } finally {
        signal.removeEventListener('abort', stopReading);
      }

      const step = input && Object.hasOwn(input, 'step') && Number.isInteger(input.step)
        ? steps.get(input.category)?.[input.step]
        : undefined;
      if (!step || Object.keys(input).length !== 3 ||
          (input.language !== 'en' && input.language !== 'ur-Latn')) {
        return send(req, res, 400, {error: 'invalid_input'});
      }

      const status = await ollama('/api/status', signal);
      if (status?.cloud?.disabled !== true) {
        return send(req, res, 503, {error: 'unavailable'});
      }

      const list = await ollama('/api/tags', signal);
      const installed = Array.isArray(list?.models) &&
        list.models.some(entry => localOnly(entry) &&
          entry.name === model && entry.model === model && entry.details?.format === 'gguf');
      if (!installed) return send(req, res, 503, {error: 'unavailable'});

      signal.throwIfAborted();
      const language = input.language === 'en' ? 'English' : 'Roman Urdu (Latin script)';
      const result = await ollama('/api/generate', signal, {
        model,
        stream: false,
        think: false,
        keep_alive: 0,
        options: {num_ctx: 2048, num_predict: 160},
        system: 'Suggest one useful five-minute action for a student. Reply in one or two short plain-text sentences. The student reviews and acts. Do not invent facts, eligibility, deadlines, or links. Do not tell the student to submit, publish, or share private details.',
        prompt: 'Reply in ' + language + '. The current task is to ' + step + '.',
      });
      const suggestion = typeof result?.response === 'string' ? result.response.trim() : '';
      if (!localOnly(result) || result.model !== model || result.done !== true ||
          !suggestion || suggestion.length > 1200) {
        return send(req, res, 503, {error: 'unavailable'});
      }
      return send(req, res, 200, {suggestion});
    } catch {
      return send(req, res, 503, {error: 'unavailable'});
    } finally {
      clearTimeout(timeout);
      res.removeListener('close', cancel);
      active = false;
    }
  }

  return {route};
}
