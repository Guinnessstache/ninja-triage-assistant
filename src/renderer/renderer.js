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
