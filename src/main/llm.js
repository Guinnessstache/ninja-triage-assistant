/**
 * Local LLM client with streaming support.
 *
 * Two provider styles are supported:
 *  - 'ollama' : native Ollama HTTP API
 *                 models list: GET {base}/api/tags
 *                 chat:        POST {base}/api/chat  {model, messages, stream:true}  (NDJSON)
 *  - 'openai' : any OpenAI-compatible server (LM Studio, llama.cpp server, vLLM,
 *               LocalAI, Ollama's /v1 shim, text-generation-webui, ...)
 *                 models list: GET {base}/v1/models
 *                 chat:        POST {base}/v1/chat/completions (SSE streaming)
 *
 * Streamed deltas are pushed to the renderer through the callback and keyed by
 * requestId so several conversations could coexist; stop(requestId) aborts.
 */

class LLMClient {
  constructor() {
    /** @type {Map<string, AbortController>} */
    this.active = new Map();
  }

  static normalizeOllamaBase(baseUrl) {
    let base = (baseUrl || '').trim().replace(/\/+$/, '');
    // Tolerate someone pasting an OpenAI-style URL into the Ollama field.
    base = base.replace(/\/v1$/, '');
    return base;
  }

  static normalizeOpenAIBase(baseUrl) {
    let base = (baseUrl || '').trim().replace(/\/+$/, '');
    if (!/\/v\d+(\/v\d+)?$/.test(base) && !base.endsWith('/v1')) {
      base = `${base}/v1`;
    }
    return base;
  }

  /** Fetch the list of models available on the local server. */
  async listModels(llmSettings) {
    const provider = llmSettings.provider || 'ollama';
    try {
      if (provider === 'ollama') {
        const base = LLMClient.normalizeOllamaBase(llmSettings.baseUrl);
        const res = await fetch(`${base}/api/tags`, { headers: { Accept: 'application/json' } });
        if (!res.ok) throw new Error(`HTTP ${res.status} from ${base}/api/tags`);
        const data = await res.json();
        return (data.models || []).map((m) => ({
          id: m.name,
          size: m.size,
          details: m.details ? `${m.details.family || ''} ${m.details.parameter_size || ''}`.trim() : ''
        }));
      }
      const base = LLMClient.normalizeOpenAIBase(llmSettings.baseUrl);
      const res = await fetch(`${base}/models`, { headers: { Accept: 'application/json' } });
      if (!res.ok) throw new Error(`HTTP ${res.status} from ${base}/models`);
      const data = await res.json();
      return (data.data || []).map((m) => ({ id: m.id, size: null, details: m.owned_by || '' }));
    } catch (err) {
      if (err.name === 'TypeError' || /fetch failed|ECONNREFUSED|network/i.test(err.message)) {
        throw new Error(`Cannot reach the LLM server at ${llmSettings.baseUrl}. Is it running and reachable from this machine? (${err.message})`);
      }
      throw err;
    }
  }

  /** Quick health check: can we reach the server and does it list models? */
  async test(llmSettings) {
    const models = await this.listModels(llmSettings);
    return { ok: true, count: models.length, models: models.slice(0, 10).map((m) => m.id) };
  }

  /**
   * Stream a chat completion.
   * @param {object} llmSettings  {provider, baseUrl, model, temperature}
   * @param {Array<{role:string, content:string}>} messages
   * @param {object} handlers     {requestId, onDelta(text), onDone(fullText), onError(err), onStatus?}
   */
  async chatStream(llmSettings, messages, handlers) {
    const { requestId, onDelta, onDone, onError } = handlers;
    const controller = new AbortController();
    this.active.set(requestId, controller);

    const provider = llmSettings.provider || 'ollama';
    const model = (llmSettings.model || '').trim();
    const temperature = Number.isFinite(Number(llmSettings.temperature)) ? Number(llmSettings.temperature) : 0.4;

    let url;
    let body;
    let parseChunk;

    if (provider === 'ollama') {
      const base = LLMClient.normalizeOllamaBase(llmSettings.baseUrl);
      url = `${base}/api/chat`;
      body = { model, messages, stream: true, options: { temperature } };
      parseChunk = (obj) => {
        if (obj.error) throw new Error(obj.error);
        const delta = obj.message && obj.message.content ? obj.message.content : '';
        return { delta, done: !!obj.done };
      };
    } else {
      const base = LLMClient.normalizeOpenAIBase(llmSettings.baseUrl);
      url = `${base}/chat/completions`;
      body = { model, messages, stream: true, temperature };
      parseChunk = (obj) => {
        if (obj.error) throw new Error(obj.error.message || JSON.stringify(obj.error));
        const choice = obj.choices && obj.choices[0];
        const delta = (choice && choice.delta && choice.delta.content) || '';
        const done = !!(choice && (choice.finish_reason === 'stop' || choice.finish_reason === 'eos' || choice.finish_reason === 'length'));
        return { delta, done };
      };
    }

    if (!model) {
      const err = new Error('No model selected. Refresh the model list in Settings and pick a model.');
      this.active.delete(requestId);
      onError(err);
      return;
    }

    let fullText = '';
    try {
      const res = await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/x-ndjson, text/event-stream' },
        body: JSON.stringify(body),
        signal: controller.signal
      });

      if (!res.ok) {
        const text = await res.text().catch(() => '');
        throw new Error(`LLM server returned HTTP ${res.status}: ${text.slice(0, 300)}`);
      }
      if (!res.body) throw new Error('LLM server response has no body (streaming unsupported?).');

      const reader = res.body.getReader();
      const decoder = new TextDecoder('utf-8');
      let buffer = '';
      let sawDone = false;

      const handleLine = (line) => {
        line = line.trim();
        if (!line) return;
        let payload = line;
        if (payload.startsWith('data:')) payload = payload.slice(5).trim();
        if (payload === '[DONE]') { sawDone = true; return; }
        let obj;
        try { obj = JSON.parse(payload); } catch { return; } // skip keep-alives / partial frames
        const parsed = parseChunk(obj);
        if (parsed.delta) {
          fullText += parsed.delta;
          onDelta(parsed.delta);
        }
        if (parsed.done) sawDone = true;
      };

      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        buffer += decoder.decode(value, { stream: true });
        let nl;
        while ((nl = buffer.indexOf('\n')) >= 0) {
          const line = buffer.slice(0, nl);
          buffer = buffer.slice(nl + 1);
          handleLine(line);
        }
      }
      if (buffer.trim()) handleLine(buffer);

      this.active.delete(requestId);
      if (!sawDone && !fullText) {
        throw new Error('The LLM server closed the stream without producing any content.');
      }
      onDone(fullText);
    } catch (err) {
      this.active.delete(requestId);
      if (err.name === 'AbortError') {
        // User pressed Stop - treat whatever we have as the finished answer.
        onDone(fullText, true);
        return;
      }
      const msg = /fetch failed|ECONNREFUSED|ENOTFOUND|network|Load failed/i.test(err.message || '')
        ? `Cannot reach the LLM server at ${llmSettings.baseUrl}. Is it running? (${err.message})`
        : err.message;
      onError(new Error(msg));
    }
  }

  stop(requestId) {
    const controller = this.active.get(requestId);
    if (controller) controller.abort();
    this.active.delete(requestId);
  }

  stopAll() {
    for (const controller of this.active.values()) controller.abort();
    this.active.clear();
  }
}

module.exports = { LLMClient };
