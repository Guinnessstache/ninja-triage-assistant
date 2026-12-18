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
