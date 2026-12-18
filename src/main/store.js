/**
 * Simple JSON-file settings store persisted in the Electron userData folder.
 * No external dependencies; secrets are stored in plain text on disk, which is
 * standard for desktop tools of this kind (see README security notes).
 */
const { app } = require('electron');
const fs = require('fs');
const path = require('path');

const DEFAULTS = {
  ninja: {
    // Instance key from INSTANCES map, or 'custom' to use baseUrl.
    instance: 'us',
    baseUrl: '',
    clientId: '',
    clientSecret: '',
    scopes: 'monitoring',
    boardId: '',
    pageSize: 50
  },
  llm: {
    // 'ollama' (native /api/chat) or 'openai' (OpenAI-compatible /v1/chat/completions,
    // works with LM Studio, llama.cpp server, vLLM, LocalAI, Ollama's /v1 shim, etc.)
    provider: 'ollama',
    baseUrl: 'http://localhost:11434',
    model: '',
    temperature: 0.4
  }
};

function settingsPath() {
  return path.join(app.getPath('userData'), 'settings.json');
}

function isObject(v) {
  return v && typeof v === 'object' && !Array.isArray(v);
}

function deepMerge(base, override) {
  const out = Array.isArray(base) ? [...base] : { ...base };
  if (!isObject(override)) return out;
  for (const key of Object.keys(override)) {
    const b = out[key];
    const o = override[key];
    out[key] = isObject(b) && isObject(o) ? deepMerge(b, o) : o;
  }
  return out;
}

function load() {
  try {
    const raw = fs.readFileSync(settingsPath(), 'utf8');
    return deepMerge(DEFAULTS, JSON.parse(raw));
  } catch (err) {
    if (err.code !== 'ENOENT') {
      console.error('Failed to read settings, using defaults:', err.message);
    }
    return deepMerge(DEFAULTS, {});
  }
}

function save(settings) {
  const merged = deepMerge(DEFAULTS, settings);
  fs.mkdirSync(path.dirname(settingsPath()), { recursive: true });
  fs.writeFileSync(settingsPath(), JSON.stringify(merged, null, 2), 'utf8');
  return merged;
}

module.exports = { load, save, DEFAULTS, settingsPath };
