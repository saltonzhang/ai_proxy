#!/usr/bin/env node
/**
 * Local proxy for Codex: converts OpenAI Responses API ↔ Zhipu Chat Completions.
 * Replaces CC Switch's proxy on port 8317.
 */
const http = require('http');
const https = require('https');

const PORT = 8317;
const UPSTREAM_HOST = 'open.bigmodel.cn';
const UPSTREAM_BASE = '/api/coding/paas/v4';

// ── Helpers ──────────────────────────────────────────────────────────────────

function collectBody(req) {
  return new Promise((resolve) => {
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => resolve(body));
  });
}

function upstreamRequest(path, method, headers, body) {
  return new Promise((resolve, reject) => {
    const opts = {
      hostname: UPSTREAM_HOST,
      port: 443,
      path: UPSTREAM_BASE + path,
      method,
      headers: { ...headers, host: UPSTREAM_HOST },
    };
    const r = https.request(opts, resolve);
    r.on('error', reject);
    r.write(body);
    r.end();
  });
}

function upstreamStream(path, method, headers, body, onData, onEnd, onError) {
  const opts = {
    hostname: UPSTREAM_HOST,
    port: 443,
    path: UPSTREAM_BASE + path,
    method,
    headers: { ...headers, host: UPSTREAM_HOST },
  };
  const r = https.request(opts, (upRes) => {
    upRes.setEncoding('utf8');
    let buf = '';
    upRes.on('data', (chunk) => {
      buf += chunk;
      const lines = buf.split('\n');
      buf = lines.pop();
      for (const line of lines) onData(line);
    });
    upRes.on('end', () => {
      if (buf) onData(buf);
      onEnd();
    });
  });
  r.on('error', onError);
  r.write(body);
  r.end();
}

// ── Request conversion: Responses API → Chat Completions ────────────────────

function convertRequest(responsesReq) {
  const messages = [];

  // System instructions
  if (responsesReq.instructions) {
    messages.push({ role: 'system', content: responsesReq.instructions });
  }

  // Input: string or array
  const input = responsesReq.input;
  if (typeof input === 'string') {
    messages.push({ role: 'user', content: input });
  } else if (Array.isArray(input)) {
    for (const item of input) {
      if (item.type === 'message') {
        let content = item.content;
        if (Array.isArray(content)) {
          content = content
            .map((c) => {
              if (c.type === 'input_text' || c.type === 'output_text' || c.type === 'text') return c.text;
              return '';
            })
            .join('');
        }
        messages.push({ role: item.role || 'user', content });
      } else if (item.type === 'function_call') {
        messages.push({
          role: 'assistant',
          tool_calls: [{ id: item.call_id, type: 'function', function: { name: item.name, arguments: item.arguments } }],
        });
      } else if (item.type === 'function_call_output') {
        messages.push({ role: 'tool', tool_call_id: item.call_id, content: item.output });
      }
    }
  }

  const chatReq = {
    model: responsesReq.model,
    messages,
    stream: responsesReq.stream || false,
  };

  if (responsesReq.max_output_tokens) chatReq.max_tokens = responsesReq.max_output_tokens;
  if (responsesReq.temperature !== undefined) chatReq.temperature = responsesReq.temperature;
  if (responsesReq.top_p !== undefined) chatReq.top_p = responsesReq.top_p;

  // Tools
  if (Array.isArray(responsesReq.tools)) {
    chatReq.tools = responsesReq.tools
      .filter((t) => t.type === 'function')
      .map((t) => ({
        type: 'function',
        function: {
          name: t.name,
          description: t.description || '',
          parameters: t.parameters || { type: 'object', properties: {} },
        },
      }));
  }

  // Tool choice
  if (responsesReq.tool_choice) {
    if (typeof responsesReq.tool_choice === 'string') {
      chatReq.tool_choice = responsesReq.tool_choice;
    } else if (responsesReq.tool_choice?.name) {
      chatReq.tool_choice = { type: 'function', function: { name: responsesReq.tool_choice.name } };
    }
  }

  // Reasoning effort
  if (responsesReq.reasoning?.effort) {
    chatReq.thinking = { type: 'enabled' };
  }

  return chatReq;
}

// ── Response conversion: Chat Completions → Responses API ───────────────────

function convertResponse(chatResp) {
  const choice = chatResp.choices?.[0] || {};
  const msg = choice.message || {};
  const output = [];

  if (msg.content) {
    output.push({
      type: 'message',
      role: 'assistant',
      content: [{ type: 'output_text', text: msg.content }],
    });
  }

  if (msg.tool_calls) {
    for (const tc of msg.tool_calls) {
      output.push({
        type: 'function_call',
        name: tc.function?.name || tc.name,
        arguments: tc.function?.arguments || tc.arguments || '{}',
        call_id: tc.id || `call_${Date.now()}`,
      });
    }
  }

  return {
    id: `resp_${chatResp.id || Date.now()}`,
    object: 'response',
    created_at: chatResp.created || Math.floor(Date.now() / 1000),
    model: chatResp.model,
    status: 'completed',
    output,
    usage: {
      input_tokens: chatResp.usage?.prompt_tokens || 0,
      output_tokens: chatResp.usage?.completion_tokens || 0,
      total_tokens: chatResp.usage?.total_tokens || 0,
    },
  };
}

// ── Streaming conversion ────────────────────────────────────────────────────

function handleStream(upHeaders, req, res, responsesReq, chatReq) {
  // Start SSE response
  res.writeHead(200, {
    'Content-Type': 'text/event-stream',
    'Cache-Control': 'no-cache',
    Connection: 'keep-alive',
  });

  const model = responsesReq.model;
  const respId = `resp_${Date.now()}`;

  // Emit initial events
  function sse(obj) {
    res.write(`data: ${JSON.stringify(obj)}\n\n`);
  }

  sse({ type: 'response.created', response: { id: respId, object: 'response', status: 'in_progress', model, output: [] } });

  let outputStarted = false;
  let toolCallBuffers = {}; // index -> {id, name, args}
  let buf = '';

  const authHeader = req.headers['authorization'] || '';

  const opts = {
    hostname: UPSTREAM_HOST,
    port: 443,
    path: UPSTREAM_BASE + '/chat/completions',
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: authHeader,
      Accept: 'text/event-stream',
    },
  };

  const upstream = https.request(opts, (upRes) => {
    if (upRes.statusCode !== 200) {
      res.write(`data: ${JSON.stringify({ type: 'error', message: `Upstream ${upRes.statusCode}` })}\n\n`);
      res.end();
      return;
    }
    upRes.setEncoding('utf8');
    upRes.on('data', (chunk) => {
      buf += chunk;
      const lines = buf.split('\n');
      buf = lines.pop();

      for (const line of lines) {
        const trimmed = line.trim();
        if (!trimmed || !trimmed.startsWith('data:')) continue;
        const payload = trimmed.slice(5).trim();
        if (payload === '[DONE]') {
          finalizeStream();
          res.end();
          return;
        }
        let data;
        try { data = JSON.parse(payload); } catch { continue; }

        const delta = data.choices?.[0]?.delta;
        const finishReason = data.choices?.[0]?.finish_reason;

        if (!delta) continue;

        // Text content
        if (delta.content) {
          if (!outputStarted) {
            outputStarted = true;
            sse({ type: 'response.output_item.added', output_index: 0, item: { type: 'message', role: 'assistant', content: [] } });
            sse({ type: 'response.content_part.added', output_index: 0, content_index: 0, part: { type: 'output_text', text: '' } });
          }
          sse({ type: 'response.output_text.delta', output_index: 0, content_index: 0, delta: delta.content });
        }

        // Tool calls
        if (delta.tool_calls) {
          for (const tc of delta.tool_calls) {
            const idx = tc.index ?? 0;
            if (!toolCallBuffers[idx]) {
              const itemIndex = outputStarted ? 1 : 0;
              const offset = Object.keys(toolCallBuffers).length + (outputStarted ? 1 : 0);
              toolCallBuffers[idx] = { id: tc.id || `call_${Date.now()}_${idx}`, name: tc.function?.name || '', args: '', outputIndex: offset };
              sse({
                type: 'response.output_item.added',
                output_index: offset,
                item: { type: 'function_call', name: tc.function?.name || '', call_id: toolCallBuffers[idx].id },
              });
            }
            if (tc.function?.name) toolCallBuffers[idx].name = tc.function.name;
            if (tc.function?.arguments) {
              toolCallBuffers[idx].args += tc.function.arguments;
              sse({ type: 'response.function_call_arguments.delta', output_index: toolCallBuffers[idx].outputIndex, delta: tc.function.arguments });
            }
          }
        }

        if (finishReason && finishReason !== 'stop') {
          // Will be finalized on [DONE]
        }
      }
    });
    upRes.on('end', () => {
      // Process remaining buffer
      if (buf.trim()) {
        const payload = buf.trim();
        if (payload.startsWith('data:')) {
          const data = payload.slice(5).trim();
          if (data === '[DONE]') {
            finalizeStream();
            res.end();
            return;
          }
        }
      }
      // Always finalize when upstream closes (even without [DONE])
      finalizeStream();
      if (!res.writableEnded) res.end();
    });

    function finalizeStream() {
      // Finalize tool calls
      for (const idx of Object.keys(toolCallBuffers)) {
        const tc = toolCallBuffers[idx];
        sse({ type: 'response.function_call_arguments.done', output_index: parseInt(idx), call_id: tc.id, arguments: tc.args });
        sse({ type: 'response.output_item.done', output_index: parseInt(idx) });
      }
      // Finalize text output
      if (outputStarted) {
        sse({ type: 'response.output_text.done', output_index: 0, content_index: 0, text: '' });
        sse({ type: 'response.content_part.done', output_index: 0, content_index: 0 });
        sse({ type: 'response.output_item.done', output_index: 0 });
      }
      // Always send response.completed
      sse({ type: 'response.completed', response: { id: respId, object: 'response', status: 'completed', model, output: [] } });
    }
  });

  upstream.on('error', (err) => {
    if (!res.writableEnded) {
      sse({ type: 'error', message: err.message });
      finalizeStream();
      res.end();
    }
  });

  upstream.write(JSON.stringify(chatReq));
  upstream.end();
}

// ── Server ───────────────────────────────────────────────────────────────────

const server = http.createServer(async (req, res) => {
  // CORS
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Headers', '*');
  res.setHeader('Access-Control-Allow-Methods', '*');
  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }

  // GET /v1/models
  if (req.method === 'GET' && req.url.startsWith('/v1/models')) {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      object: 'list',
      data: [
        { id: 'glm-5.1', object: 'model', created: Date.now(), owned_by: 'zhipu' },
        { id: 'glm-5', object: 'model', created: Date.now(), owned_by: 'zhipu' },
        { id: 'glm-4.7', object: 'model', created: Date.now(), owned_by: 'zhipu' },
      ],
    }));
    return;
  }

  // POST /v1/responses
  if (req.method === 'POST' && req.url === '/v1/responses') {
    const raw = await collectBody(req);
    let responsesReq;
    try {
      responsesReq = JSON.parse(raw);
    } catch {
      res.writeHead(400);
      res.end('Invalid JSON');
      return;
    }

    const chatReq = convertRequest(responsesReq);
    const authHeader = req.headers['authorization'] || '';
    const chatBody = JSON.stringify(chatReq);

    if (responsesReq.stream) {
      handleStream(null, req, res, responsesReq, chatReq);
      return;
    }

    // Non-streaming
    try {
      const upRes = await upstreamRequest('/chat/completions', 'POST', {
        'Content-Type': 'application/json',
        Authorization: authHeader,
      }, chatBody);

      let upBody = '';
      upRes.setEncoding('utf8');
      for await (const chunk of upRes) upBody += chunk;

      if (upRes.statusCode !== 200) {
        res.writeHead(upRes.statusCode, { 'Content-Type': 'application/json' });
        res.end(upBody);
        return;
      }

      const chatResp = JSON.parse(upBody);
      const responsesResp = convertResponse(chatResp);
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(responsesResp));
    } catch (err) {
      res.writeHead(502, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: { message: err.message } }));
    }
    return;
  }

  // POST /v1/chat/completions (passthrough)
  if (req.method === 'POST' && req.url === '/v1/chat/completions') {
    const body = await collectBody(req);
    try {
      const upRes = await upstreamRequest('/chat/completions', 'POST', {
        'Content-Type': 'application/json',
        Authorization: req.headers['authorization'] || '',
      }, body);
      res.writeHead(upRes.statusCode, Object.fromEntries(
        Object.entries(upRes.headers).filter(([k]) => !['transfer-encoding', 'content-encoding'].includes(k))
      ));
      upRes.pipe(res);
    } catch (err) {
      res.writeHead(502);
      res.end(err.message);
    }
    return;
  }

  res.writeHead(404);
  res.end('Not found');
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`[zhipu-proxy] Listening on http://127.0.0.1:${PORT}`);
  console.log(`[zhipu-proxy] Upstream: https://${UPSTREAM_HOST}${UPSTREAM_BASE}`);
});
