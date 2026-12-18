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
