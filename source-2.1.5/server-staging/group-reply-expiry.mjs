const COMMANDS = new Set(["welcome", "goodbye", "chananh", "chanlink", "chanfile", "chantuc"]);
const GROUP = 1;
const validId = x => (typeof x === "string" || Number.isSafeInteger(x)) && /^[0-9]+$/.test(String(x)) && !/^0+$/.test(String(x));

export function createCommandReplyExpiry({
  delayMs = 30_000, now = Date.now, schedule = setTimeout, logger,
} = {}) {
  const echoes = new Map();
  const pending = new Map();
  const keyOf = (thread, id) => `${thread}:${id}`;
  function observe(message) {
    if (message?.isSelf !== true || message.type !== GROUP || !validId(message.threadId)) return;
    const {msgId, cliMsgId} = message.data ?? {};
    if (!validId(msgId) || !validId(cliMsgId)) return;
    const key = keyOf(message.threadId, msgId);
    echoes.set(key, {msgId:String(msgId), cliMsgId:String(cliMsgId), at:now()});
    if(echoes.size > 512) echoes.delete(echoes.keys().next().value);
  }
  function wrap(adapter, message, commandName, {trackAttachments=false} = {}) {
    const thread = String(message?.threadId ?? "");
    if (message?.type !== GROUP || !COMMANDS.has(commandName) ||
        !validId(thread) || typeof adapter.raw?.undo !== "function") return adapter;
    return Object.assign(Object.create(adapter), {
      async sendText(params) {
        const isEligible = String(params?.threadId ?? "") === thread &&
          (params?.threadType === "group" || params?.threadType === undefined) &&
          (!params?.attachments || trackAttachments) && typeof params?.text === "string" && params.text.length > 0;
        const startedAt = now();
        const result = await adapter.sendText(params);
        if (!isEligible) return result;
        const ids = [result?.message?.msgId];
        if (trackAttachments && Array.isArray(result?.attachment)) ids.push(...result.attachment.slice(0, 1).map(item=>item?.msgId));
        for (const id of ids) {
        if (!validId(id)) continue;
        const key = keyOf(thread,id);
        if(pending.has(key) || pending.size >= 256) continue;
        const timer = schedule(async () => {
          pending.delete(key);
          const echo = echoes.get(key);
          if (!echo || echo.at < startedAt || echo.at > startedAt + delayMs + 5000) return;
          echoes.delete(key);
          try { await adapter.raw.undo({msgId:echo.msgId,cliMsgId:echo.cliMsgId},thread,GROUP); }
          catch { logger?.warn?.("[CommandReplyExpiry] Zalo không thu hồi được phản hồi lệnh."); }
        }, delayMs);
        pending.set(key,timer);
        timer?.unref?.();
        }
        return result;
      },
    });
  }
  return {observe,wrap};
}
