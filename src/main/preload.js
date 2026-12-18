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
