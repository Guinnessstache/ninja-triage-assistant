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

1. In NinjaOne go to Administration -> Apps -> API -> Client App IDs -> Add.
   Choose API Services (machine-to-machine), scope Monitoring, grant type
   Client Credentials. Copy the client secret; it is shown only once.
2. Pick the region matching the host you log in to: US = `app.ninjarmm.com`,
   otherwise `https://<region>.ninjarmm.com` (or enter a custom base URL).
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
