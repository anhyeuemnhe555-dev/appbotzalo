import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, writeFileSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createServer } from 'node:http';
import { once } from 'node:events';
import { createSalesControl, createSalesRoute, SALES_PATH } from './sales-auto-reply-control.mjs';

async function fixture(t, initialEnabled = true) {
  const dir = mkdtempSync(join(tmpdir(), 'sales-control-'));
  const file = join(dir, 'mode.json');
  const manager = createSalesControl({ file, initialEnabled });
  const worker = createSalesControl({ file, initialEnabled });
  const route = createSalesRoute({ control: manager, isOwner: r => r.headers.authorization === 'Bearer test-owner' });
  const server = createServer(async (req, res) => {
    if (!await route(req, res)) { res.writeHead(404); res.end(); }
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(async () => {
    await new Promise(resolve => server.close(resolve));
    rmSync(dir, { recursive: true, force: true });
  });
  const request = (method = 'GET', data, { auth = 'test-owner', action = '1', type = 'application/json', path = SALES_PATH } = {}) =>
    fetch('http://127.0.0.1:' + server.address().port + path, {
      method, headers: { Authorization: 'Bearer ' + auth, 'X-Console-Action': action, 'Content-Type': type },
      body: typeof data === 'string' ? data : data === undefined ? undefined : JSON.stringify(data)
    });
  return { request, worker, file };
}
test('iPhone GET → off → on, persisted across a new process handle; old queued reply stays cancelled', async t => {
  const {request, worker, file} = await fixture(t);
  const initial = await (await request()).json();
  assert.deepEqual(initial, {enabled:true, revision:'initial'});
  const queued = worker.permit();
  const off = await (await request('PUT', {enabled:false, revision:initial.revision})).json();
  assert.equal(off.enabled, false);
  assert.equal(worker.permit(), null);
  assert.equal(statSync(file).mode & 0o777, 0o600);
  assert.equal(createSalesControl({file, initialEnabled:true}).permit(), null);
  assert.equal((await request('PUT', {enabled:true, revision:initial.revision})).status, 409);
  const on = await (await request('PUT', {enabled:true, revision:off.revision})).json();
  assert.equal(on.enabled, true);
  assert.equal(worker.isCurrent(queued), false);
  assert.equal(worker.isCurrent(worker.permit()), true);
  assert.deepEqual(await (await request()).json(), on);
});
test('no changes from other roles, browser form, invalid requests, or unrelated endpoints', async t => {
  const {request, worker} = await fixture(t, false);
  const change = {enabled:true, revision:'initial'};
  assert.equal((await request('GET', undefined, {auth:'sub-admin'})).status, 403);
  assert.equal((await request('PUT', change, {auth:'sub-admin'})).status, 403);
  assert.equal((await request('PUT', change, {action:''})).status, 403);
  assert.equal((await request('PUT', change, {type:'text/plain'})).status, 415);
  assert.equal((await request('PUT', {...change, enabled:1})).status, 400);
  assert.equal((await request('PUT', {...change, schedule:'other'})).status, 400);
  assert.equal((await request('PUT', 'x'.repeat(300))).status, 413);
  assert.equal((await request('POST', change)).status, 405);
  assert.equal((await request('GET', undefined, {path:'/api/control'})).status, 404);
  assert.equal(worker.permit(), null);
});
test('unreadable state prevents sending and does not display a misleading status', async t => {
  const {request, worker, file} = await fixture(t);
  writeFileSync(file, 'oops');
  assert.equal(worker.permit(), null);
  assert.equal((await request()).status, 503);
});
