const TEXT_KEY = 'removedCard';
export const commandTextKey = 'legacy-kick';
export const kickCardTextInfo = Object.freeze({
  id: TEXT_KEY, label: 'Nội dung in trên thẻ kick',
  standard: 'Thành viên đã được mời ra khỏi nhóm.',
  variables: Object.freeze([])
});

const controls = /[\p{Cc}\u202A-\u202E\u2066-\u2069]/gu;
function clean(value, max, fallback = '') {
  if (typeof value !== 'string') return fallback;
  const result = [...value.normalize('NFC').replace(controls, ' ').replace(/\s+/gu, ' ').trim()].slice(0, max).join('');
  return result || fallback;
}
const entities = {'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'};
const esc = (value) => value.replace(/[&<>"']/g, (c) => entities[c]);
const numericId = (value) => {
  if (typeof value !== 'string' && !Number.isSafeInteger(value)) return '';
  return /^\d{1,24}$/.test(String(value)) ? String(value) : '';
};

export function ownerRemoval(event, ownerId, { trackedActorId, botId } = {}) {
  const owner = numericId(ownerId);
  const data = event?.data;
  const threadId = numericId(event?.threadId);
  const source = numericId(data?.sourceId);
  const tracked = numericId(trackedActorId);
  const bot = numericId(botId);
  if (!owner || !threadId || event?.type !== 'remove_member' || (data?.groupId != null && numericId(data.groupId) !== threadId)) return null;
  // SDK marks both the initiator and the removed bot as isSelf; never infer actor from it.
  // For the command path, a matched one-shot tracker is accepted only when the
  // SDK identifies the bot itself as performing the removal for the tracked user.
  if (!source || (tracked ? tracked !== owner || (source !== owner && (!bot || source !== bot)) : source !== owner)) return null;
  const members = new Map();
  if (!Array.isArray(data?.updateMembers)) return null;
  for (const member of data.updateMembers.slice(0, 100)) {
    const id = numericId(member?.id);
    if (!id || id === owner || id === bot) continue;
    members.set(id, clean(member?.dName, 56, 'Một thành viên'));
  }
  if (!members.size) return null;
  return { threadId, members: [...members].map(([id,name])=>({id,name})) };
}

export function renderKickCard({ member, count = 1, settings = {} } = {}) {
  const name = esc(clean(member, 56, 'Một thành viên'));
  const note = esc(clean(settings?.texts?.[TEXT_KEY], 400, kickCardTextInfo.standard));
  const countLabel = Number.isSafeInteger(count) && count > 1 && count <= 100 ? esc(count+' thành viên') : name;
  return `<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"><title>Đã xóa thành viên</title>
<style>
*{box-sizing:border-box}html,body{margin:0;background:#d8e8f8}body{font-family:system-ui,'DejaVu Sans',sans-serif;color:#0c2846}.card{width:100%;min-height:290px;display:flex;align-items:center;gap:32px;padding:32px 40px;position:relative;overflow:hidden;background:radial-gradient(ellipse at 98% 95%,#bddefe,transparent 58%),linear-gradient(120deg,#f6fbff,#deeeff);border:4px solid #8bc3f8}.icon{width:112px;height:112px;flex:none;display:grid;place-items:center;background:#17395f;border:2px solid #32628e;border-radius:32px;box-shadow:0 10px 30px #366da449;color:#ffbe91}.body{min-width:0}.eyebrow{font-size:19px;font-weight:760;letter-spacing:.10em;color:#23527d}.pill{display:inline-block;border-radius:1em;background:#ffdcc4;color:#642b0d;margin-left:10px;padding:4px 10px;letter-spacing:.025em;font-size:17px}h1{font-size:42px;line-height:1.08;letter-spacing:-.024em;margin:12px 0 9px}strong{display:block;font-size:28px;overflow-wrap:anywhere}.note{overflow-wrap:anywhere;font-size:23px;line-height:1.34;color:#274d70;margin:10px 0 0}@media(max-width:460px){.card{gap:16px;padding:20px}.icon{width:56px;height:56px;border-radius:16px}.icon svg{width:36px;height:36px}h1{font-size:25px}.eyebrow,.pill{font-size:11px}.pill{margin-left:4px}.note{font-size:14px}strong{font-size:16px}}
</style><main class="card"><div class="icon" aria-hidden="true"><svg viewBox="0 0 48 48" width="68" height="68" fill="none" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="20" cy="17" r="6"/><path d="M8 36v-2c0-5 4-8 12-8 3 0 5 .5 7 1.4m5 6h10"/></svg></div><div class="body"><div class="eyebrow">QUẢN TRỊ NHÓM<span class="pill">.kick</span></div><h1>ĐÃ XÓA THÀNH VIÊN</h1><strong>${countLabel}</strong><p class="note">${note}</p></div></main></html>`;
}

// One instance per running worker. Suppresses WebSocket replays, not the existing
// Zalo system message. Pass only an accepted ownerRemoval result.
export function createRemovalDeduper() {
  const recent = new Map();
  return function admit(event, removal, now = Date.now()) {
    const rawVersion = event?.data?.version ?? event?.data?.time;
    const version = typeof rawVersion === 'string' && /^[\w.-]{1,48}$/.test(rawVersion) ? rawVersion : '';
    const targets = removal.members.map(({id}) => id).sort().join(',');
    const key = removal.threadId+':'+targets+':'+version;
    for (const [id, until] of recent) if (until <= now) recent.delete(id);
    if (recent.has(key)) return false;
    recent.set(key, now + (version ? 180_000 : 15_000));
    if (recent.size > 512) recent.delete(recent.keys().next().value);
    return true;
  };
}
