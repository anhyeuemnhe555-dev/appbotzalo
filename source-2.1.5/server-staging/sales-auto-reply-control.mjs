import { randomUUID } from 'node:crypto';
import { readFileSync, writeFileSync, renameSync, rmSync } from 'node:fs';

export const SALES_PATH = '/api/sales-auto-reply';
const validRevision = value => typeof value === 'string' &&
  /^(?:initial|[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12})$/.test(value);

// Manager is the single writer; both manager and worker read the same private file.
// Initial state comes from the existing deployment. No defaults that could start sending.
export function createSalesControl({ file, initialEnabled }) {
  if (!file || typeof initialEnabled !== 'boolean') throw new TypeError('Set path and current live mode');
  function read() {
    let raw;
    try { raw = readFileSync(file, 'utf8'); }
    catch (error) {
      if (error.code === 'ENOENT') return { enabled: initialEnabled, revision: 'initial' };
      throw error;
    }
    const data = JSON.parse(raw);
    if (typeof data.enabled !== 'boolean' || !validRevision(data.revision) ||
        data.revision === 'initial') throw Error('Invalid sales control state');
    return { enabled: data.enabled, revision: data.revision };
  }
  function update(input) {
    const current = read();
    if (current.revision !== input.revision) return undefined;
    if (current.enabled === input.enabled) return current;
    const next = { enabled: input.enabled, revision: randomUUID() };
    const temp = file + '.' + next.revision + '.tmp';
    try {
      writeFileSync(temp, JSON.stringify(next) + '\n', { mode: 0o600, flag: 'wx' });
      renameSync(temp, file);
    } finally { try { rmSync(temp, { force: true }); } catch {} }
    return next;
  }
  function permit() {
    try { const current = read(); return current.enabled ? current.revision : null; }
    catch { return null; } // If the state is unreadable, do not send.
  }
  // Read before scheduling AI, then recheck immediately before initiating a send.
  const isCurrent = revision => typeof revision === 'string' && permit() === revision;
  return { read, update, permit, isCurrent };
}

export function createSalesRoute({ control, isOwner }) {
  if (!control || typeof isOwner !== 'function') throw new TypeError('Owner auth required');
  return async (req, res) => {
    if (req.url?.split('?')[0] !== SALES_PATH) return false;
    function reply(code, data) {
      res.writeHead(code, {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff',
        ...(!req.complete && code >= 400 ? { Connection: 'close' } : {})
      });
      res.end(JSON.stringify(data));
      return true;
    }
    try {
      if (await isOwner(req) !== true) return reply(403, { error: 'Chỉ chủ bot được quản lý AI.' });
      if (req.url !== SALES_PATH) return reply(400, { error: 'Đường dẫn không hợp lệ.' });
      if (req.method === 'GET') return reply(200, control.read());
      if (req.method !== 'PUT') {
        res.setHeader('Allow', 'GET, PUT');
        return reply(405, { error: 'Thao tác không hỗ trợ.' });
      }
      if (req.headers['x-console-action'] !== '1') return reply(403, { error: 'Thiếu xác nhận thao tác.' });
      if (!/^application\/json(?:\s*;.*)?$/i.test(req.headers['content-type'] ?? '')) {
        return reply(415, { error: 'Cần dữ liệu JSON.' });
      }
      const pieces = [];
      let size = 0;
      for await (const chunk of req.iterator({ destroyOnReturn: false })) {
        size += chunk.length;
        if (size > 256) return reply(413, { error: 'Dữ liệu quá dài.' });
        pieces.push(chunk);
      }
      let data;
      try { data = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(pieces))); }
      catch { return reply(400, { error: 'JSON không hợp lệ.' }); }
      if (data === null || typeof data !== 'object' || Array.isArray(data) ||
          Object.keys(data).length !== 2 || typeof data.enabled !== 'boolean' ||
          !validRevision(data.revision)) return reply(400, { error: 'Trạng thái không hợp lệ.' });
      const updated = control.update(data);
      return updated ? reply(200, updated) : reply(409, { error: 'Trạng thái đã đổi, hãy làm mới.' });
    } catch { return reply(503, { error: 'Không đọc hoặc lưu được trạng thái AI.' }); }
  };
}
