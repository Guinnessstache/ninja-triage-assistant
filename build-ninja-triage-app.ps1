#requires -Version 5.1
<#
.SYNOPSIS
    Builds the complete "Ninja Triage Assistant" project (all folders and files).

.DESCRIPTION
    Self-contained generator for the Electron app that connects to a NinjaOne
    instance, reads tickets, provides built-in rectification guidance, and
    offers a chat panel backed by a local LLM (Ollama / LM Studio / any
    OpenAI-compatible server) on your network.

    Every source file is embedded below as a PowerShell single-quoted
    here-string, so this script needs no network access and no arguments.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\build-ninja-triage-app.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\build-ninja-triage-app.ps1 -Install

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\build-ninja-triage-app.ps1 -Package
    (creates the project, runs npm install, then builds the Windows installer)
#>
[CmdletBinding()]
param(
    [Parameter(HelpMessage = 'Directory where the project folder is created.')]
    [string]$TargetDir = (Join-Path $PSScriptRoot 'ninja-triage-assistant'),

    [switch]$Install,
    [switch]$Package
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

Write-Host ''
Write-Host 'Ninja Triage Assistant - project builder' -ForegroundColor Cyan
Write-Host ('Target: ' + $TargetDir)

$files = [ordered]@{}

$files['package.json'] = @'
{
  "name": "ninja-triage-assistant",
  "productName": "Ninja Triage Assistant",
  "version": "1.0.0",
  "description": "Connect to a NinjaOne instance, read tickets, get built-in rectification guidance, and triage in real time with a local LLM chat.",
  "main": "src/main/main.js",
  "author": "Jason Thistle",
  "license": "MIT",
  "private": true,
  "scripts": {
    "start": "electron .",
    "dist": "electron-builder --win",
    "dist:dir": "electron-builder --win --dir",
    "postinstall": "electron-builder install-app-deps"
  },
  "devDependencies": {
    "electron": "^31.3.0",
    "electron-builder": "^24.13.3"
  },
  "build": {
    "appId": "com.guinnessstache.ninjatriageassistant",
    "productName": "Ninja Triage Assistant",
    "directories": {
      "output": "dist",
      "buildResources": "build"
    },
    "files": [
      "src/**/*",
      "package.json"
    ],
    "win": {
      "target": [
        { "target": "nsis", "arch": ["x64"] }
      ],
      "artifactName": "${productName}-Setup-${version}.${ext}"
    },
    "nsis": {
      "oneClick": false,
      "perMachine": false,
      "allowToChangeInstallationDirectory": true,
      "createDesktopShortcut": true,
      "createStartMenuShortcut": true,
      "shortcutName": "Ninja Triage Assistant"
    }
  }
}
'@

$files['README.md'] = @'
# Ninja Triage Assistant

A Windows desktop app (Electron) for IT service desks that:

- Connects to your NinjaOne instance (Public API 2.0, OAuth2 client-credentials)
- Lists tickets per board (queue), with search and paging
- Shows the full ticket: description, status, priority, severity, tags, comments
- Generates **built-in rectification guidance** (24 playbooks: diagnosis steps,
  fix steps, copy-ready PowerShell commands, escalation notes) - no LLM needed
- Streams answers from a **local LLM on your network** (Ollama, LM Studio,
  llama.cpp, vLLM, or any OpenAI-compatible server) in a chat panel that
  automatically receives the selected ticket + guidance as context

## Project layout

```
ninja-triage-assistant/
|-- package.json
|-- README.md
|-- src/
    |-- main/                  Electron main process (API clients, settings, IPC)
    |   |-- main.js            window + IPC handlers
    |   |-- preload.js         contextBridge API surface
    |   |-- store.js           settings persistence
    |   |-- ninjaone.js        NinjaOne API client (OAuth2, boards, tickets)
    |   `-- llm.js             local LLM client (streaming)
    `-- renderer/              UI
        |-- index.html
        |-- styles.css
        |-- knowledge.js       built-in triage playbooks + matcher
        `-- renderer.js        UI logic + chat
```

## Prerequisites

- Windows 10/11 x64 for the installer (the app also runs on macOS/Linux in dev)
- Node.js LTS (https://nodejs.org) - includes npm

## Quick start

Option A - generate the project with the builder script (PowerShell):

```
powershell -ExecutionPolicy Bypass -File .\build-ninja-triage-app.ps1 -Install
```

Option B - you already have the project folder:

```
cd ninja-triage-assistant
npm install
npm start
```

## Configure (in-app, gear icon)

### NinjaOne

1. In NinjaOne create an API/OAuth2 client (Help -> API documentation, or
   Control Panel -> Integrations/API) with access to ticketing.
2. Your region host: us / us2 / eu / oc / ca / fed ->
   `https://<region>.ninjarmm.com` (or enter a custom base URL).
3. Enter Client ID, Client Secret, scopes (default: `monitoring`), then
   click **Test connection**.
4. Pick a board (queue) in the toolbar and hit **Refresh**.

### Local LLM

- **Ollama:** on the GPU machine run `OLLAMA_HOST=0.0.0.0 ollama serve` and
  `ollama pull llama3.1:8b`. In the app choose provider "Ollama",
  URL `http://<that-machine>:11434`, click the refresh button to list models.
- **LM Studio:** enable the local server (default `http://<host>:1234/v1`)
  and choose provider "OpenAI-compatible".
- Click **Test connection**, pick a model, **Save settings**.

## Build the Windows installer

```
npm run dist
```

Output: `dist\Ninja Triage Assistant-Setup-1.0.0.exe` (NSIS installer).
Building on Windows with electron-builder gives the smoothest result.

## Settings and security notes

- Settings are stored **unencrypted** at:
  `%APPDATA%\ninja-triage-assistant\settings.json`
  Use a least-privilege NinjaOne API client (read-only ticketing scopes).
- All NinjaOne/LLM traffic goes through the Electron main process; the UI runs
  with context isolation and no Node integration.
- LAN LLM servers are typically unauthenticated - keep them on a trusted
  network or front them with an authenticated reverse proxy.

## Troubleshooting

- "NinjaOne authentication failed" -> wrong client id/secret, wrong region
  host, or the API client lacks scopes (default scope string: `monitoring`).
- No boards/tickets -> the API client needs ticketing access; boards are the
  ticket queues as shown in the NinjaOne UI.
- "Cannot reach the LLM server" -> server not running, wrong URL/port, or a
  firewall block. For Ollama set `OLLAMA_HOST=0.0.0.0` so LAN clients connect.
- Ticket description empty -> the app already merges the first DESCRIPTION
  log entry into the ticket; if it is still empty the ticket truly has none.
'@

$files['.gitignore'] = @'
node_modules/
dist/
*.log
.DS_Store
Thumbs.db
'@

$files['src/main/main.js'] = @'
/**
 * Electron main process.
 * Owns the window, the NinjaOne client, the LLM client and settings persistence.
 * The renderer talks to these only through the IPC surface defined in preload.js.
 */
const { app, BrowserWindow, ipcMain, shell } = require('electron');
const path = require('path');
const store = require('./store');
const { NinjaOneClient, INSTANCES } = require('./ninjaone');
const { LLMClient } = require('./llm');

let mainWindow = null;
const llm = new LLMClient();

/** Cached NinjaOne client; rebuilt when the relevant settings change. */
let ninjaClient = null;
let ninjaClientKey = '';

function currentSettings() {
  return store.load();
}

function getNinjaClient() {
  const s = currentSettings().ninja;
  const key = JSON.stringify(s);
  if (!ninjaClient || key !== ninjaClientKey) {
    ninjaClient = new NinjaOneClient(s);
    ninjaClientKey = key;
  }
  return ninjaClient;
}

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1440,
    height: 900,
    minWidth: 1080,
    minHeight: 680,
    backgroundColor: '#0f141b',
    title: 'Ninja Triage Assistant',
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      spellcheck: false
    }
  });
  mainWindow.loadFile(path.join(__dirname, '..', 'renderer', 'index.html'));
  mainWindow.on('closed', () => { mainWindow = null; });
}

app.whenReady().then(() => {
  createWindow();
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('window-all-closed', () => {
  llm.stopAll();
  if (process.platform !== 'darwin') app.quit();
});

// ---------------------------------------------------------------------------
// Settings IPC
// ---------------------------------------------------------------------------
ipcMain.handle('settings:get', () => {
  const s = currentSettings();
  return { ...s, instances: INSTANCES };
});

ipcMain.handle('settings:save', (_event, settings) => {
  const saved = store.save(settings || {});
  // Force a fresh client on next use.
  ninjaClientKey = '';
  return saved;
});

// ---------------------------------------------------------------------------
// NinjaOne IPC
// ---------------------------------------------------------------------------
ipcMain.handle('ninja:test', async () => {
  try {
    const result = await getNinjaClient().test();
    return { ok: true, ...result };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('ninja:boards', async () => {
  try {
    const boards = await getNinjaClient().listBoards();
    return { ok: true, boards };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('ninja:tickets', async (_event, opts) => {
  try {
    const result = await getNinjaClient().listTickets(opts && opts.boardId, opts || {});
    return { ok: true, ...result };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('ninja:ticket', async (_event, ticketId) => {
  try {
    const ticket = await getNinjaClient().getTicketWithDetails(ticketId);
    return { ok: true, ticket };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('ninja:ticket-log', async (_event, ticketId) => {
  try {
    const entries = await getNinjaClient().getTicketLogEntries(ticketId);
    return { ok: true, entries };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

// ---------------------------------------------------------------------------
// Local LLM IPC
// ---------------------------------------------------------------------------
ipcMain.handle('llm:test', async () => {
  try {
    const result = await llm.test(currentSettings().llm);
    return { ok: true, ...result };
  } catch (err) {
    return { ok: false, error: err.message };
  }
});

ipcMain.handle('llm:models', async () => {
  try {
    const models = await llm.listModels(currentSettings().llm);
    return { ok: true, models };
  } catch (err) {
    return { ok: false, error: err.message, models: [] };
  }
});

ipcMain.handle('llm:chat', async (event, payload) => {
  const settings = currentSettings();
  const requestId = (payload && payload.requestId) || `req_${Date.now()}_${Math.random().toString(36).slice(2)}`;
  const messages = (payload && payload.messages) || [];
  const webContents = event.sender;

  // Fire-and-forget streaming; deltas are pushed back over the channel.
  llm.chatStream(settings.llm, messages, {
    requestId,
    onDelta: (text) => {
      if (!webContents.isDestroyed()) webContents.send('llm:delta', { requestId, text });
    },
    onDone: (fullText, aborted) => {
      if (!webContents.isDestroyed()) webContents.send('llm:done', { requestId, text: fullText, aborted: !!aborted });
    },
    onError: (err) => {
      if (!webContents.isDestroyed()) webContents.send('llm:error', { requestId, error: err.message });
    }
  });

  return { ok: true, requestId };
});

ipcMain.handle('llm:stop', (_event, requestId) => {
  llm.stop(requestId);
  return { ok: true };
});

// ---------------------------------------------------------------------------
// Misc IPC
// ---------------------------------------------------------------------------
ipcMain.handle('shell:open-external', async (_event, url) => {
  if (typeof url === 'string' && /^https?:\/\//i.test(url)) {
    await shell.openExternal(url);
  }
});

ipcMain.handle('app:versions', () => ({
  electron: process.versions.electron,
  node: process.versions.node,
  chrome: process.versions.chrome
}));
'@

$files['src/main/preload.js'] = @'
/**
 * Preload: exposes a minimal, safe API surface to the renderer via contextBridge.
 * The renderer never touches Node or net directly; all I/O happens in the main process.
 */
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('api', {
  // Settings
  getSettings: () => ipcRenderer.invoke('settings:get'),
  saveSettings: (settings) => ipcRenderer.invoke('settings:save', settings),

  // NinjaOne
  ninjaTest: () => ipcRenderer.invoke('ninja:test'),
  ninjaBoards: () => ipcRenderer.invoke('ninja:boards'),
  ninjaTickets: (opts) => ipcRenderer.invoke('ninja:tickets', opts),
  ninjaTicket: (ticketId) => ipcRenderer.invoke('ninja:ticket', ticketId),
  ninjaTicketLog: (ticketId) => ipcRenderer.invoke('ninja:ticket-log', ticketId),

  // Local LLM
  llmTest: () => ipcRenderer.invoke('llm:test'),
  llmModels: () => ipcRenderer.invoke('llm:models'),
  llmChat: (payload) => ipcRenderer.invoke('llm:chat', payload),
  llmStop: (requestId) => ipcRenderer.invoke('llm:stop', requestId),

  // Streamed chat events (delta/done/error carry {requestId, ...})
  onChatDelta: (callback) => {
    const listener = (_event, data) => callback(data);
    ipcRenderer.on('llm:delta', listener);
    return () => ipcRenderer.removeListener('llm:delta', listener);
  },
  onChatDone: (callback) => {
    const listener = (_event, data) => callback(data);
    ipcRenderer.on('llm:done', listener);
    return () => ipcRenderer.removeListener('llm:done', listener);
  },
  onChatError: (callback) => {
    const listener = (_event, data) => callback(data);
    ipcRenderer.on('llm:error', listener);
    return () => ipcRenderer.removeListener('llm:error', listener);
  },

  // Shell helpers
  openExternal: (url) => ipcRenderer.invoke('shell:open-external', url),
  versions: () => ipcRenderer.invoke('app:versions')
});
'@

$files['src/main/store.js'] = @'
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
'@

$files['src/main/ninjaone.js'] = @'
/**
 * NinjaOne Public API (v2) client.
 *
 * Auth: OAuth2 client-credentials flow against the instance host:
 *   POST {baseUrl}/ws/oauth/token  (application/x-www-form-urlencoded)
 *     grant_type=client_credentials&client_id=...&client_secret=...&scope=monitoring
 *
 * Relevant endpoints:
 *   GET  /v2/ticketing/trigger/boards                 -> ticket boards (queues)
 *   POST /v2/ticketing/trigger/board/{boardId}/run    -> paged ticket list for a board
 *   GET  /v2/ticketing/ticket/{ticketId}              -> full ticket (TicketDTO)
 *   GET  /v2/ticketing/ticket/{ticketId}/log-entry    -> ticket activity/comments
 *   GET  /v2/ticketing/statuses                       -> status definitions
 *
 * Instance hosts: us -> https://app.ninjarmm.com; us2, eu, oc, ca, fed -> https://<region>.ninjarmm.com
 * A fully custom base URL is also supported.
 */

const INSTANCES = {
  us: 'https://app.ninjarmm.com',
  us2: 'https://us2.ninjarmm.com',
  eu: 'https://eu.ninjarmm.com',
  oc: 'https://oc.ninjarmm.com',
  ca: 'https://ca.ninjarmm.com',
  fed: 'https://fed.ninjarmm.com'
};

function resolveBaseUrl(ninjaSettings) {
  if (ninjaSettings.instance === 'custom' && ninjaSettings.baseUrl) {
    return ninjaSettings.baseUrl.trim().replace(/\/+$/, '');
  }
  const base = INSTANCES[ninjaSettings.instance];
  if (!base) throw new Error(`Unknown NinjaOne instance "${ninjaSettings.instance}". Pick a region or use Custom with a base URL.`);
  return base;
}

/** Strip HTML tags and decode the common entities so bodies are readable. */
function stripHtml(html) {
  if (!html) return '';
  let text = String(html)
    .replace(/<\s*br\s*\/?>/gi, '\n')
    .replace(/<\s*\/p\s*>/gi, '\n')
    .replace(/<\s*\/div\s*>/gi, '\n')
    .replace(/<\s*\/li\s*>/gi, '\n')
    .replace(/<\s*li\s*[^>]*>/gi, '- ')
    .replace(/<\s*\/tr\s*>/gi, '\n')
    .replace(/<[^>]+>/g, '');
  const entities = {
    '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'",
    '&apos;': "'", '&nbsp;': ' ', '&ndash;': '\u2013', '&mdash;': '\u2014', '&hellip;': '\u2026'
  };
  text = text.replace(/&[a-z#0-9]+;/gi, (m) => (entities[m.toLowerCase()] !== undefined ? entities[m.toLowerCase()] : m));
  return text.replace(/\n{3,}/g, '\n\n').trim();
}

/** Board-run rows are dynamic column maps; cells may be plain or wrapped objects. */
function cellText(value) {
  if (value === null || value === undefined) return '';
  if (typeof value === 'string') return value;
  if (typeof value === 'number' || typeof value === 'boolean') return String(value);
  if (typeof value === 'object') {
    for (const key of ['value', 'displayValue', 'text', 'displayName', 'name', 'label', 'subject']) {
      if (value[key] !== undefined && value[key] !== null && typeof value[key] !== 'object') return String(value[key]);
    }
    if (value.status && typeof value.status === 'object') return cellText(value.status);
    try { return JSON.stringify(value); } catch { return ''; }
  }
  return String(value);
}

function pick(row, ...keys) {
  for (const key of keys) {
    const lower = Object.keys(row).find((k) => k.toLowerCase() === key.toLowerCase());
    if (lower !== undefined) {
      const text = cellText(row[lower]);
      if (text !== '') return text;
    }
  }
  return '';
}

/** Normalize a board-run row (or any ticket-ish object) into a flat summary. */
function normalizeTicketRow(row) {
  if (!row || typeof row !== 'object') return null;
  const id = pick(row, 'id', 'ticketId', 'ticket_id');
  const createdRaw = pick(row, 'createTime', 'createdTime', 'created', 'createdAt');
  let createTime = null;
  const asNumber = Number(createdRaw);
  if (createdRaw && !Number.isNaN(asNumber) && asNumber > 1e12) createTime = asNumber;
  else if (createdRaw) {
    const parsed = Date.parse(createdRaw);
    if (!Number.isNaN(parsed)) createTime = parsed;
  }
  return {
    id: id.replace(/\D/g, '') || id,
    subject: pick(row, 'subject', 'title', 'summary'),
    status: pick(row, 'status', 'statusName', 'state'),
    priority: pick(row, 'priority', 'priorityName'),
    severity: pick(row, 'severity', 'severityName'),
    type: pick(row, 'type', 'ticketType'),
    source: pick(row, 'source'),
    device: pick(row, 'device', 'deviceName', 'nodeName', 'node', 'computerName', 'machineName'),
    organization: pick(row, 'organization', 'organizationName', 'client', 'clientName', 'company'),
    tags: pick(row, 'tags'),
    createTime
  };
}

class NinjaOneClient {
  /**
   * @param {object} ninjaSettings slice of app settings (instance/baseUrl/clientId/clientSecret/scopes)
   */
  constructor(ninjaSettings) {
    this.settings = { ...ninjaSettings };
    this.baseUrl = resolveBaseUrl(ninjaSettings);
    this.token = null;
    this.tokenExpiresAt = 0;
  }

  async getToken(force = false) {
    if (!force && this.token && Date.now() < this.tokenExpiresAt - 60000) return this.token;
    if (!this.settings.clientId || !this.settings.clientSecret) {
      throw new Error('Missing NinjaOne API client ID or secret. Configure them in Settings.');
    }
    const body = new URLSearchParams({
      grant_type: 'client_credentials',
      client_id: this.settings.clientId.trim(),
      client_secret: this.settings.clientSecret.trim(),
      scope: (this.settings.scopes || 'monitoring').trim()
    });
    let res;
    try {
      res = await fetch(`${this.baseUrl}/ws/oauth/token`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded', Accept: 'application/json' },
        body
      });
    } catch (err) {
      throw new Error(`Cannot reach NinjaOne at ${this.baseUrl}: ${err.message}`);
    }
    const text = await res.text();
    let data;
    try { data = JSON.parse(text); } catch { data = null; }
    if (!res.ok) {
      const detail = (data && (data.error_description || data.error || data.message)) || text.slice(0, 300);
      throw new Error(`NinjaOne authentication failed (HTTP ${res.status}): ${detail}`);
    }
    if (!data || !data.access_token) throw new Error('NinjaOne token response did not contain an access_token.');
    this.token = data.access_token;
    const expiresIn = Number(data.expires_in) || 3600;
    this.tokenExpiresAt = Date.now() + expiresIn * 1000;
    return this.token;
  }

  async api(method, apiPath, body, retryOnAuth = true) {
    const token = await this.getToken(false);
    const options = {
      method,
      headers: {
        Authorization: `Bearer ${token}`,
        Accept: 'application/json'
      }
    };
    if (body !== undefined) {
      options.headers['Content-Type'] = 'application/json';
      options.body = JSON.stringify(body);
    }
    let res;
    try {
      res = await fetch(`${this.baseUrl}${apiPath}`, options);
    } catch (err) {
      throw new Error(`Network error calling ${apiPath}: ${err.message}`);
    }
    if (res.status === 401 && retryOnAuth) {
      await this.getToken(true);
      return this.api(method, apiPath, body, false);
    }
    const text = await res.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch { /* non-JSON body */ }
    if (!res.ok) {
      const detail = (data && (data.message || data.error || data.error_description || data.title)) || text.slice(0, 300);
      throw new Error(`NinjaOne API ${method} ${apiPath} failed (HTTP ${res.status}): ${detail}`);
    }
    return data;
  }

  /** Quick connectivity + credentials check. Returns a human-readable summary. */
  async test() {
    await this.getToken(true);
    const boards = await this.listBoards();
    return { ok: true, boards: boards.length, baseUrl: this.baseUrl };
  }

  async listBoards() {
    const data = await this.api('GET', '/v2/ticketing/trigger/boards');
    const list = Array.isArray(data) ? data : (data && (data.data || data.boards)) || [];
    return list.map((b) => ({
      id: String(b.id ?? ''),
      name: b.name || b.displayName || `Board ${b.id}`,
      description: b.description || '',
      system: !!b.system,
      ticketCount: b.ticketCount
    }));
  }

  /**
   * Run a ticket board to get a paged list of tickets.
   * @param {string} boardId
   * @param {{pageSize?:number, searchCriteria?:string, lastCursorId?:number|string}} opts
   */
  async listTickets(boardId, opts = {}) {
    if (!boardId) throw new Error('No ticket board selected. Pick a board (queue) in the toolbar or Settings.');
    const body = {};
    const pageSize = Number(opts.pageSize) || 50;
    body.pageSize = Math.min(Math.max(pageSize, 1), 1000);
    if (opts.searchCriteria && opts.searchCriteria.trim()) body.searchCriteria = opts.searchCriteria.trim();
    if (opts.lastCursorId !== undefined && opts.lastCursorId !== null && opts.lastCursorId !== '') body.lastCursorId = opts.lastCursorId;
    const data = await this.api('POST', `/v2/ticketing/trigger/board/${encodeURIComponent(boardId)}/run`, body);
    const rows = Array.isArray(data) ? data : (data && data.data) || [];
    const metadata = (data && data.metadata) || null;
    const tickets = rows.map(normalizeTicketRow).filter(Boolean);
    const nextCursorId = metadata ? (metadata.lastCursorId ?? metadata.nextCursorId ?? null) : null;
    return { tickets, metadata, nextCursorId, columns: (metadata && metadata.columns) || [] };
  }

  /** Full ticket record (TicketDTO). */
  async getTicket(ticketId) {
    const ticket = await this.api('GET', `/v2/ticketing/ticket/${encodeURIComponent(ticketId)}`);
    return this.enrichTicket(ticket);
  }

  /** Ticket activity: description entry plus comments and system log. */
  async getTicketLogEntries(ticketId) {
    const data = await this.api('GET', `/v2/ticketing/ticket/${encodeURIComponent(ticketId)}/log-entry`);
    const list = Array.isArray(data) ? data : (data && data.data) || [];
    return list.map((entry) => ({
      id: entry.id,
      type: entry.type, // DESCRIPTION | COMMENT | CONDITION | SAVE | DELETE | PRODUCT
      authorType: entry.appUserContactType,
      authorUid: entry.appUserContactUid,
      system: !!entry.system,
      publicEntry: !!entry.publicEntry,
      createTime: entry.createTime,
      body: stripHtml(entry.htmlBody || entry.body || ''),
      timeTracked: entry.timeTracked
    }));
  }

  /** Combine ticket record with its description/comments into a triage-ready object. */
  async getTicketWithDetails(ticketId) {
    const ticket = await this.getTicket(ticketId);
    let entries = [];
    try {
      entries = await this.getTicketLogEntries(ticketId);
    } catch (err) {
      console.error('Failed to load ticket log entries:', err.message);
    }
    const descriptionEntry = entries.find((e) => e.type === 'DESCRIPTION');
    const comments = entries.filter((e) => e.type === 'COMMENT');
    ticket.description = descriptionEntry ? descriptionEntry.body : (ticket.description || '');
    ticket.comments = comments;
    ticket.allEntries = entries;
    return ticket;
  }

  /** Flatten the TicketDTO fields the UI needs. */
  enrichTicket(ticket) {
    const status = ticket.status || {};
    return {
      id: String(ticket.id ?? ''),
      subject: ticket.subject || '(no subject)',
      type: ticket.type || '',
      priority: ticket.priority || '',
      severity: ticket.severity || '',
      source: ticket.source || '',
      status: {
        id: status.statusId ?? '',
        name: status.name || '',
        displayName: status.displayName || status.name || ''
      },
      tags: Array.isArray(ticket.tags) ? ticket.tags : [],
      nodeId: ticket.nodeId ?? null,
      clientId: ticket.clientId ?? null,
      locationId: ticket.locationId ?? null,
      createTime: typeof ticket.createTime === 'number' ? ticket.createTime : null,
      attributeValues: ticket.attributeValues || [],
      description: '',
      comments: []
    };
  }
}

module.exports = { NinjaOneClient, INSTANCES, stripHtml, normalizeTicketRow };
'@

$files['src/main/llm.js'] = @'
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
'@

$files['src/renderer/index.html'] = @'
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta http-equiv="Content-Security-Policy" content="default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:;" />
  <title>Ninja Triage Assistant</title>
  <link rel="stylesheet" href="styles.css" />
</head>
<body>
  <div id="app">
    <!-- ============ Header ============ -->
    <header id="topbar">
      <div class="brand">
        <span class="brand-mark">&#9876;</span>
        <span class="brand-name">Ninja Triage Assistant</span>
      </div>
      <div class="status-pills">
        <span id="pill-ninja" class="pill pill-neutral" title="NinjaOne connection status">NinjaOne: not connected</span>
        <span id="pill-llm" class="pill pill-neutral" title="Local LLM status">LLM: not configured</span>
      </div>
      <div class="topbar-actions">
        <button id="btn-settings" class="btn btn-ghost" title="Settings">&#9881; Settings</button>
      </div>
    </header>

    <!-- ============ Toolbar ============ -->
    <div id="toolbar">
      <label class="toolbar-label" for="sel-board">Board</label>
      <select id="sel-board" class="input"><option value="">- select a board (queue) -</option></select>
      <input id="txt-search" class="input input-search" type="text" placeholder="Search tickets (board search criteria)..." />
      <button id="btn-refresh" class="btn btn-primary" title="Load tickets from the selected board">&#8635; Refresh</button>
      <label class="toolbar-label" for="sel-pagesize">Page</label>
      <select id="sel-pagesize" class="input input-narrow">
        <option value="25">25</option>
        <option value="50" selected>50</option>
        <option value="100">100</option>
        <option value="200">200</option>
      </select>
      <span id="queue-status" class="queue-status"></span>
    </div>

    <!-- ============ Main 3-pane layout ============ -->
    <main id="main">
      <!-- Pane 1: ticket queue -->
      <section id="pane-queue" class="pane">
        <div class="pane-header">Ticket Queue <span id="ticket-count" class="count-badge"></span></div>
        <div id="ticket-list" class="ticket-list" role="listbox" aria-label="Tickets">
          <div class="empty-state">
            <p>Connect to NinjaOne and select a board to load tickets.</p>
            <p class="hint">Tip: create an API client in NinjaOne (Control Panel &rarr; Integrations or API) and enter the credentials in <b>Settings</b>.</p>
          </div>
        </div>
      </section>

      <!-- Pane 2: ticket detail + guidance tabs -->
      <section id="pane-detail" class="pane">
        <div class="tabs" role="tablist">
          <button id="tab-btn-detail" class="tab active" role="tab">Ticket</button>
          <button id="tab-btn-guidance" class="tab" role="tab">Rectification Guidance</button>
        </div>
        <div id="tab-detail" class="tab-panel active">
          <div class="empty-state"><p>Select a ticket from the queue.</p></div>
        </div>
        <div id="tab-guidance" class="tab-panel">
          <div class="empty-state"><p>Select a ticket to generate rectification guidance.</p></div>
        </div>
      </section>

      <!-- Pane 3: AI chat -->
      <section id="pane-chat" class="pane">
        <div class="pane-header">
          AI Triage Assistant
          <span id="chat-context-chip" class="count-badge" title="Ticket currently loaded into the AI context">no ticket</span>
        </div>
        <div id="chat-messages" class="chat-messages">
          <div class="chat-welcome">
            <p><b>Real-time triage with your local LLM.</b></p>
            <p>Select a ticket and I'll pull it (plus the built-in guidance matches) into context, then help you diagnose and fix it.</p>
            <p class="hint">Works with Ollama, LM Studio, llama.cpp and any OpenAI-compatible server on your network. Configure the endpoint in <b>Settings</b>.</p>
          </div>
        </div>
        <div class="chat-quick-actions">
          <button class="btn btn-quick" data-action="analyze">&#128269; Analyze ticket</button>
          <button class="btn btn-quick" data-action="steps">&#128203; Suggested next steps</button>
          <button class="btn btn-quick" data-action="reply">&#9993; Draft customer reply</button>
          <button class="btn btn-quick" data-action="clear">&#128465; Clear chat</button>
        </div>
        <div class="chat-input-row">
          <textarea id="chat-input" class="input chat-input" rows="2" placeholder="Ask about the selected ticket... (Enter to send, Shift+Enter for newline)"></textarea>
          <button id="btn-send" class="btn btn-primary btn-send" title="Send">&#9654;</button>
          <button id="btn-stop" class="btn btn-danger btn-send" title="Stop generating" style="display:none">&#9632;</button>
        </div>
      </section>
    </main>

    <!-- ============ Settings modal ============ -->
    <div id="settings-overlay" class="overlay" style="display:none">
      <div class="modal">
        <div class="modal-header">
          <h2>Settings</h2>
          <button id="btn-settings-close" class="btn btn-ghost" title="Close">&#10005;</button>
        </div>
        <div class="modal-body">
          <fieldset>
            <legend>NinjaOne connection</legend>
            <div class="form-grid">
              <label>Instance / region
                <select id="set-instance" class="input">
                  <option value="us">US (app.ninjarmm.com)</option>
                  <option value="us2">US2 (us2.ninjarmm.com)</option>
                  <option value="eu">EU (eu.ninjarmm.com)</option>
                  <option value="oc">OC (oc.ninjarmm.com)</option>
                  <option value="ca">CA (ca.ninjarmm.com)</option>
                  <option value="fed">Fed (fed.ninjarmm.com)</option>
                  <option value="custom">Custom...</option>
                </select>
              </label>
              <label id="set-baseurl-row" style="display:none">Base URL
                <input id="set-baseurl" class="input" type="text" placeholder="https://yourinstance.ninjarmm.com" />
              </label>
              <label>Client ID
                <input id="set-clientid" class="input" type="text" placeholder="OAuth2 client ID" autocomplete="off" />
              </label>
              <label>Client Secret
                <input id="set-clientsecret" class="input" type="password" placeholder="OAuth2 client secret" autocomplete="off" />
              </label>
              <label>Scopes
                <input id="set-scopes" class="input" type="text" placeholder="monitoring" value="monitoring" />
              </label>
              <div class="form-actions">
                <button id="btn-test-ninja" class="btn">Test connection</button>
                <span id="ninja-test-result" class="test-result"></span>
              </div>
            </div>
            <p class="field-help">Create an OAuth2 API client in NinjaOne (Help &rarr; API documentation / Integrations) and grant it ticketing access. The client-credentials flow is used; tokens are cached in memory only.</p>
          </fieldset>

          <fieldset>
            <legend>Local LLM</legend>
            <div class="form-grid">
              <label>Provider
                <select id="set-llm-provider" class="input">
                  <option value="ollama">Ollama (native API)</option>
                  <option value="openai">OpenAI-compatible (LM Studio, llama.cpp, vLLM...)</option>
                </select>
              </label>
              <label>Server URL
                <input id="set-llm-url" class="input" type="text" placeholder="http://192.168.1.50:11434" />
              </label>
              <label>Model
                <span class="inline-row">
                  <select id="set-llm-model" class="input"><option value="">(refresh to load models)</option></select>
                  <button id="btn-refresh-models" class="btn" title="Fetch model list from the server">&#8635;</button>
                </span>
              </label>
              <label>Temperature
                <input id="set-llm-temp" class="input input-narrow" type="number" min="0" max="2" step="0.1" value="0.4" />
              </label>
              <div class="form-actions">
                <button id="btn-test-llm" class="btn">Test connection</button>
                <span id="llm-test-result" class="test-result"></span>
              </div>
            </div>
            <p class="field-help">Ollama example: <code>ollama serve</code> with <code>OLLAMA_HOST=0.0.0.0</code> so other machines can reach it, then URL <code>http://&lt;host&gt;:11434</code>. LM Studio: enable the local server (default <code>http://&lt;host&gt;:1234/v1</code>) and choose "OpenAI-compatible".</p>
          </fieldset>
        </div>
        <div class="modal-footer">
          <span class="field-help">Credentials are stored unencrypted in this machine's app-data folder.</span>
          <button id="btn-save-settings" class="btn btn-primary">Save settings</button>
        </div>
      </div>
    </div>

    <div id="toast" class="toast" style="display:none"></div>
  </div>

  <script src="knowledge.js"></script>
  <script src="renderer.js"></script>
</body>
</html>
'@

$files['src/renderer/styles.css'] = @'
/* ================= Theme ================= */
:root {
  --bg: #0f141b;
  --bg-panel: #151c26;
  --bg-panel-2: #1a2330;
  --bg-hover: #202c3d;
  --bg-selected: #1d3a5f;
  --border: #2a3646;
  --text: #dce3ec;
  --text-dim: #8b98a9;
  --accent: #4da3ff;
  --accent-strong: #2f86e0;
  --green: #3fb96f;
  --yellow: #e0b34d;
  --red: #e05c5c;
  --purple: #a78bfa;
  --radius: 8px;
  --font: 'Segoe UI', system-ui, -apple-system, sans-serif;
  --mono: 'Cascadia Code', 'Consolas', 'Courier New', monospace;
}

* { box-sizing: border-box; margin: 0; padding: 0; }

html, body, #app {
  height: 100%;
  overflow: hidden;
}

body {
  font-family: var(--font);
  font-size: 13.5px;
  color: var(--text);
  background: var(--bg);
}

#app {
  display: flex;
  flex-direction: column;
}

/* ================= Header ================= */
#topbar {
  display: flex;
  align-items: center;
  gap: 16px;
  padding: 8px 14px;
  background: var(--bg-panel);
  border-bottom: 1px solid var(--border);
  flex: 0 0 auto;
}

.brand { display: flex; align-items: center; gap: 8px; }
.brand-mark { font-size: 18px; color: var(--accent); }
.brand-name { font-weight: 600; font-size: 15px; letter-spacing: 0.2px; }

.status-pills { display: flex; gap: 8px; margin-left: auto; }

.pill {
  font-size: 11.5px;
  padding: 3px 10px;
  border-radius: 999px;
  border: 1px solid var(--border);
  color: var(--text-dim);
  background: var(--bg-panel-2);
  white-space: nowrap;
}
.pill-ok { color: #baf5cf; border-color: #2c5e3f; background: #16301f; }
.pill-err { color: #f5c1c1; border-color: #6e3535; background: #33191a; }
.pill-busy { color: #f2e3b8; border-color: #6e5f35; background: #33290f; }

/* ================= Toolbar ================= */
#toolbar {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 8px 14px;
  background: var(--bg-panel);
  border-bottom: 1px solid var(--border);
  flex: 0 0 auto;
}

.toolbar-label { color: var(--text-dim); font-size: 12px; }

.queue-status { margin-left: auto; color: var(--text-dim); font-size: 12px; }

/* ================= Inputs & buttons ================= */
.input {
  background: var(--bg);
  color: var(--text);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 6px 10px;
  font-family: var(--font);
  font-size: 13px;
  outline: none;
  min-width: 0;
}
.input:focus { border-color: var(--accent-strong); }
.input-search { flex: 1; max-width: 420px; }
.input-narrow { width: 80px; }

select.input { cursor: pointer; }
#sel-board { max-width: 320px; }

.btn {
  background: var(--bg-panel-2);
  color: var(--text);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 6px 12px;
  font-size: 13px;
  font-family: var(--font);
  cursor: pointer;
  white-space: nowrap;
}
.btn:hover { background: var(--bg-hover); }
.btn:disabled { opacity: 0.5; cursor: not-allowed; }
.btn-primary { background: var(--accent-strong); border-color: var(--accent-strong); color: #fff; }
.btn-primary:hover { background: var(--accent); border-color: var(--accent); }
.btn-danger { background: #8f3a3a; border-color: #8f3a3a; color: #fff; }
.btn-ghost { background: transparent; border-color: transparent; }
.btn-ghost:hover { background: var(--bg-hover); }
.btn-send { padding: 6px 14px; font-size: 14px; }
.btn-quick { font-size: 12px; padding: 4px 10px; color: var(--text-dim); }
.btn-quick:hover { color: var(--text); }

/* ================= Main layout ================= */
#main {
  flex: 1 1 auto;
  display: grid;
  grid-template-columns: minmax(300px, 1.1fr) minmax(380px, 1.5fr) minmax(340px, 1.1fr);
  gap: 10px;
  padding: 10px;
  overflow: hidden;
  min-height: 0;
}

.pane {
  background: var(--bg-panel);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  display: flex;
  flex-direction: column;
  overflow: hidden;
  min-height: 0;
}

.pane-header {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 8px 12px;
  font-weight: 600;
  font-size: 12.5px;
  text-transform: uppercase;
  letter-spacing: 0.6px;
  color: var(--text-dim);
  border-bottom: 1px solid var(--border);
  flex: 0 0 auto;
}

.count-badge {
  font-size: 11px;
  font-weight: 500;
  background: var(--bg-panel-2);
  border: 1px solid var(--border);
  color: var(--text-dim);
  border-radius: 999px;
  padding: 1px 8px;
  max-width: 260px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

/* ================= Ticket queue ================= */
.ticket-list { overflow-y: auto; flex: 1 1 auto; }

.ticket-row {
  padding: 9px 12px;
  border-bottom: 1px solid var(--border);
  cursor: pointer;
  display: flex;
  flex-direction: column;
  gap: 4px;
}
.ticket-row:hover { background: var(--bg-hover); }
.ticket-row.selected { background: var(--bg-selected); border-left: 3px solid var(--accent); padding-left: 9px; }

.ticket-row-top { display: flex; align-items: center; gap: 6px; }
.ticket-id { color: var(--text-dim); font-size: 11.5px; font-family: var(--mono); flex: 0 0 auto; }
.ticket-subject {
  font-size: 13px;
  flex: 1 1 auto;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.ticket-row-bottom { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }

.tag {
  font-size: 10.5px;
  border-radius: 4px;
  padding: 1px 6px;
  border: 1px solid var(--border);
  color: var(--text-dim);
  background: var(--bg-panel-2);
  white-space: nowrap;
}
.tag-status { color: #9fd4ff; border-color: #2c4a6e; }
.tag-prio-HIGH, .tag-sev-CRITICAL, .tag-sev-MAJOR { color: #ffb4b4; border-color: #6e2c2c; background: #2e1616; }
.tag-prio-MEDIUM, .tag-sev-MODERATE { color: #ffe0a3; border-color: #6e5a2c; background: #2e2716; }
.tag-prio-LOW, .tag-sev-MINOR { color: #b9f0cd; border-color: #2c6e45; background: #162e1f; }
.ticket-device { color: var(--text-dim); font-size: 11px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 100%; }
.ticket-time { color: var(--text-dim); font-size: 11px; margin-left: auto; flex: 0 0 auto; }

/* ================= Empty states ================= */
.empty-state {
  padding: 28px 22px;
  color: var(--text-dim);
  display: flex;
  flex-direction: column;
  gap: 10px;
  line-height: 1.55;
}
.empty-state .hint { font-size: 12px; opacity: 0.8; }

/* ================= Tabs ================= */
.tabs {
  display: flex;
  border-bottom: 1px solid var(--border);
  flex: 0 0 auto;
}
.tab {
  background: transparent;
  border: none;
  color: var(--text-dim);
  padding: 9px 16px;
  font-size: 13px;
  font-family: var(--font);
  cursor: pointer;
  border-bottom: 2px solid transparent;
}
.tab:hover { color: var(--text); }
.tab.active { color: var(--text); border-bottom-color: var(--accent); font-weight: 600; }

.tab-panel { display: none; overflow-y: auto; flex: 1 1 auto; padding: 14px 16px; }
.tab-panel.active { display: block; }

/* ================= Ticket detail ================= */
.detail-title { font-size: 16px; font-weight: 600; line-height: 1.35; margin-bottom: 8px; }
.detail-meta { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 14px; }

.detail-section { margin-bottom: 16px; }
.detail-section h3 {
  font-size: 12px;
  text-transform: uppercase;
  letter-spacing: 0.6px;
  color: var(--text-dim);
  margin-bottom: 6px;
}
.detail-body {
  white-space: pre-wrap;
  line-height: 1.55;
  background: var(--bg-panel-2);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 10px 12px;
  max-height: 300px;
  overflow-y: auto;
}

.comment { border-left: 3px solid var(--border); padding: 6px 10px; margin-bottom: 8px; background: var(--bg-panel-2); border-radius: 0 var(--radius) var(--radius) 0; }
.comment-head { display: flex; gap: 8px; color: var(--text-dim); font-size: 11.5px; margin-bottom: 4px; }
.comment-body { white-space: pre-wrap; line-height: 1.5; }

.kv-grid { display: grid; grid-template-columns: 130px 1fr; gap: 4px 10px; font-size: 12.5px; }
.kv-grid .k { color: var(--text-dim); }

/* ================= Guidance ================= */
.guidance-match {
  border: 1px solid var(--border);
  border-radius: var(--radius);
  margin-bottom: 12px;
  overflow: hidden;
  background: var(--bg-panel-2);
}
.guidance-match-header {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 9px 12px;
  cursor: pointer;
  background: var(--bg-hover);
}
.guidance-match-header .grow { flex: 1; }
.guidance-match-title { font-weight: 600; font-size: 13.5px; }
.guidance-match-cat { color: var(--text-dim); font-size: 11.5px; }

.conf-badge { font-size: 10.5px; border-radius: 4px; padding: 1px 7px; border: 1px solid; white-space: nowrap; }
.conf-high { color: #baf5cf; border-color: #2c5e3f; background: #16301f; }
.conf-medium { color: #f2e3b8; border-color: #6e5f35; background: #33290f; }
.conf-low { color: var(--text-dim); border-color: var(--border); }

.guidance-body { padding: 12px 14px; display: flex; flex-direction: column; gap: 12px; }
.guidance-body h4 {
  font-size: 11.5px;
  text-transform: uppercase;
  letter-spacing: 0.6px;
  color: var(--accent);
  margin-bottom: 5px;
}
.guidance-body ol, .guidance-body ul { padding-left: 20px; display: flex; flex-direction: column; gap: 5px; line-height: 1.5; }
.guidance-body .matched-terms { color: var(--text-dim); font-size: 12px; }
.guidance-body .escalate { color: #ffd9a8; background: #2e2416; border: 1px solid #5f4a26; border-radius: var(--radius); padding: 8px 10px; font-size: 12.5px; line-height: 1.5; }

code, .cmd-code {
  font-family: var(--mono);
  font-size: 12px;
  background: #10161f;
  border: 1px solid var(--border);
  border-radius: 5px;
  padding: 1px 5px;
  color: #a5d6ff;
}

cmd-block, .cmd-block { display: flex; flex-direction: column; gap: 4px; }
.cmd-row {
  display: flex;
  align-items: flex-start;
  gap: 8px;
  background: #10161f;
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 8px 10px;
}
.cmd-row pre {
  flex: 1;
  font-family: var(--mono);
  font-size: 12px;
  color: #a5d6ff;
  white-space: pre-wrap;
  word-break: break-word;
  line-height: 1.5;
}
.cmd-row .btn { font-size: 11px; padding: 2px 8px; flex: 0 0 auto; }
.cmd-label { font-size: 11.5px; color: var(--text-dim); }

/* inline code inside guidance lists */
.guidance-body li code { word-break: break-all; }

/* ================= Chat ================= */
.chat-messages {
  flex: 1 1 auto;
  overflow-y: auto;
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.chat-welcome { color: var(--text-dim); line-height: 1.6; display: flex; flex-direction: column; gap: 8px; }
.chat-welcome .hint { font-size: 12px; opacity: 0.85; }

.msg { border-radius: var(--radius); padding: 9px 12px; line-height: 1.55; max-width: 100%; overflow-wrap: anywhere; }
.msg-user { background: #1d3a5f; border: 1px solid #2c4a6e; align-self: flex-end; max-width: 92%; }
.msg-assistant { background: var(--bg-panel-2); border: 1px solid var(--border); align-self: flex-start; width: 100%; }
.msg-error { background: #33191a; border: 1px solid #6e3535; color: #f5c1c1; align-self: stretch; }
.msg-role { font-size: 10.5px; text-transform: uppercase; letter-spacing: 0.6px; color: var(--text-dim); margin-bottom: 4px; }
.msg-content { white-space: normal; }
.msg-content p { margin-bottom: 6px; }
.msg-content p:last-child { margin-bottom: 0; }
.msg-content pre {
  background: #10161f;
  border: 1px solid var(--border);
  border-radius: 6px;
  padding: 8px 10px;
  overflow-x: auto;
  margin: 6px 0;
}
.msg-content code { font-family: var(--mono); font-size: 12px; color: #a5d6ff; }
.msg-content pre code { background: none; border: none; padding: 0; }
.msg-content ul, .msg-content ol { padding-left: 18px; margin: 4px 0; }
.msg-content h1, .msg-content h2, .msg-content h3, .msg-content h4 { font-size: 13.5px; margin: 8px 0 4px; color: var(--text); }
.msg-content strong { color: #fff; }
.msg-content a { color: var(--accent); }

.typing-cursor::after {
  content: '\258B';
  animation: blink 1s step-start infinite;
  color: var(--accent);
}
@keyframes blink { 50% { opacity: 0; } }

.chat-quick-actions {
  display: flex;
  gap: 6px;
  padding: 6px 10px;
  border-top: 1px solid var(--border);
  flex-wrap: wrap;
  flex: 0 0 auto;
}

.chat-input-row {
  display: flex;
  gap: 6px;
  padding: 8px 10px 10px;
  flex: 0 0 auto;
  align-items: flex-end;
}
.chat-input { flex: 1; resize: none; line-height: 1.45; }

/* ================= Settings modal ================= */
.overlay {
  position: fixed;
  inset: 0;
  background: rgba(5, 8, 12, 0.72);
  display: flex;
  align-items: center;
  justify-content: center;
  z-index: 100;
}

.modal {
  background: var(--bg-panel);
  border: 1px solid var(--border);
  border-radius: 12px;
  width: min(720px, 94vw);
  max-height: 90vh;
  display: flex;
  flex-direction: column;
  box-shadow: 0 18px 60px rgba(0,0,0,0.5);
}

.modal-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 14px 18px;
  border-bottom: 1px solid var(--border);
}
.modal-header h2 { font-size: 16px; }

.modal-body { padding: 16px 18px; overflow-y: auto; display: flex; flex-direction: column; gap: 18px; }

fieldset {
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 14px;
}
legend { padding: 0 8px; font-weight: 600; font-size: 13px; color: var(--accent); }

.form-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; }
.form-grid label { display: flex; flex-direction: column; gap: 5px; font-size: 12.5px; color: var(--text-dim); }
.form-actions { grid-column: 1 / -1; display: flex; align-items: center; gap: 10px; }
.inline-row { display: flex; gap: 6px; }
.inline-row .input { flex: 1; }

.field-help { font-size: 11.5px; color: var(--text-dim); line-height: 1.5; margin-top: 8px; }
.field-help code { font-size: 11px; }

.test-result { font-size: 12px; }
.test-result.ok { color: #9fe8bb; }
.test-result.err { color: #f0a8a8; }

.modal-footer {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 12px 18px;
  border-top: 1px solid var(--border);
}
.modal-footer .field-help { margin-top: 0; }

/* ================= Toast ================= */
.toast {
  position: fixed;
  bottom: 18px;
  left: 50%;
  transform: translateX(-50%);
  background: var(--bg-panel-2);
  border: 1px solid var(--border);
  color: var(--text);
  border-radius: var(--radius);
  padding: 9px 16px;
  font-size: 13px;
  z-index: 200;
  box-shadow: 0 8px 30px rgba(0,0,0,0.45);
  max-width: 80vw;
}
.toast.toast-err { border-color: #6e3535; background: #33191a; color: #f5c1c1; }
.toast.toast-ok { border-color: #2c5e3f; background: #16301f; color: #baf5cf; }

/* ================= Scrollbars ================= */
::-webkit-scrollbar { width: 10px; height: 10px; }
::-webkit-scrollbar-track { background: transparent; }
::-webkit-scrollbar-thumb { background: #2a3646; border-radius: 6px; border: 2px solid var(--bg-panel); }
::-webkit-scrollbar-thumb:hover { background: #3a4a60; }

/* ================= Narrow windows ================= */
@media (max-width: 1250px) {
  #main { grid-template-columns: minmax(260px, 1fr) minmax(320px, 1.4fr); }
  #pane-chat { grid-column: 1 / -1; max-height: 320px; }
}
'@

$files['src/renderer/knowledge.js'] = @'
/**
 * Built-in triage knowledge base.
 * Rule-based matching over ticket subject/description/tags that produces
 * diagnosis + rectification guidance without needing the LLM. The LLM chat
 * receives the top matches as context for smarter, ticket-specific advice.
 *
 * Works both in the browser (globalThis.TriageRules) and in Node (module.exports)
 * so it can be unit-tested from the CLI.
 */
(function (root) {
  'use strict';

  const RULES = [
    {
      id: 'disk-space',
      title: 'Low / full disk space',
      category: 'Storage',
      keywords: ['disk space', 'disk full', 'out of space', 'storage full', 'not enough space', 'low disk', 'c: drive', 'c drive', 'drive full', 'drive almost full', 'disk capacity', 'free space', 'no space left'],
      diagnosis: [
        'Confirm which drive is full and by how much (Win+X -> Disk Management, or `Get-PSDrive C`).',
        'Check the biggest consumers (see commands) - typical offenders: Windows Update cache (C:\\Windows\\SoftwareDistribution), temp folders, hibernation file, user Downloads, browser caches, shadow copies, huge log files.',
        'If the machine is backed up, verify backup/restore points or VSS store are not hoarding space on the local disk.'
      ],
      fixes: [
        'Run Disk Cleanup including "Windows Update Cleanup" and previous Windows installations: `cleanmgr /sageset:1` then `cleanmgr /sagerun:1`.',
        'Clear temp folders: `Remove-Item $env:TEMP\* -Recurse -Force -ErrorAction SilentlyContinue` and `C:\Windows\Temp`.',
        'Move/compress user data (Downloads, Desktop, Documents) to server/SharePoint per policy.',
        'Disable hibernation if not needed: `powercfg /h off` (frees hiberfil.sys).',
        'Trim VSS shadow copies: `vssadmin resize shadowstorage /for=C: /on=C: /maxsize=5%`.',
        'If the user legitimately needs more space, raise a storage/hardware upgrade ticket instead of deleting business data.'
      ],
      commands: [
        { label: 'Largest folders on C:', code: 'Get-ChildItem C:\ -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object { $s=(Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; [pscustomobject]@{Folder=$_.FullName;SizeGB=[math]::Round($s/1GB,2)} } | Sort-Object SizeGB -Descending | Select-Object -First 10' },
        { label: 'Disk free space', code: 'Get-PSDrive -PSProvider FileSystem | Select-Object Name,@{n="FreeGB";e={[math]::Round($_.Free/1GB,1)}},@{n="UsedGB";e={[math]::Round($_.Used/1GB,1)}}' }
      ],
      escalate: 'Escalate to hardware/procurement if the disk is >90% full after cleanup and the role requires more space - propose SSD upgrade or migrated storage.'
    },
    {
      id: 'printer',
      title: 'Printer offline / printing problems',
      category: 'Peripherals',
      keywords: ['printer', 'printing', 'print job', 'cant print', "can't print", 'unable to print', 'print spooler', 'toner', 'offline printer', 'print queue', 'stuck print', 'printer offline'],
      diagnosis: [
        'Is the printer online on the network? Print a config/network page from the printer panel and note its IP.',
        'Can the PC reach the printer? `Test-Connection <printer-ip>` and `Test-NetConnection <printer-ip> -Port 9100`.',
        'Check the queue for stuck jobs and spooler state: `Get-Service Spooler`.',
        'Verify the default printer and that "Use Printer Offline" is not checked; confirm the port IP still matches (WSD ports drift).'
      ],
      fixes: [
        'Clear stuck jobs: `Stop-Service Spooler; Remove-Item C:\Windows\System32\spool\PRINTERS\* -Force; Start-Service Spooler`.',
        'Remove and re-add the printer using a Standard TCP/IP port pinned to the printer IP (prevents WSD/IP-drift offline issues).',
        'Update/reinstall the driver from the manufacturer (prefer vendor package over inbox driver).',
        'Reserve the printer IP in DHCP or set a static IP outside the pool.',
        'For shared printers, verify the host PC/server is online and shares accessible.'
      ],
      commands: [
        { label: 'Restart spooler, list printers', code: 'Restart-Service Spooler -Force; Get-Printer | Select-Object Name,PrinterStatus,WorkOffline' },
        { label: 'Test printer connectivity', code: 'Test-NetConnection <PRINTER_IP> -Port 9100' }
      ],
      escalate: 'Escalate to facilities/hardware vendor for consumables or hardware errors (fuser, paper feed) or end-of-life devices.'
    },
    {
      id: 'vpn',
      title: 'VPN connectivity issues',
      category: 'Network',
      keywords: ['vpn', 'vpn disconnect', 'vpn tunnel', 'vpn error', 'globalprotect', 'wireguard', 'openvpn', 'anyconnect', 'pulse secure', 'always-on vpn'],
      diagnosis: [
        'Identify the VPN product and capture the exact error text/screenshot.',
        'Reachability: `Test-NetConnection <vpn-gateway> -Port <port>`; is general internet working?',
        'Auth factors: expired password, MFA desync, expired client certificate, locked account.',
        'Recent changes: firewall rules, gateway cert renewal, client version after OS update.',
        'Client logs: WireGuard - is there a handshake? AnyConnect/OpenVPN - export the log.'
      ],
      fixes: [
        'WireGuard: verify peer public key, endpoint, allowed IPs; toggle the tunnel; regenerate keys only if compromised.',
        'Certificate VPNs: re-enroll/renew the client certificate (auto-enrollment or manual profile reinstall).',
        'Reinstall/upgrade the VPN client to the current version and re-apply the config profile.',
        'Reset network stack if other connectivity is broken: `netsh winsock reset; netsh int ip reset; ipconfig /flushdns` then reboot.',
        'MFA issues: re-enroll the authenticator; verify device time sync (`w32tm /resync`).'
      ],
      commands: [
        { label: 'Gateway reachability', code: 'Test-NetConnection <VPN_GATEWAY_HOST> -Port <PORT>' },
        { label: 'Reset network stack (reboot after)', code: 'netsh winsock reset && netsh int ip reset && ipconfig /flushdns' }
      ],
      escalate: 'Escalate to network/security if the gateway is down, org-wide certs expired, or multiple users report the same failure.'
    },
    {
      id: 'internet-dns',
      title: 'No internet / DNS / general network failure',
      category: 'Network',
      keywords: ['no internet', 'internet not working', 'cant browse', "can't browse", 'dns', 'name resolution', 'website not loading', 'network disconnected', 'no network', 'ethernet', 'limited connectivity', 'unidentified network', 'default gateway'],
      diagnosis: [
        'Establish scope: one device, one user, one office, or everyone? `Test-Connection 8.8.8.8`, then `Resolve-DnsName google.com`, then browse by IP vs by name.',
        'Check `ipconfig /all`: APIPA (169.254.x.x) means DHCP failure; missing default gateway means L3/routing issue.',
        'Isolate DNS: `nslookup google.com 1.1.1.1` vs configured DNS server.',
        'Check switch port/AP health, VLAN assignment, and Wi-Fi signal if wireless.',
        'Proxy: verify WPAD/PAC settings after rebuilds or OS updates.'
      ],
      fixes: [
        'Renew DHCP lease: `ipconfig /release && ipconfig /renew`; `netsh int ip reset` + reboot if the stack is wedged.',
        'Flush DNS: `ipconfig /flushdns`; fix DNS server forwarders or set an approved resolver on the client.',
        'DHCP failures: check scope exhaustion, rogue DHCP (`arp -a` gateway MAC), or switch port VLAN misconfig.',
        'Wi-Fi: forget/rejoin SSID, update wireless driver, check AP health/channel congestion.',
        'Cabled: swap cable/port; open a facilities ticket for bad in-wall runs.'
      ],
      commands: [
        { label: 'Full connectivity test', code: 'ipconfig /all; Test-Connection 8.8.8.8 -Count 4; Resolve-DnsName google.com; nslookup google.com 1.1.1.1' },
        { label: 'Renew lease + flush DNS', code: 'ipconfig /release && ipconfig /renew && ipconfig /flushdns' }
      ],
      escalate: 'Escalate to the network team/ISP if multiple sites or the uplink are affected, or hardware (switch/AP/modem) replacement is needed.'
    },
    {
      id: 'wifi',
      title: 'Wi-Fi connectivity problems',
      category: 'Network',
      keywords: ['wi-fi', 'wifi', 'wireless', 'wlan', 'wi fi keeps dropping', 'weak signal', 'connect to wi-fi', 'ssid'],
      diagnosis: [
        'Signal and association: `netsh wlan show interfaces`.',
        'Does the adapter get an IP on the Wi-Fi network? (`ipconfig`)',
        'Auth failures: wrong passphrase, 802.1X certificate issues, MAC filtering.',
        'Driver state/date: `netsh wlan show drivers`.'
      ],
      fixes: [
        'Forget and rejoin: `netsh wlan delete profile name="<SSID>"` then reconnect.',
        'Update/rollback the wireless driver from the OEM.',
        'Enterprise Wi-Fi: re-enroll the certificate profile; verify the account is not locked.',
        'Disable adapter power saving: Device Manager -> Wi-Fi adapter -> Power Management.',
        'Coverage issues: add/move AP, prefer 5 GHz where signal is strong.'
      ],
      commands: [
        { label: 'Wi-Fi status', code: 'netsh wlan show interfaces; netsh wlan show profiles' },
        { label: 'Reconnect profile', code: 'netsh wlan connect name="<SSID_PROFILE>"' }
      ],
      escalate: 'Escalate for a site survey / additional AP purchase when coverage is genuinely insufficient.'
    },
    {
      id: 'slow-performance',
      title: 'Slow computer / general performance',
      category: 'Performance',
      keywords: ['slow', 'freezing', 'freezes', 'hangs', 'laggy', 'performance', 'takes forever', 'not responding', 'high cpu', 'high memory', 'sluggish', 'boot slow', 'startup slow'],
      diagnosis: [
        'Pattern: slow at boot, in specific apps, or system-wide? Since when, after any update/install?',
        'Task Manager: CPU/Memory/Disk saturation. 100% disk with low throughput usually means a dying HDD or AV scan storm.',
        'Per-process resource use; startup apps; browser tab sprawl.',
        'Hardware baseline: `Get-PhysicalDisk | Select FriendlyName,HealthStatus`; RAM vs workload; thermals/throttling on laptops.'
      ],
      fixes: [
        'Disable unnecessary startup apps and audit scheduled tasks.',
        'Mechanical HDD -> clone to SSD (biggest single win).',
        'RAM upgrade when idle memory pressure is chronically >85%.',
        'Malware scan if usage is unexplained: `Start-MpScan -ScanType FullScan` or Defender Offline.',
        'OS repair: `sfc /scannow` and `DISM /Online /Cleanup-Image /RestoreHealth`.',
        'Clean fans/vents on thermally throttled machines.'
      ],
      commands: [
        { label: 'Disk health', code: 'Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus' },
        { label: 'OS file repair', code: 'sfc /scannow; DISM /Online /Cleanup-Image /RestoreHealth' },
        { label: 'Top CPU consumers', code: 'Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 Name,CPU,@{n="RAM_MB";e={[math]::Round($_.WorkingSet64/1MB,0)}}' }
      ],
      escalate: 'Escalate to hardware refresh (SSD/RAM) via procurement when diagnostics show component aging rather than a software cause.'
    },
    {
      id: 'bsod',
      title: 'Blue screen / unexpected restarts / crashes',
      category: 'Stability',
      keywords: ['blue screen', 'bsod', 'stop code', 'crash', 'unexpected restart', 'randomly restart', 'randomly reboot', 'keeps rebooting', 'keeps restarting', 'reboots randomly', 'kernel', 'critical process died', 'irql', 'unexpected shutdown', 'system crash', 'hard lockup'],
      diagnosis: [
        'Capture the stop code from minidumps (`C:\Windows\Minidump`) - analyze with WinDbg (`!analyze -v`).',
        'Event Viewer: Kernel-Power 41 and BugCheck 1001 events around incident times.',
        'Recent changes: GPU/storage/network driver, Windows update, new hardware, XMP/overclock.',
        'Hardware suspects: RAM (mdsched/MemTest86), disk SMART, PSU/thermals.'
      ],
      fixes: [
        'Driver-caused: roll back or update the offending driver from the OEM; temporarily uninstall third-party AV for testing.',
        'Update BIOS/UEFI + chipset drivers - firmware fixes many BSODs.',
        'Memory test: `mdsched.exe` or overnight MemTest86; reseat/replace failing RAM.',
        'Repair OS: `sfc /scannow`, `DISM /Online /Cleanup-Image /RestoreHealth`.',
        'Failed hardware diagnostics -> replace component, restore from image/backup.'
      ],
      commands: [
        { label: 'Recent crash dumps', code: 'Get-ChildItem C:\Windows\Minidump\*.dmp -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 5 Name,LastWriteTime' },
        { label: 'BugCheck events', code: 'Get-WinEvent -FilterHashtable @{LogName="System"; Id=1001} -MaxEvents 10 -ErrorAction SilentlyContinue | Select-Object TimeCreated,Message' }
      ],
      escalate: 'Escalate to the hardware vendor with dump analysis if memory/storage errors are confirmed, or to engineering for reproducible app-specific crashes.'
    },
    {
      id: 'windows-update',
      title: 'Windows Update failures',
      category: 'OS Maintenance',
      keywords: ['windows update', 'update failed', 'pending update', 'update error', 'cumulative update', 'feature update', 'patch failed', 'kb5', 'reboot required'],
      diagnosis: [
        'Read the exact error code (0x80070xxx etc.) - the code determines the fix path.',
        'Update history: Settings -> Windows Update -> Update history.',
        'Verify free disk space (~20 GB on system volume) and correct date/time.',
        'Corporate-managed updates: check WSUS/Intune policy conflicts, paused updates, or declined KBs.'
      ],
      fixes: [
        'Reset update components: stop wuauserv/bits/cryptsvc, rename SoftwareDistribution and catroot2, restart services, retry.',
        'Run Settings -> Troubleshoot -> Windows Update.',
        'Failed feature update: Installation Assistant or ISO in-place upgrade (keep files & apps).',
        'Install the specific KB manually from the Update Catalog if the service keeps failing.',
        'Patch-managed fleets: verify the device sees the correct policy ring.'
      ],
      commands: [
        { label: 'Reset update components', code: 'net stop wuauserv; net stop bits; net stop cryptsvc; Remove-Item C:\Windows\SoftwareDistribution\Download\* -Recurse -Force -ErrorAction SilentlyContinue; net start wuauserv; net start bits; net start cryptsvc' },
        { label: 'Recent hotfixes', code: 'Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 10 HotFixId,InstalledOn' }
      ],
      escalate: 'Escalate to the patch-management owner if policy-driven or fleet-wide (possible bad KB - pause rollout rings).'
    },
    {
      id: 'outlook-email',
      title: 'Outlook / email client problems',
      category: 'Email',
      keywords: ['outlook', 'email not sending', 'email not receiving', 'cannot send email', "can't send email", '0x800', 'ost', 'pst', 'mail not syncing', 'send/receive', 'outlook crash'],
      diagnosis: [
        'Client or account? Test OWA/webmail - webmail works means client-side.',
        'Quota full? Mailbox rules silently moving/deleting mail? (Full mailboxes block sending.)',
        'Profile/OST health - does a fresh profile sync cleanly?',
        'Stale modern-auth tokens after password/MFA changes (looping credential prompts).',
        'Add-ins: `outlook.exe /safe` - if fine, an add-in (AV, CRM, Adobe) is the culprit.'
      ],
      fixes: [
        'Rebuild the OST: close Outlook, rename the .ost, let it re-sync. Repair .pst with scanpst.exe.',
        'Clear cached Office credentials (Credential Manager) and re-authenticate.',
        'Disable suspect COM add-ins one at a time (File -> Options -> Add-ins).',
        'Repair Office: Settings -> Apps -> Modify -> Quick/Online Repair.',
        'Mail-flow issues to specific domains: check DNS/MX, relay/auth settings.'
      ],
      commands: [
        { label: 'Outlook safe mode', code: 'outlook.exe /safe' },
        { label: 'Locate OST/PST', code: 'Get-ChildItem $env:LOCALAPPDATA\Microsoft\Outlook\*.ost,$env:USERPROFILE\Documents\*.pst -ErrorAction SilentlyContinue | Select-Object FullName,@{n="GB";e={[math]::Round($_.Length/1GB,2)}},LastWriteTime' }
      ],
      escalate: 'Escalate to the email/tenant admin for transport rules, mail flow, Exchange licensing, or compromise indicators.'
    },
    {
      id: 'email-delivery',
      title: 'Email not delivering / quarantine / spam filtering',
      category: 'Email',
      keywords: ['email bounced', 'not delivering', 'quarantine', 'spam filter', 'blocked email', 'mail flow', 'dkim', 'dmarc', 'spf', 'junk folder', 'ndr'],
      diagnosis: [
        'Get the bounce/NDR text - the SMTP 5xx code identifies the rejecting system and reason.',
        'Message trace (M365: EAC -> Mail flow -> Message trace): accepted / quarantined / failed?',
        'Sender domain records: SPF, DKIM, DMARC (`Resolve-DnsName <domain> -Type TXT`).',
        'Recipient-org blocking (blocklists/reputation) vs your own rules (transport rules, safe/unsafe senders).'
      ],
      fixes: [
        'Fix SPF/DKIM/DMARC records to the provider\'s current values.',
        'Release from quarantine and allow-list the sender tenant-wide if legitimate.',
        'Submit false positives to the filter vendor; user education on junk reporting.',
        'LOB relay mail: confirm SMTP auth/connector and outbound IP registration.'
      ],
      commands: [
        { label: 'Check SPF/DKIM/DMARC', code: 'Resolve-DnsName <DOMAIN> -Type TXT; Resolve-DnsName selector1._domainkey.<DOMAIN> -Type TXT -ErrorAction SilentlyContinue' }
      ],
      escalate: 'Escalate to the email admin/tenant owner for connector, gateway filtering, or DNS changes you are not permitted to make.'
    },
    {
      id: 'password-account',
      title: 'Password reset / account lockout / MFA',
      category: 'Identity',
      keywords: ['password', 'locked out', 'account locked', 'reset password', 'mfa', 'authenticator', '2fa', 'two factor', 'forgot password', 'account disabled', 'sign-in blocked'],
      diagnosis: [
        'Verify identity per policy before any reset (manager approval, callback, ID).',
        'Find the lockout source: DC event 4740 (caller machine) or Entra sign-in logs - lockouts are usually one stale device/service with an old password.',
        'MFA: device time drift, replaced phone, re-enrollment needed.',
        'Account expired/disabled by leaver or expiry policy?'
      ],
      fixes: [
        'Unlock after identifying the source; force password change if compromise suspected.',
        'Re-enroll MFA: clear methods, user re-registers via SSPR/security info.',
        'Hunt stale credentials: phones, scan-to-email MFPs, task schedulers, mapped drives, saved credentials.',
        'Hybrid sync issues: `Start-ADSyncSyncCycle -PolicyType Delta`; verify connector health.'
      ],
      commands: [
        { label: 'Lockout source (on DC)', code: 'Get-WinEvent -FilterHashtable @{LogName="Security"; Id=4740} -MaxEvents 20 | ForEach-Object { $_.Message } | Select-String "Account Name|Caller Machine" -Context 0,1' },
        { label: 'Force Entra sync', code: 'Start-ADSyncSyncCycle -PolicyType Delta' }
      ],
      escalate: 'Escalate to security on credential-stuffing patterns, impossible travel, or suspicious sign-ins - preserve logs BEFORE resetting.'
    },
    {
      id: 'login-auth',
      title: 'Cannot log in to Windows / domain auth problems',
      category: 'Identity',
      keywords: ['cannot log in', 'cant log in', 'login failed', 'domain trust', 'no logon servers', 'temporary profile', 'user profile', 'pin not working', 'windows hello'],
      diagnosis: [
        'Exact error: "trusted domain cannot be contacted", temporary profile, bad credentials, or PIN/Hello failure?',
        'DC path & time: `nltest /sc_verify:<domain>`, `w32tm /query /status` (Kerberos breaks with >5min skew).',
        'Domain join state: `Test-ComputerSecureChannel -Verbose`.',
        'Profile corruption: look for profile .bak folders and events 1511/1515.'
      ],
      fixes: [
        'Re-secure channel: `Test-ComputerSecureChannel -Repair -Credential <domain\\admin>` or rejoin domain.',
        'Fix time sync: `w32tm /resync /force`.',
        'Temporary profile: sign out/in; if corrupt, rebuild profile and migrate data (never delete without backup).',
        'Windows Hello: remove/re-register PIN; check TPM (`tpmtool getdeviceinformation`).'
      ],
      commands: [
        { label: 'Trust verification', code: 'nltest /sc_verify:<DOMAIN>; Test-ComputerSecureChannel -Verbose' },
        { label: 'Time sync fix', code: 'w32tm /resync /force; w32tm /query /status' }
      ],
      escalate: 'Escalate to AD/identity team for trust failures, DC replication, or GPO conflicts.'
    },
    {
      id: 'software-install',
      title: 'Software install / access request',
      category: 'Requests',
      keywords: ['install software', 'install application', 'install office', 'install microsoft', 'need software', 'software request', 'installation package', 'deploy app', 'uninstall software', 'request access to', 'reinstall', 'please install', 'can you install'],
      diagnosis: [
        'Is the software approved and licensed? Check the catalog and license pool first.',
        'Admin rights needed? Standard users cannot install - prefer company portal/RMM push over admin assist.',
        'Dependencies: .NET version, VC++ redist, reboot windows, AV exclusions.'
      ],
      fixes: [
        'Deploy via company software portal / Intune / NinjaOne software deployment.',
        'Silent installs where possible: `msiexec /i app.msi /qn /norestart`.',
        'Verify license assignment post-install; record the asset in RMM custom fields/CMDB.',
        'Unapproved requests: route to the owner with security/cost notes - do not install ad-hoc.'
      ],
      commands: [
        { label: 'Silent MSI install with log', code: 'msiexec /i "\\path\app.msi" /qn /norestart /l*v C:\Temp\install.log' }
      ],
      escalate: 'Escalate to procurement/management for new license purchases or software outside the approved catalog.'
    },
    {
      id: 'app-crash',
      title: 'Application crashes / will not open',
      category: 'Stability',
      keywords: ['application crashed', 'app crashed', 'stopped working', 'won\'t open', 'not opening', 'crashes on launch', 'crash', 'exception', 'fatal error', 'access violation', '0xc0000', 'not responding'],
      diagnosis: [
        'Reproduce; capture exact error text and when it started (after which update?).',
        'Event Viewer -> Application log: the faulting module name often identifies the culprit DLL/driver.',
        'Clean user profile / safe mode with networking to rule out profile or add-in corruption.',
        'Dependencies: .NET runtime, VC++ redist, AV/EDR blocking the binary.'
      ],
      fixes: [
        'Update the app; if it broke after an update, roll back and report to the vendor.',
        'Repair/reinstall: vendor repair tool, or uninstall -> reboot -> clean reinstall (clear leftover ProgramData/AppData config if corrupt).',
        'Reinstall .NET Desktop Runtime and VC++ redistributables.',
        'AV exclusion only with security-team approval if logs show blocking.',
        'Capture crashes for the vendor: `procdump -ma -e -w <app.exe> C:\Dumps`.'
      ],
      commands: [
        { label: 'Application errors', code: 'Get-WinEvent -FilterHashtable @{LogName="Application"; Level=2} -MaxEvents 15 | Select-Object TimeCreated,ProviderName,@{n="Msg";e={$_.Message.Substring(0,[Math]::Min(200,$_.Message.Length))}}' }
      ],
      escalate: 'Escalate to the vendor with dumps/logs if reproducible; declare an incident internally if a business-critical app blocks many users.'
    },
    {
      id: 'hardware-failure',
      title: 'Hardware failure (disk, RAM, battery, screen, power)',
      category: 'Hardware',
      keywords: ['hardware', 'hard drive failing', 'clicking', 'beeping', 'ram error', 'memory error', 'battery', 'screen flicker', 'cracked screen', 'broken keyboard', 'won\'t power on', 'no display', 'dead laptop', 'smart status'],
      diagnosis: [
        'Run vendor diagnostics first (Dell supportAssist/F12, HP PC Hardware Diagnostics, Lenovo Diagnostics) - fastest path to a part number.',
        'Disk SMART: `Get-PhysicalDisk | Select FriendlyName,HealthStatus` + CrystalDiskInfo (reallocated/pending sectors).',
        'RAM: mdsched.exe or MemTest86 for intermittent errors.',
        'Power: `powercfg /batteryreport`; Kernel-Power 41 for hard shutdowns.',
        'Record warranty/lease status and asset tag before ordering parts.'
      ],
      fixes: [
        'Back up user data FIRST if storage is failing - this outranks the repair.',
        'Raise vendor warranty/RMA with diagnostic results; request loaner if covered.',
        'Swap in loaner/spare to keep the user working.',
        'Post-repair: restore data/image, verify BitLocker keys escrowed, update asset records.',
        'Out of warranty: cost repair vs refresh and route to procurement approval.'
      ],
      commands: [
        { label: 'Storage health', code: 'Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus,OperationalStatus' },
        { label: 'Battery report', code: 'powercfg /batteryreport /output C:\Temp\battery.html; Invoke-Item C:\Temp\battery.html' }
      ],
      escalate: 'Escalate to procurement/vendor management for RMA, loaners, or refresh approval - hardware faults are not fixable at the desk beyond data protection.'
    },
    {
      id: 'malware-security',
      title: 'Malware / antivirus alert / suspicious activity',
      category: 'Security',
      keywords: ['virus', 'malware', 'ransomware', 'antivirus alert', 'defender alert', 'suspicious', 'phishing', 'infected', 'trojan', 'crypto miner', 'security warning', 'pup', 'potentially unwanted'],
      diagnosis: [
        'Treat as a potentially active incident: isolate the machine (disable NIC / NAC quarantine) before deep analysis.',
        'Identify the detection: AV product, detection name, file path, hash - check the hash in the security console/VirusTotal.',
        'Lateral indicators: unusual logons, new local admins, scheduled tasks, startup entries, odd outbound connections.',
        'Phishing: preserve original message with headers/attachments - never forward attachments between mailboxes.'
      ],
      fixes: [
        'Full scan: Microsoft Defender Offline or bootable MDSC; second-opinion scanner if policy allows.',
        'Confirmed ransomware: DO NOT pay or clean in place - preserve the disk, follow the IR plan, rebuild from known-good image.',
        'Reset credentials for any account used on the machine (assume theft).',
        'Block sender/URL org-wide; report to the filter vendor; user education.',
        'Rebuild instead of clean when rootkits/persistence exist or imaging is faster.'
      ],
      commands: [
        { label: 'Defender status', code: 'Get-MpComputerStatus | Select-Object AMServiceEnabled,AntivirusSignatureLastUpdated,QuickScanEndTime' },
        { label: 'Active connections', code: 'netstat -bano | Select-String ESTABLISHED' }
      ],
      escalate: 'ALWAYS escalate suspected ransomware/active compromise to the security lead immediately - contain first, preserve evidence, notify per contractual/reporting duties.'
    },
    {
      id: 'backup-failure',
      title: 'Backup failure / data recovery request',
      category: 'Backup & Recovery',
      keywords: ['backup failed', 'backup error', 'no backup', 'restore file', 'data loss', 'deleted file', 'accidentally deleted', 'recover data', 'backup job', 'shadow copy', 'restore point'],
      diagnosis: [
        'Backup failures: read the job log - full vs incremental, target, error text (credentials, target full, VSS writer failure, locked files).',
        'Target health: capacity, network path, agent state.',
        'VSS errors: `vssadmin list writers` - stalled writers are the classic cause.',
        'Recovery requests: confirm file, owner, last-known-good point; check OneDrive/SharePoint version history first - it may solve instantly.'
      ],
      fixes: [
        'Fix root cause (credential rotation, target expansion, exclude odd paths) then re-run/repair the job.',
        'Restore to a staging location, verify integrity, then hand over - never restore blindly over live data.',
        'Enable/verify previous versions or cloud file versioning going forward.',
        'Document recurring VSS/agent failures - the backup strategy likely needs adjusting.'
      ],
      commands: [
        { label: 'VSS writers health', code: 'vssadmin list writers' },
        { label: 'Shadow storage', code: 'vssadmin list shadowstorage' }
      ],
      escalate: 'Escalate to the backup admin/vendor for repeated job failures or missing/corrupt restore points - this is a business-continuity risk.'
    },
    {
      id: 'display-dock',
      title: 'Monitor / display / docking station issues',
      category: 'Peripherals',
      keywords: ['monitor', 'display', 'no signal', 'second screen', 'external monitor', 'docking station', 'dock', 'resolution', 'flickering screen', 'hdmi', 'displayport', 'usb-c monitor'],
      diagnosis: [
        'Test monitor and cable independently (different input/cable/source) to split monitor vs PC vs dock.',
        'Device Manager: display adapters / USB controllers error codes (Code 10/43 on docks is common).',
        'Win+P project mode; Settings -> System -> Display -> Detect.',
        'Dock firmware/driver currency - most "no second screen after update" cases fix with firmware + GPU driver updates.'
      ],
      fixes: [
        'Update GPU drivers and dock firmware via vendor tools.',
        'Power-cycle the dock (unplug power + host cable 30s) to clear wedged DP-alt/PD modes.',
        'Use certified cables rated for the resolution/refresh requested.',
        'Check GPU output limits and MST vs DP-alt-mode constraints for multi-monitor desks.',
        'RMA failing monitors/docks under warranty.'
      ],
      commands: [
        { label: 'List display devices', code: 'Get-PnpDevice -Class Monitor -ErrorAction SilentlyContinue | Select-Object FriendlyName,Status' }
      ],
      escalate: 'Escalate to procurement/vendor RMA for dead panels/docks; AV specialist team for meeting-room display setups.'
    },
    {
      id: 'peripherals-audio',
      title: 'Audio / webcam / USB peripheral problems',
      category: 'Peripherals',
      keywords: ['no sound', 'audio', 'microphone not working', 'webcam', 'camera not working', 'usb device not recognized', 'headset', 'speakers'],
      diagnosis: [
        'Device Manager error codes; try another port/cable/device to isolate.',
        'Default device selection in Windows AND in the app (Teams/Zoom keep their own choice).',
        'Privacy blocks: Settings -> Privacy -> Camera/Microphone access for desktop apps.',
        'Driver state; AV/EDR blocking camera.'
      ],
      fixes: [
        'Reinstall/update driver from the OEM (Realtek/Conexant audio, vendor webcam suites).',
        'Restart audio service: `Restart-Service Audiosrv`.',
        'USB not recognized: power-cycle port/hub, disable USB selective suspend, update chipset drivers.',
        'Reset the conferencing app device config if app-specific.',
        'Replace hardware under warranty if it fails self-test.'
      ],
      commands: [
        { label: 'Problem audio/camera devices', code: 'Get-PnpDevice -Class AudioEndpoint,Media,Camera -ErrorAction SilentlyContinue | Select-Object FriendlyName,Status,Problem | Where-Object Status -ne OK' },
        { label: 'Restart audio service', code: 'Restart-Service Audiosrv -Force' }
      ],
      escalate: 'Escalate for hardware replacement; conference-room AV goes to the AV specialist team.'
    },
    {
      id: 'onboarding',
      title: 'New starter / onboarding setup',
      category: 'Requests',
      keywords: ['new starter', 'new hire', 'onboarding', 'new employee', 'new laptop setup', 'day one', 'imaging request', 'provision device'],
      diagnosis: [
        'Ticket must have: start date, role, location, manager, required software list - missing info is the #1 onboarding delay.',
        'Check hardware stock/loaner, license availability, and identity provisioning status.'
      ],
      fixes: [
        'Work the onboarding checklist: asset imaged & enrolled (RMM/Intune), account + MFA enrolled, licenses assigned, mailbox + OneDrive/SharePoint provisioned, group memberships applied.',
        'Install role-standard software via deployment tooling; verify updates current and BitLocker key escrowed.',
        'Prepare desk: peripherals, signature, phone/extension, building access.',
        'Day-one validation: login, email, VPN, LOB apps, printing - close with the checklist attached.'
      ],
      commands: [],
      escalate: 'Escalate to the service desk lead if hardware/licenses are not procured before the start date - flag risk early, not on day one.'
    },
    {
      id: 'offboarding',
      title: 'Leaver / offboarding',
      category: 'Requests',
      keywords: ['leaver', 'offboarding', 'terminated', 'resigned', 'delete account', 'disable account', 'recover laptop', 'last day'],
      diagnosis: [
        'Confirm authorization from HR/manager before disabling anything; confirm cutoff date/time.',
        'Inventory data/assets: mailbox, drives, licensed devices, MFA methods, vault shares, SaaS accounts.'
      ],
      fixes: [
        'At cutoff: sign out all sessions, block sign-in, disable (not delete) account per retention policy, revoke tokens.',
        'Reset shared secrets the user knew (vaults, service accounts, API keys).',
        'Recover assets: preserve data, wipe/re-image, collect peripherals/badges; recycle licenses.',
        'Mailbox delegation/conversion per policy; no forwarding without written approval.',
        'Document everything for audit/compliance.'
      ],
      commands: [],
      escalate: 'Escalate to HR/compliance for retention decisions; same-day full cutoff with legal awareness for high-risk departures.'
    },
    {
      id: 'license-subscription',
      title: 'License / subscription expiry or missing entitlement',
      category: 'Requests',
      keywords: ['license expired', 'subscription expired', 'no license', 'licensing error', 'product key', 'activation', 'beyond license', 'user beyond', 'seat available'],
      diagnosis: [
        'Identify product and exact licensing error - "beyond license", expired subscription, and unassigned seat are different problems.',
        'Check tenant license assignment / vendor portal for availability.',
        'Verify the signed-in identity is the licensed one (multiple identities/tokens cached).'
      ],
      fixes: [
        'Assign/remove the seat for the correct user; sign out/in the client to refresh tokens.',
        'Expired subscriptions: renew via procurement, re-assign; watch grace periods.',
        'Recycle licenses from stale/leaver accounts before purchasing more.',
        'Record license assignments in CMDB so renewals are predictable.'
      ],
      commands: [],
      escalate: 'Escalate to procurement/finance for purchase or renewal approvals; tenant global admin for assignment rights you lack.'
    },
    {
      id: 'remote-access',
      title: 'Remote desktop / remote support session issues',
      category: 'Remote Support',
      keywords: ['remote desktop', 'rdp', 'remote control', 'teamviewer', 'screen connect', 'remote session', 'cant connect remotely', 'remote support', 'remote tool'],
      diagnosis: [
        'Which tool? (RDP, NinjaOne Remote, TeamViewer, AnyDesk, etc.) - each has distinct auth/agent failure modes.',
        'Target reachable? Power state, network, RMM agent service running, UAC prompts blocking unattended access.',
        'Auth: expired credentials, NLA requirement, gateway/relay config.',
        'RDP specifics: licensing/CAL expiry; "identity authentication failed" is usually credentials/CredSSP.'
      ],
      fixes: [
        'RMM agent: verify service running and device online in the console; restart agent or push wake-on-LAN.',
        'RDP: enable on target (System -> Remote settings), verify firewall rule "Remote Desktop", check NLA and cred type.',
        'Re-pair/reinstall remote tools with fresh IDs/tokens when pairing fails.',
        'For unattended access: confirm the device is not sleeping (power settings) and credentials vault entries are current.'
      ],
      commands: [
        { label: 'Check RDP enabled + firewall', code: 'Get-ItemProperty "HKLM:\\System\\CurrentControlSet\\Control\\Terminal Server" -Name fDenyTSConnections; Get-NetFirewallRule -DisplayGroup "Remote Desktop" -ErrorAction SilentlyContinue | Select-Object DisplayName,Enabled' },
        { label: 'RMM agent service', code: 'Get-Service | Where-Object {$_.Name -match "ninja|teamviewer|anydesk"} | Select-Object Name,Status' }
      ],
      escalate: 'Escalate to the remote-tooling owner for tenant-wide relay/gateway failures or licensing problems.'
    },
    {
      id: 'teams-voip',
      title: 'Teams / phone / VoIP problems',
      category: 'Collaboration',
      keywords: ['teams', 'microsoft teams', 'softphone', 'voip', 'no dial tone', 'calls dropping', 'one way audio', 'teams meeting audio', 'conference', 'headset teams'],
      diagnosis: [
        'Scope: one user, one site, or tenant-wide? Check the provider status page (Teams/M365 admin center health).',
        'Network path: QoS/markings, UDP blocked, jitter - `Test-NetConnection sb.msftaccproxy...` is less useful than the Teams admin call quality dashboard.',
        'Client: cache state, version, graphics rendering issues.',
        'Device: PSTN gateway/SIP trunk registration for on-prem telephony.'
      ],
      fixes: [
        'Clear Teams cache: quit Teams, delete `%appdata%\Microsoft\Teams\cache\*` (classic) or reset via `teams.exe /reset`... for new Teams: Settings -> Apps -> Teams -> Reset.',
        'Reinstall/update the Teams client; test web Teams to isolate client vs account.',
        'Sign out/in to refresh tokens and licensing assignment.',
        'VoIP: verify SIP trunk/gateway registration, DNS for UC services, and firewall rules for media ports.',
        'Check Teams admin call quality records for the user\'s network path.'
      ],
      commands: [
        { label: 'Reset new Teams client', code: 'Get-AppxPackage *MSTeams* | Reset-AppxPackage' },
        { label: 'Clear classic Teams cache', code: 'Stop-Process -Name teams -Force -ErrorAction SilentlyContinue; Remove-Item "$env:APPDATA\Microsoft\Teams\cache" -Recurse -Force -ErrorAction SilentlyContinue' }
      ],
      escalate: 'Escalate to the telephony/collab admin for trunk, routing, or tenant-wide Teams incidents.'
    },
    {
      id: 'bitlocker-encryption',
      title: 'BitLocker / encryption recovery',
      category: 'Security',
      keywords: ['bitlocker', 'recovery key', 'reboot required', 'encryption prompt', 'tpm', 'recovery mode', 'blue bitlocker screen'],
      diagnosis: [
        'Is it the BitLocker recovery screen at boot? Note the key ID shown and match it to the escrowed key (Entra ID / AD backup / RMM custom field).',
        'Why now: BIOS/UEFI change, TPM update, Secure Boot state change, or Windows update - all can trip TPM measurements.',
        'Check protection state on other machines: `manage-bde -status`.'
      ],
      fixes: [
        'Provide the correct 48-digit recovery key from escrow after identity verification; NEVER share keys over insecure channels.',
        'After unlock: `Suspend-BitLocker -MountPoint C: -RebootCount 1`, apply the firmware/BIOS change, then resume protection.',
        'If no key exists anywhere: data is unrecoverable - escalate immediately to management for the wipe/replace decision.',
        'Verify escrow completeness fleet-wide afterwards (management portal -> device encryption report).'
      ],
      commands: [
        { label: 'BitLocker status', code: 'manage-bde -status' },
        { label: 'Find recovery key (AD-stored)', code: 'Get-AdComputer -ErrorAction SilentlyContinue; # or in Entra: Devices -> Blade -> Recovery keys' }
      ],
      escalate: 'Escalate to security/management when no recovery key is escrowed - this is a potential data-loss incident.'
    },
    {
      id: 'general-triage',
      title: 'General triage (no specific pattern matched)',
      category: 'General',
      keywords: [],
      fallback: true,
      diagnosis: [
        'Clarify with the requester: what exactly happens, what changed recently, who/what is affected, and exact error text or screenshots.',
        'Establish scope and impact: single user, single device, or service-affecting? Set priority accordingly.',
        'Check RMM for device health: online/offline, disk, memory, pending reboots, recent alerts, last seen.',
        'Search the KB and past tickets for the same symptom/device - recurring issues often have a known fix.'
      ],
      fixes: [
        'Reproduce or gather evidence first (screenshots, event logs, resource usage) before changing anything.',
        'Apply the simplest safe fix first; change one thing at a time and verify.',
        'Document findings and resolution steps on the ticket for future triage.',
        'If stuck, use the AI chat panel with this ticket loaded - it can suggest next diagnostic steps from the gathered evidence.'
      ],
      commands: [
        { label: 'Device snapshot (PowerShell, run as admin)', code: 'Get-ComputerInfo | Select-Object CsName,OsName,OsVersion,OsLastBootUpTime; Get-PSDrive C | Select-Object Free,GZ; Get-Service | Where-Object Status -eq "Stopped" -and StartType -eq "Automatic" | Select-Object Name' }
      ],
      escalate: 'Escalate per your matrix when: impact is service-wide, security is suspected, or the issue exceeds your tier after documented troubleshooting.'
    }
  ];

  const regexCache = new Map();

  /**
   * Build a matcher for a keyword: matches at the start of a word (or after a
   * non-alphanumeric char) and allows the keyword to be a prefix of longer
   * words ("crash" -> "crashes", "0x800" -> "0x8004010F") without matching
   * inside unrelated words ("ost" must not match "almost").
   */
  function keywordRegex(kw) {
    let re = regexCache.get(kw);
    if (!re) {
      const escaped = kw.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      re = new RegExp(`(?<![a-z0-9])${escaped}`);
      regexCache.set(kw, re);
    }
    return re;
  }

  function keywordHits(text, kw) {
    return keywordRegex(kw).test(text);
  }

  /**
   * Score the rules against a ticket.
   * @param {{subject?:string, description?:string, tags?:string|string[], status?:string, priority?:string, severity?:string}} ticket
   * @returns {Array<{rule:object, score:number, matched:string[], confidence:string}>} ranked matches
   */
  function analyzeTicket(ticket) {
    const tags = Array.isArray(ticket.tags) ? ticket.tags.join(' ') : (ticket.tags || '');
    const subject = String(ticket.subject || '').toLowerCase();
    const body = String(ticket.description || '').toLowerCase();
    const meta = `${tags} ${ticket.priority || ''} ${ticket.severity || ''}`.toLowerCase();

    const scored = [];
    for (const rule of RULES) {
      if (rule.fallback) continue;
      let score = 0;
      const matched = [];
      for (const kw of rule.keywords) {
        const k = kw.toLowerCase();
        let hits = 0;
        if (keywordHits(subject, k)) hits += 2; // subject matches weigh double
        if (keywordHits(body, k)) hits += 1;
        if (keywordHits(meta, k)) hits += 1;
        if (hits > 0) { score += hits; matched.push(kw); }
      }
      if (score > 0) {
        scored.push({ rule, score, matched, confidence: confidenceFor(score) });
      }
    }
    scored.sort((a, b) => b.score - a.score);
    const top = scored.slice(0, 3);
    if (top.length === 0) {
      const fallback = RULES.find((r) => r.fallback);
      top.push({ rule: fallback, score: 0, matched: [], confidence: 'low' });
    }
    return top;
  }

  function confidenceFor(score) {
    if (score >= 4) return 'high';
    if (score >= 2) return 'medium';
    return 'low';
  }

  /** Build a compact text briefing of the matches, for the LLM system prompt. */
  function guidanceToText(matches) {
    return matches.map((m, i) => {
      const r = m.rule;
      const lines = [
        `### Guidance match ${i + 1}: ${r.title} (category: ${r.category}, confidence: ${m.confidence})`,
        m.matched.length ? `Matched terms: ${m.matched.join(', ')}` : 'No specific keywords matched - generic triage path.',
        'Diagnosis:',
        ...r.diagnosis.map((s) => `- ${s}`),
        'Rectification steps:',
        ...r.fixes.map((s) => `- ${s}`)
      ];
      if (r.commands && r.commands.length) {
        lines.push('Useful commands:', ...r.commands.map((c) => `- ${c.label}: ${c.code}`));
      }
      if (r.escalate) lines.push(`Escalation: ${r.escalate}`);
      return lines.join('\n');
    }).join('\n\n');
  }

  const api = { RULES, analyzeTicket, guidanceToText, confidenceFor };
  root.TriageRules = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
'@

$files['src/renderer/renderer.js'] = @'
/**
 * Renderer logic: ticket queue, ticket detail, built-in rectification guidance,
 * and the streaming AI chat panel. All I/O goes through window.api (preload).
 */
'use strict';

/* ============================== State ============================== */

const state = {
  settings: null,
  boards: [],
  tickets: [],
  nextCursorId: null,
  selectedTicketId: null,
  currentTicket: null,      // enriched: description + comments
  guidanceMatches: [],
  chat: {
    history: [],            // {role, content} user/assistant turns
    streaming: false,
    requestId: null
  }
};

const $ = (id) => document.getElementById(id);

const els = {};
function cacheEls() {
  [
    'pill-ninja', 'pill-llm', 'btn-settings',
    'sel-board', 'txt-search', 'btn-refresh', 'sel-pagesize', 'queue-status',
    'ticket-list', 'ticket-count',
    'tab-btn-detail', 'tab-btn-guidance', 'tab-detail', 'tab-guidance',
    'chat-messages', 'chat-context-chip', 'chat-input', 'btn-send', 'btn-stop',
    'settings-overlay', 'btn-settings-close',
    'set-instance', 'set-baseurl', 'set-baseurl-row', 'set-clientid', 'set-clientsecret', 'set-scopes',
    'btn-test-ninja', 'ninja-test-result',
    'set-llm-provider', 'set-llm-url', 'set-llm-model', 'btn-refresh-models', 'set-llm-temp',
    'btn-test-llm', 'llm-test-result', 'btn-save-settings',
    'toast'
  ].forEach((id) => { els[id] = $(id); });
}

/* ============================== Helpers ============================== */

function esc(s) {
  return String(s ?? '')
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
}

let toastTimer = null;
function toast(msg, kind = '', ms = 3500) {
  const t = els['toast'];
  t.textContent = msg;
  t.className = `toast ${kind ? `toast-${kind}` : ''}`;
  t.style.display = 'block';
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { t.style.display = 'none'; }, ms);
}

function fmtTime(ms) {
  if (!ms) return '';
  try {
    const d = new Date(ms);
    return d.toLocaleString(undefined, { year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' });
  } catch { return ''; }
}

function timeAgo(ms) {
  if (!ms) return '';
  const diff = Date.now() - ms;
  const mins = Math.round(diff / 60000);
  if (mins < 1) return 'just now';
  if (mins < 60) return `${mins}m ago`;
  const hrs = Math.round(mins / 60);
  if (hrs < 24) return `${hrs}h ago`;
  const days = Math.round(hrs / 24);
  return `${days}d ago`;
}

/** Tiny markdown subset renderer for LLM output (headings, bold, italic,
 *  inline code, fenced code, lists, links). Input is escaped first. */
function renderMarkdown(src) {
  let text = esc(src);

  // Fenced code blocks
  const blocks = [];
  text = text.replace(/```(?:[a-zA-Z0-9_-]*)?\n?([\s\S]*?)```/g, (_m, code) => {
    blocks.push(code.replace(/\n$/, ''));
    return `\u0000BLOCK${blocks.length - 1}\u0000`;
  });

  const inline = (s) => s
    .replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/(^|[^*])\*([^*\n]+)\*/g, '$1<em>$2</em>')
    .replace(/\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)/g, '<a href="$2" target="_blank" rel="noopener">$1</a>');

  const lines = text.split('\n');
  const out = [];
  let listType = null;   // 'ul' | 'ol'
  let para = [];

  const flushPara = () => {
    if (para.length) {
      out.push(`<p>${inline(para.join('<br>'))}</p>`);
      para = [];
    }
  };
  const flushList = () => {
    if (listType) { out.push(`</${listType}>`); listType = null; }
  };

  for (const raw of lines) {
    const line = raw;
    const blockMatch = line.match(/^\u0000BLOCK(\d+)\u0000$/);
    if (blockMatch) {
      flushPara(); flushList();
      out.push(`<pre><code>${blocks[Number(blockMatch[1])]}</code></pre>`);
      continue;
    }
    const heading = line.match(/^(#{1,4})\s+(.*)$/);
    if (heading) {
      flushPara(); flushList();
      const level = Math.min(heading[1].length + 2, 5);
      out.push(`<h${level}>${inline(heading[2])}</h${level}>`);
      continue;
    }
    const ul = line.match(/^\s*[-**]\s+(.*)$/);
    const ol = line.match(/^\s*\d+[.)]\s+(.*)$/);
    if (ul || ol) {
      flushPara();
      const want = ul ? 'ul' : 'ol';
      if (listType !== want) { flushList(); out.push(`<${want}>`); listType = want; }
      out.push(`<li>${inline((ul || ol)[1])}</li>`);
      continue;
    }
    if (line.trim() === '') { flushPara(); flushList(); continue; }
    flushList();
    para.push(line);
  }
  flushPara(); flushList();
  return out.join('\n');
}

/* ============================== Status pills ============================== */

function setPill(el, text, kind) {
  el.textContent = text;
  el.className = `pill ${kind ? `pill-${kind}` : 'pill-neutral'}`;
}

function updateNinjaPill(text, kind) { setPill(els['pill-ninja'], `NinjaOne: ${text}`, kind); }
function updateLlmPill(text, kind) { setPill(els['pill-llm'], `LLM: ${text}`, kind); }

/* ============================== Settings ============================== */

async function loadSettings() {
  state.settings = await window.api.getSettings();
  const n = state.settings.ninja;
  const l = state.settings.llm;

  els['set-instance'].value = n.instance || 'us';
  toggleBaseUrlRow();
  els['set-baseurl'].value = n.baseUrl || '';
  els['set-clientid'].value = n.clientId || '';
  els['set-clientsecret'].value = n.clientSecret || '';
  els['set-scopes'].value = n.scopes || 'monitoring';

  els['set-llm-provider'].value = l.provider || 'ollama';
  els['set-llm-url'].value = l.baseUrl || '';
  els['set-llm-temp'].value = l.temperature ?? 0.4;
  if (l.model) {
    els['set-llm-model'].innerHTML = `<option value="${esc(l.model)}" selected>${esc(l.model)}</option>`;
  }

  els['sel-pagesize'].value = String(n.pageSize || 50);
}

function toggleBaseUrlRow() {
  els['set-baseurl-row'].style.display = els['set-instance'].value === 'custom' ? '' : 'none';
}

function collectSettingsFromForm() {
  const s = JSON.parse(JSON.stringify(state.settings));
  s.ninja.instance = els['set-instance'].value;
  s.ninja.baseUrl = els['set-baseurl'].value.trim();
  s.ninja.clientId = els['set-clientid'].value.trim();
  s.ninja.clientSecret = els['set-clientsecret'].value.trim();
  s.ninja.scopes = els['set-scopes'].value.trim() || 'monitoring';
  s.llm.provider = els['set-llm-provider'].value;
  s.llm.baseUrl = els['set-llm-url'].value.trim();
  s.llm.model = els['set-llm-model'].value;
  s.llm.temperature = Number(els['set-llm-temp'].value);
  return s;
}

async function saveSettingsFromForm() {
  const candidate = collectSettingsFromForm();
  // Keep board/pageSize from live state (they're managed in the toolbar).
  candidate.ninja.boardId = state.settings.ninja.boardId;
  candidate.ninja.pageSize = state.settings.ninja.pageSize;
  const saved = await window.api.saveSettings(candidate);
  state.settings = saved;
  toast('Settings saved', 'ok');
  closeSettings();
  await afterSettingsChange();
}

function openSettings() {
  els['settings-overlay'].style.display = 'flex';
  els['ninja-test-result'].textContent = '';
  els['llm-test-result'].textContent = '';
}
function closeSettings() {
  els['settings-overlay'].style.display = 'none';
}

async function afterSettingsChange() {
  // Re-establish NinjaOne connection.
  const n = state.settings.ninja;
  if (n.clientId && n.clientSecret) {
    updateNinjaPill('connecting...', 'busy');
    await connectNinja();
  } else {
    updateNinjaPill('not configured', '');
    state.boards = [];
    renderBoardSelect();
  }
  // Re-check LLM.
  const l = state.settings.llm;
  if (l.baseUrl) {
    updateLlmPill('checking...', 'busy');
    await refreshModels(true);
  } else {
    updateLlmPill('not configured', '');
  }
}

/* ============================== NinjaOne: boards & tickets ============================== */

async function connectNinja() {
  const res = await window.api.ninjaTest();
  if (!res.ok) {
    updateNinjaPill('connection failed', 'err');
    els['queue-status'].textContent = res.error;
    return false;
  }
  updateNinjaPill(`connected - ${res.boards} boards`, 'ok');
  const boardsRes = await window.api.ninjaBoards();
  if (!boardsRes.ok) {
    updateNinjaPill('boards failed to load', 'err');
    toast(`Could not load boards: ${boardsRes.error}`, 'err', 6000);
    return false;
  }
  state.boards = boardsRes.boards;
  renderBoardSelect();
  return true;
}

function renderBoardSelect() {
  const sel = els['sel-board'];
  const current = state.settings.ninja.boardId || '';
  sel.innerHTML = '<option value="">- select a board (queue) -</option>' +
    state.boards.map((b) => `<option value="${esc(b.id)}">${esc(b.name)}${b.ticketCount != null ? ` (${b.ticketCount})` : ''}</option>`).join('');
  if (current && state.boards.some((b) => b.id === current)) sel.value = current;
}

async function onBoardChanged() {
  const boardId = els['sel-board'].value;
  state.settings.ninja.boardId = boardId;
  await window.api.saveSettings(state.settings);
  state.nextCursorId = null;
  if (boardId) await loadTickets({ reset: true });
}

async function loadTickets({ reset = false, append = false } = {}) {
  const boardId = els['sel-board'].value;
  if (!boardId) {
    toast('Select a board (queue) first.', '');
    return;
  }
  const pageSize = Number(els['sel-pagesize'].value) || 50;
  state.settings.ninja.pageSize = pageSize;

  els['btn-refresh'].disabled = true;
  els['queue-status'].textContent = 'Loading...';
  const res = await window.api.ninjaTickets({
    boardId,
    pageSize,
    searchCriteria: els['txt-search'].value,
    lastCursorId: append ? state.nextCursorId : null
  });
  els['btn-refresh'].disabled = false;

  if (!res.ok) {
    els['queue-status'].textContent = 'Error';
    toast(res.error, 'err', 7000);
    return;
  }

  if (reset || !append) state.tickets = [];
  state.tickets = state.tickets.concat(res.tickets);
  state.nextCursorId = res.nextCursorId || null;
  els['queue-status'].textContent = `${state.tickets.length} ticket${state.tickets.length === 1 ? '' : 's'}`;
  renderTicketList();
}

function ticketTagHtml(t) {
  const parts = [];
  if (t.status) parts.push(`<span class="tag tag-status">${esc(t.status)}</span>`);
  if (t.priority && t.priority !== 'NONE') parts.push(`<span class="tag tag-prio-${esc(t.priority)}">${esc(t.priority)}</span>`);
  if (t.severity && t.severity !== 'NONE') parts.push(`<span class="tag tag-sev-${esc(t.severity)}">${esc(t.severity)}</span>`);
  if (t.type) parts.push(`<span class="tag">${esc(t.type)}</span>`);
  return parts.join('');
}

function renderTicketList() {
  const list = els['ticket-list'];
  els['ticket-count'].textContent = state.tickets.length ? String(state.tickets.length) : '';
  if (!state.tickets.length) {
    list.innerHTML = '<div class="empty-state"><p>No tickets returned for this board/filter.</p></div>';
    return;
  }
  const rows = state.tickets.map((t) => `
    <div class="ticket-row ${String(t.id) === String(state.selectedTicketId) ? 'selected' : ''}" data-id="${esc(t.id)}" role="option" tabindex="0">
      <div class="ticket-row-top">
        <span class="ticket-id">#${esc(t.id)}</span>
        <span class="ticket-subject" title="${esc(t.subject)}">${esc(t.subject) || '(no subject)'}</span>
      </div>
      <div class="ticket-row-bottom">
        ${ticketTagHtml(t)}
        ${t.device ? `<span class="ticket-device" title="${esc(t.device)}">&#128421; ${esc(t.device)}</span>` : ''}
        <span class="ticket-time" title="${esc(fmtTime(t.createTime))}">${esc(timeAgo(t.createTime))}</span>
      </div>
    </div>`);
  rows.push(state.nextCursorId
    ? '<div class="empty-state" style="padding:12px"><button id="btn-load-more" class="btn" style="align-self:center">Load more...</button></div>'
    : '');
  list.innerHTML = rows.join('');

  list.querySelectorAll('.ticket-row').forEach((row) => {
    row.addEventListener('click', () => selectTicket(row.dataset.id));
    row.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); selectTicket(row.dataset.id); } });
  });
  const more = $('btn-load-more');
  if (more) more.addEventListener('click', () => loadTickets({ append: true }));
}

/* ============================== Ticket detail ============================== */

async function selectTicket(id) {
  state.selectedTicketId = String(id);
  renderTicketList();
  switchTab('detail');

  els['tab-detail'].innerHTML = '<div class="empty-state"><p>Loading ticket...</p></div>';
  els['tab-guidance'].innerHTML = '<div class="empty-state"><p>Matching guidance...</p></div>';

  const res = await window.api.ninjaTicket(id);
  if (!res.ok) {
    els['tab-detail'].innerHTML = `<div class="empty-state"><p>Could not load ticket #${esc(id)}.</p><p class="hint">${esc(res.error)}</p></div>`;
    state.currentTicket = null;
    return;
  }
  state.currentTicket = res.ticket;
  renderTicketDetail(res.ticket);

  // Built-in guidance (no LLM needed).
  state.guidanceMatches = window.TriageRules.analyzeTicket({
    subject: res.ticket.subject,
    description: res.ticket.description,
    tags: res.ticket.tags,
    priority: res.ticket.priority,
    severity: res.ticket.severity
  });
  renderGuidance(state.guidanceMatches);

  // Chat context chip.
  els['chat-context-chip'].textContent = `ticket #${res.ticket.id}`;
  els['chat-context-chip'].title = `${res.ticket.subject}`;
}

function renderTicketDetail(t) {
  const comments = (t.comments || []).map((c) => `
    <div class="comment">
      <div class="comment-head">
        <span>${esc(c.authorType || 'entry')}</span>
        <span>${esc(fmtTime(c.createTime))}</span>
        ${c.system ? '<span>system</span>' : ''}
      </div>
      <div class="comment-body">${esc(c.body).slice(0, 4000)}</div>
    </div>`).join('');

  els['tab-detail'].innerHTML = `
    <div class="detail-title">${esc(t.subject)}</div>
    <div class="detail-meta">
      <span class="tag tag-status">${esc(t.status.displayName || t.status.name || '-')}</span>
      ${t.priority ? `<span class="tag tag-prio-${esc(t.priority)}">${esc(t.priority)}</span>` : ''}
      ${t.severity ? `<span class="tag tag-sev-${esc(t.severity)}">${esc(t.severity)}</span>` : ''}
      ${t.type ? `<span class="tag">${esc(t.type)}</span>` : ''}
      ${t.source ? `<span class="tag">via ${esc(t.source)}</span>` : ''}
      ${(t.tags || []).map((tag) => `<span class="tag">${esc(tag)}</span>`).join('')}
    </div>
    <div class="detail-section">
      <h3>Details</h3>
      <div class="kv-grid">
        <span class="k">Ticket ID</span><span>#${esc(t.id)}</span>
        <span class="k">Created</span><span>${esc(fmtTime(t.createTime)) || '-'}</span>
        <span class="k">Device (nodeId)</span><span>${esc(t.nodeId ?? '-')}</span>
        <span class="k">Client (clientId)</span><span>${esc(t.clientId ?? '-')}</span>
        <span class="k">Location</span><span>${esc(t.locationId ?? '-')}</span>
      </div>
    </div>
    <div class="detail-section">
      <h3>Description</h3>
      <div class="detail-body">${esc(t.description || '(no description captured)')}</div>
    </div>
    ${comments ? `<div class="detail-section"><h3>Comments (${(t.comments || []).length})</h3>${comments}</div>` : ''}
    <div class="detail-section">
      <button id="btn-ask-ai" class="btn btn-primary">&#129302; Ask the AI assistant about this ticket</button>
    </div>`;

  $('btn-ask-ai').addEventListener('click', () => {
    els['chat-input'].focus();
    els['chat-input'].value = `Give me a triage plan for this ticket: most likely causes and the first diagnostic steps.`;
  });
}

/* ============================== Guidance pane ============================== */

function renderGuidance(matches) {
  if (!matches || !matches.length) {
    els['tab-guidance'].innerHTML = '<div class="empty-state"><p>No guidance available.</p></div>';
    return;
  }
  const html = matches.map((m, idx) => {
    const r = m.rule;
    const diag = r.diagnosis.map((s) => `<li>${inlineCode(s)}</li>`).join('');
    const fixes = r.fixes.map((s) => `<li>${inlineCode(s)}</li>`).join('');
    const cmds = (r.commands || []).map((c, ci) => `
      <div class="cmd-row">
        <div style="flex:1;min-width:0">
          <div class="cmd-label">${esc(c.label)}</div>
          <pre class="cmd-code" id="cmd-${r.id}-${ci}">${esc(c.code)}</pre>
        </div>
        <button class="btn" data-copy="cmd-${r.id}-${ci}">Copy</button>
      </div>`).join('');
    return `
    <div class="guidance-match">
      <div class="guidance-match-header" data-toggle="gm-${idx}">
        <span class="grow">
          <span class="guidance-match-title">${esc(r.title)}</span><br>
          <span class="guidance-match-cat">${esc(r.category)} - match score ${m.score}</span>
        </span>
        <span class="conf-badge conf-${m.confidence}">${m.confidence}</span>
      </div>
      <div class="guidance-body" id="gm-${idx}" ${idx === 0 ? '' : 'style="display:none"'}>
        ${m.matched.length ? `<div class="matched-terms">Matched terms: ${esc(m.matched.join(', '))}</div>` : ''}
        <div><h4>Diagnose</h4><ol>${diag}</ol></div>
        <div><h4>Rectify</h4><ol>${fixes}</ol></div>
        ${cmds ? `<div><h4>Commands</h4><div class="cmd-block">${cmds}</div></div>` : ''}
        ${r.escalate ? `<div class="escalate"><b>Escalation:</b> ${esc(r.escalate)}</div>` : ''}
      </div>
    </div>`;
  }).join('');

  els['tab-guidance'].innerHTML = html;

  els['tab-guidance'].querySelectorAll('[data-toggle]').forEach((h) => {
    h.addEventListener('click', () => {
      const body = $(h.dataset.toggle);
      body.style.display = body.style.display === 'none' ? '' : 'none';
    });
  });
  els['tab-guidance'].querySelectorAll('[data-copy]').forEach((btn) => {
    btn.addEventListener('click', async (e) => {
      e.stopPropagation();
      const target = $(btn.dataset.copy);
      try {
        await navigator.clipboard.writeText(target.textContent);
        btn.textContent = 'Copied!';
        setTimeout(() => { btn.textContent = 'Copy'; }, 1500);
      } catch {
        toast('Clipboard unavailable', 'err');
      }
    });
  });
}

/** Escape then wrap `backtick` spans in <code>. */
function inlineCode(s) {
  return esc(s).replace(/`([^`]+)`/g, '<code>$1</code>');
}

/* ============================== Tabs ============================== */

function switchTab(which) {
  const detail = which === 'detail';
  els['tab-btn-detail'].classList.toggle('active', detail);
  els['tab-btn-guidance'].classList.toggle('active', !detail);
  els['tab-detail'].classList.toggle('active', detail);
  els['tab-guidance'].classList.toggle('active', !detail);
}

/* ============================== Chat ============================== */

function buildSystemPrompt() {
  const t = state.currentTicket;
  const parts = [
    'You are an expert IT service desk technician embedded in a ticket-triage tool. '
    + 'You help the technician diagnose and rectify the ticket currently loaded in the app. '
    + 'Be concise and actionable. Prefer numbered steps and concrete PowerShell/CLI commands when they help. '
    + 'If critical information is missing (exact error text, scope, recent changes), ask for it instead of guessing. '
    + 'Flag anything that looks like a security incident (ransomware, phishing, data exfiltration) for immediate escalation.',
  ];

  if (t) {
    const desc = String(t.description || '(no description)').slice(0, 3500);
    const comments = (t.comments || []).slice(-3)
      .map((c) => `[${c.authorType || 'note'} @ ${fmtTime(c.createTime)}] ${String(c.body || '').slice(0, 800)}`)
      .join('\n');
    parts.push(
      '=== CURRENT TICKET ===',
      `ID: #${t.id}`,
      `Subject: ${t.subject}`,
      `Status: ${t.status.displayName || t.status.name || 'unknown'} | Type: ${t.type || '?'} | Priority: ${t.priority || '?'} | Severity: ${t.severity || '?'}`,
      `Tags: ${(t.tags || []).join(', ') || 'none'}`,
      `Device nodeId: ${t.nodeId ?? 'unknown'} | Client clientId: ${t.clientId ?? 'unknown'}`,
      `Created: ${fmtTime(t.createTime) || 'unknown'}`,
      'Description:', desc,
      comments ? `Recent comments:\n${comments}` : ''
    );
  } else {
    parts.push('No ticket is currently selected. The technician may ask general questions; answer them, and suggest they select a ticket for context-aware triage.');
  }

  if (state.guidanceMatches && state.guidanceMatches.length) {
    const g = window.TriageRules.guidanceToText(state.guidanceMatches).slice(0, 4000);
    parts.push('=== BUILT-IN TRIAGE GUIDANCE (knowledge-base matches for this ticket) ===', g,
      'Use this guidance as a starting point, adapt it to the specifics of the ticket, and go beyond it where the evidence points elsewhere.');
  }

  return parts.filter(Boolean).join('\n\n');
}

function appendMessage(role, contentHtml, rawText) {
  const wrap = document.createElement('div');
  wrap.className = `msg msg-${role}`;
  const roleLabel = role === 'user' ? 'You' : role === 'assistant' ? 'AI assistant' : 'Error';
  wrap.innerHTML = `<div class="msg-role">${roleLabel}</div><div class="msg-content">${contentHtml}</div>`;
  els['chat-messages'].appendChild(wrap);
  els['chat-messages'].scrollTop = els['chat-messages'].scrollHeight;
  return wrap.querySelector('.msg-content');
}

function setStreaming(ui, on) {
  state.chat.streaming = on;
  els['btn-send'].style.display = on ? 'none' : '';
  els['btn-stop'].style.display = on ? '' : 'none';
  els['chat-input'].disabled = on;
}

async function sendChat(overrideText) {
  const input = els['chat-input'];
  const text = (overrideText ?? input.value).trim();
  if (!text || state.chat.streaming) return;
  input.value = '';

  appendMessage('user', esc(text).replace(/\n/g, '<br>'));
  state.chat.history.push({ role: 'user', content: text });

  const assistantEl = appendMessage('assistant', '<span class="typing-cursor"></span>');
  setStreaming(true, true);

  const messages = [
    { role: 'system', content: buildSystemPrompt() },
    ...state.chat.history.slice(-12) // keep last turns; system prompt is rebuilt fresh each time
  ];

  const res = await window.api.llmChat({ messages });
  if (!res.ok) {
    assistantEl.outerHTML = '';
    appendMessage('error', esc(res.error || 'Failed to start chat request.'));
    state.chat.history.pop();
    setStreaming(false, false);
    return;
  }
  state.chat.requestId = res.requestId;

  // Stream handling is registered once in initChatListeners; this promise resolves on done.
  state.chat.pendingEl = assistantEl;
  state.chat.pendingText = '';
}

function initChatListeners() {
  window.api.onChatDelta(({ requestId, text }) => {
    if (requestId !== state.chat.requestId || !state.chat.pendingEl) return;
    state.chat.pendingText += text;
    state.chat.pendingEl.innerHTML = renderMarkdown(state.chat.pendingText) + '<span class="typing-cursor"></span>';
    els['chat-messages'].scrollTop = els['chat-messages'].scrollHeight;
  });

  window.api.onChatDone(({ requestId, text, aborted }) => {
    if (requestId !== state.chat.requestId) return;
    if (state.chat.pendingEl) {
      const finalText = text || state.chat.pendingText || '(no response)';
      state.chat.pendingEl.innerHTML = renderMarkdown(finalText) + (aborted ? '<br><em style="color:var(--text-dim)">(stopped)</em>' : '');
      state.chat.history.push({ role: 'assistant', content: finalText });
      state.chat.pendingEl = null;
      state.chat.pendingText = '';
    }
    state.chat.requestId = null;
    setStreaming(false, false);
    els['chat-messages'].scrollTop = els['chat-messages'].scrollHeight;
  });

  window.api.onChatError(({ requestId, error }) => {
    if (requestId !== state.chat.requestId) return;
    if (state.chat.pendingEl) {
      state.chat.pendingEl.parentElement.remove();
      state.chat.pendingEl = null;
    }
    if (state.chat.history.length && state.chat.history[state.chat.history.length - 1].role === 'user') {
      state.chat.history.pop();
    }
    appendMessage('error', esc(error));
    state.chat.requestId = null;
    setStreaming(false, false);
  });
}

function stopChat() {
  if (state.chat.requestId) window.api.llmStop(state.chat.requestId);
}

const QUICK_PROMPTS = {
  analyze: 'Analyze this ticket: what are the most likely root causes, and what are the first diagnostic steps I should take? Rank them by likelihood.',
  steps: 'Based on the ticket and the built-in guidance, give me the next 5 concrete actions in order, with the exact commands where applicable.',
  reply: 'Draft a short, friendly reply to the ticket requester: acknowledge the issue, state what we are doing, and what we need from them (if anything). Keep it under 120 words.'
};

/* ============================== LLM models ============================== */

async function refreshModels(silent = false) {
  const sel = els['set-llm-model'];
  const prev = sel.value || state.settings.llm.model || '';
  if (!silent) sel.innerHTML = '<option value="">Loading...</option>';
  const res = await window.api.llmModels();
  if (!res.ok) {
    sel.innerHTML = `<option value="">(unavailable)</option>`;
    if (prev) sel.innerHTML = `<option value="${esc(prev)}" selected>${esc(prev)}</option>`;
    updateLlmPill('unreachable', 'err');
    if (!silent) toast(res.error, 'err', 6000);
    return;
  }
  const models = res.models || [];
  sel.innerHTML = models.length
    ? models.map((m) => `<option value="${esc(m.id)}">${esc(m.id)}</option>`).join('')
    : '<option value="">(server returned no models)</option>';
  if (prev && models.some((m) => m.id === prev)) sel.value = prev;
  const label = sel.value ? `${sel.value}` : 'no model';
  updateLlmPill(`${label} - ${models.length} models`, models.length ? 'ok' : '');
}

/* ============================== Wire-up ============================== */

function bindEvents() {
  // Toolbar
  els['sel-board'].addEventListener('change', onBoardChanged);
  els['btn-refresh'].addEventListener('click', () => loadTickets({ reset: true }));
  els['txt-search'].addEventListener('keydown', (e) => { if (e.key === 'Enter') loadTickets({ reset: true }); });
  els['sel-pagesize'].addEventListener('change', () => loadTickets({ reset: true }));

  // Tabs
  els['tab-btn-detail'].addEventListener('click', () => switchTab('detail'));
  els['tab-btn-guidance'].addEventListener('click', () => switchTab('guidance'));

  // Chat
  els['btn-send'].addEventListener('click', () => sendChat());
  els['btn-stop'].addEventListener('click', stopChat);
  els['chat-input'].addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); sendChat(); }
  });
  document.querySelectorAll('[data-action]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const action = btn.dataset.action;
      if (action === 'clear') {
        state.chat.history = [];
        els['chat-messages'].innerHTML = '<div class="chat-welcome"><p><b>Chat cleared.</b></p><p>Select a ticket and ask away - the ticket and built-in guidance are attached to every request automatically.</p></div>';
        return;
      }
      if (!state.currentTicket && action !== 'analyze') {
        toast('Select a ticket first so the AI has context.', '');
      }
      sendChat(QUICK_PROMPTS[action]);
    });
  });

  // Settings modal
  els['btn-settings'].addEventListener('click', openSettings);
  els['btn-settings-close'].addEventListener('click', closeSettings);
  els['settings-overlay'].addEventListener('click', (e) => { if (e.target === els['settings-overlay']) closeSettings(); });
  els['set-instance'].addEventListener('change', toggleBaseUrlRow);
  els['btn-save-settings'].addEventListener('click', saveSettingsFromForm);

  els['btn-test-ninja'].addEventListener('click', async () => {
    const out = els['ninja-test-result'];
    out.className = 'test-result';
    out.textContent = 'Testing...';
    // Temporarily apply form values so the test uses what is on screen.
    const candidate = collectSettingsFromForm();
    candidate.ninja.boardId = state.settings.ninja.boardId;
    candidate.ninja.pageSize = state.settings.ninja.pageSize;
    await window.api.saveSettings(candidate);
    state.settings = candidate;
    const res = await window.api.ninjaTest();
    if (res.ok) {
      out.className = 'test-result ok';
      out.textContent = `OK: Connected - ${res.boards} board(s) visible`;
    } else {
      out.className = 'test-result err';
      out.textContent = `ERROR: ${res.error}`;
    }
  });

  els['btn-test-llm'].addEventListener('click', async () => {
    const out = els['llm-test-result'];
    out.className = 'test-result';
    out.textContent = 'Testing...';
    const candidate = collectSettingsFromForm();
    candidate.ninja.boardId = state.settings.ninja.boardId;
    candidate.ninja.pageSize = state.settings.ninja.pageSize;
    await window.api.saveSettings(candidate);
    state.settings = candidate;
    const res = await window.api.llmTest();
    if (res.ok) {
      out.className = 'test-result ok';
      out.textContent = `OK: Reachable - ${res.count} model(s): ${res.models.slice(0, 4).join(', ')}${res.count > 4 ? '...' : ''}`;
      refreshModels(true);
    } else {
      out.className = 'test-result err';
      out.textContent = `ERROR: ${res.error}`;
    }
  });

  els['btn-refresh-models'].addEventListener('click', async () => {
    const candidate = collectSettingsFromForm();
    candidate.ninja.boardId = state.settings.ninja.boardId;
    candidate.ninja.pageSize = state.settings.ninja.pageSize;
    await window.api.saveSettings(candidate);
    state.settings = candidate;
    await refreshModels(false);
  });

  // Keyboard: Esc closes settings
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && els['settings-overlay'].style.display !== 'none') closeSettings();
  });
}

async function init() {
  cacheEls();
  bindEvents();
  initChatListeners();
  await loadSettings();

  const n = state.settings.ninja;
  if (n.clientId && n.clientSecret) {
    updateNinjaPill('connecting...', 'busy');
    const ok = await connectNinja();
    if (ok && n.boardId) {
      els['sel-board'].value = n.boardId;
      await loadTickets({ reset: true });
    } else if (ok) {
      els['queue-status'].textContent = 'Select a board to load tickets';
    }
  } else {
    updateNinjaPill('not configured', '');
    els['queue-status'].textContent = 'Open Settings to connect';
  }

  const l = state.settings.llm;
  if (l.baseUrl) {
    updateLlmPill('checking...', 'busy');
    await refreshModels(true);
  } else {
    updateLlmPill('not configured', '');
  }
}

document.addEventListener('DOMContentLoaded', init);
'@

if (Test-Path $TargetDir) {
    Write-Host 'Note: target directory already exists - files with the same names will be overwritten.' -ForegroundColor Yellow
}

foreach ($rel in $files.Keys) {
    $path = Join-Path $TargetDir $rel
    $dir  = Split-Path -Path $path -Parent
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($path, $files[$rel] + "`n", $utf8NoBom)
    Write-Host ('  wrote ' + $rel)
}

if ($Install -or $Package) {
    if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
        throw 'npm was not found on PATH. Install Node.js LTS (https://nodejs.org), then re-run this script with -Install.'
    }
    Push-Location $TargetDir
    try {
        Write-Host ''
        Write-Host 'Running: npm install' -ForegroundColor Cyan
        & npm install
        if ($LASTEXITCODE -ne 0) { throw ('npm install failed (exit code ' + $LASTEXITCODE + ')') }

        if ($Package) {
            Write-Host ''
            Write-Host 'Running: npm run dist (electron-builder -> Windows NSIS installer)' -ForegroundColor Cyan
            & npm run dist
            if ($LASTEXITCODE -ne 0) { throw ('electron-builder failed (exit code ' + $LASTEXITCODE + ')') }
            Write-Host ('Installer output: ' + (Join-Path $TargetDir 'dist')) -ForegroundColor Green
        }
    }
    finally {
        Pop-Location
    }
}

Write-Host ''
Write-Host 'Project ready. Next steps:' -ForegroundColor Green
Write-Host ('  cd "' + $TargetDir + '"')
Write-Host '  npm install     (first time only - or re-run this script with -Install)'
Write-Host '  npm start       (launch the app)'
Write-Host '  npm run dist    (build the Windows installer into .\dist)'
Write-Host ''
Write-Host 'Then in the app open Settings and configure:'
Write-Host '  - NinjaOne:  region/instance + OAuth2 client ID and secret (scopes: monitoring)'
Write-Host '  - Local LLM: provider + URL, e.g. Ollama at http://<host>:11434'
Write-Host ''
