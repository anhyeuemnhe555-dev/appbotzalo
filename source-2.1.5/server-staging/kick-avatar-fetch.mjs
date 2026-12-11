import { lookup } from 'node:dns/promises';
import { request } from 'node:https';
import { BlockList, isIP } from 'node:net';

export const MAX_BYTES = 384 * 1024;
const MAX_SIDE = 2048;
const DEADLINE_MS = 2800;
const PNG = Buffer.from('89504e470d0a1a0a', 'hex');
const PNG_END = Buffer.from('0000000049454e44ae426082', 'hex');
const deny = new BlockList();
for (const [network, length] of [
  ['0.0.0.0', 8], ['10.0.0.0', 8], ['100.64.0.0', 10], ['127.0.0.0', 8], ['169.254.0.0', 16],
  ['172.16.0.0', 12], ['192.0.0.0', 24], ['192.0.2.0', 24], ['192.88.99.0', 24], ['192.168.0.0', 16],
  ['198.18.0.0', 15], ['198.51.100.0', 24], ['203.0.113.0', 24], ['224.0.0.0', 4], ['240.0.0.0', 4],
]) deny.addSubnet(network, length, 'ipv4');
const publicV4 = (ip) => isIP(ip) === 4 && !deny.check(ip, 'ipv4');

export function avatarUrl(input) {
  if (typeof input !== 'string' || input.length > 1024 || /[\p{Cc}\s\\]/u.test(input)) return null;
  try {
    const url = new URL(input);
    if (url.protocol !== 'https:' || url.username || url.password || url.port || url.hash ||
        !/^s\d{2,4}-ava-talk\.zadn\.vn$/.test(url.hostname) ||
        !/^\/(?:[a-zA-Z\d_-]{1,96}\/){1,12}[a-zA-Z\d_-]{1,96}\.(?:jpe?g|png)$/i.test(url.pathname)) return null;
    return url;
  } catch { return null; }
}

export function boundedAvatarRequest({ resolve = lookup, httpsRequest = request } = {}) {
  return async function download(url, { signal } = {}) {
    const permitted = avatarUrl(url instanceof URL ? url.href : url);
    if (!permitted) throw Error('Avatar host not allowed');
    const deadline = AbortSignal.timeout(DEADLINE_MS);
    const scoped = signal ? AbortSignal.any([signal, deadline]) : deadline;
    // DNS is resolved & checked inside the socket lookup; it cannot resolve a second time.
    const pinnedLookup = (host, options, callback) => {
      if (host !== permitted.hostname || scoped.aborted) return callback(Error('Avatar DNS rejected'));
      Promise.resolve().then(() => resolve(host, {family:4, all:true, verbatim:true})).then(records => {
        if (scoped.aborted || !Array.isArray(records) || records.length < 1 ||
            !records.every(({address, family}) => family === 4 && publicV4(address))) {
          return callback(Error('Avatar DNS rejected'));
        }
        if (options.all) callback(null, records.slice(0,1));
        else callback(null, records[0].address, 4);
      }, () => callback(Error('Avatar DNS failed')));
    };
    return await new Promise((yes,no) => {
      const req = httpsRequest(permitted, {
        agent:false, family:4, autoSelectFamily:false, lookup:pinnedLookup, signal:scoped,
        headers:{Accept:'image/jpeg,image/png', 'Accept-Encoding':'identity'}
      }, async res => {
        try {
          // node:https never follows redirects; require an exact, complete response.
          const mime = res.headers['content-type']?.split(';')[0].trim().toLowerCase();
          const length = res.headers['content-length'];
          if (res.statusCode !== 200 || typeof mime !== 'string' || !['image/png','image/jpeg'].includes(mime) ||
              ![undefined,'identity'].includes(res.headers['content-encoding']) ||
              (length !== undefined && (!/^\d{1,7}$/.test(length) || +length > MAX_BYTES || +length < 32))) {
            throw Error('Avatar headers rejected');
          }
          let total=0; const chunks=[];
          for await (const piece of res) {
            total += piece.length;
            if (total > MAX_BYTES) throw Error('Avatar exceeds limit');
            chunks.push(piece);
          }
          if (length !== undefined && +length !== total) throw Error('Avatar body incomplete');
          yes({bytes:Buffer.concat(chunks,total), mime});
        } catch (error) { no(error);res.destroy(); }
      });
      req.on('error', no);
      req.end();
    });
  };
}

export function rasterSize(bytes, mime) {
  if (!Buffer.isBuffer(bytes) || bytes.length < 32 || bytes.length > MAX_BYTES) return null;
  let width = 0, height = 0;
  if (mime === 'image/png' && bytes.subarray(0,8).equals(PNG) && bytes.readUInt32BE(8) === 13 &&
      bytes.toString('ascii',12,16) === 'IHDR' && bytes.subarray(-12).equals(PNG_END)) {
    width=bytes.readUInt32BE(16); height=bytes.readUInt32BE(20);
  } else if (mime === 'image/jpeg' && bytes[0]===255 && bytes[1]===216 &&
             bytes.at(-2)===255 && bytes.at(-1)===217) {
    let offset=2;
    while (offset+4 < bytes.length) {
      if (bytes[offset++]!==255) return null;
      while (offset < bytes.length && bytes[offset]===255) offset++;
      const marker=bytes[offset++];
      if (offset+2 > bytes.length || [0,216,217,218].includes(marker)) return null;
      const length=bytes.readUInt16BE(offset);
      if (length<2 || offset+length>bytes.length) return null;
      if ([192,193,194].includes(marker)) {
        if (length<8 || bytes[offset+2]!==8) return null;
        height=bytes.readUInt16BE(offset+3);width=bytes.readUInt16BE(offset+5);break;
      }
      offset+=length;
    }
  }
  return width>=1 && width<=MAX_SIDE && height>=1 && height<=MAX_SIDE && width*height<=MAX_SIDE**2
    ? {width,height} : null;
}

export function createSquarePng({ createCanvas, loadImage }) {
  if (![createCanvas,loadImage].every(f=>typeof f==='function')) throw TypeError('Missing Canvas decoder');
  return async (bytes, mime) => {
    if (!rasterSize(bytes,mime)) return null;
    const image=await loadImage(bytes);
    const {width,height}=image;
    if (!(width>=1 && width<=MAX_SIDE && height>=1 && height<=MAX_SIDE)) return null;
    const size=144, side=Math.min(width,height);
    const canvas=createCanvas(size,size);
    const ctx=canvas.getContext('2d');
    ctx.drawImage(image,(width-side)/2,(height-side)/2,side,side,0,0,size,size);
    const png=canvas.toBuffer('image/png');
    const dimensions=rasterSize(png,'image/png');
    if (png.length>250*1024 || dimensions?.width!==size || dimensions?.height!==size) return null;
    return 'data:image/png;base64,'+png.toString('base64');
  };
}

const profileCandidates = profile => [profile?.avatar, profile?.avatarUrl, profile?.photo, profile?.avatar_25];
function profileFromSdk(response, id) {
  for (const map of [response?.changed_profiles,response?.unchanged_profiles,response]) {
    if (!map || !Object.hasOwn(map,id)) continue;
    const profile=map[id];
    const asserted = profile?.id ?? profile?.uid ?? profile?.userId;
    if (asserted==null || String(asserted)===id) return profile;
  }
  return null;
}
function beforeAbort(promise, signal) {
  signal.throwIfAborted();
  let listener;
  const aborted = new Promise((_,reject) => {
    listener=()=>reject(signal.reason);
    signal.addEventListener('abort',listener,{once:true});
  });
  return Promise.race([Promise.resolve().then(promise),aborted])
    .finally(()=>signal.removeEventListener('abort',listener));
}

export function createRemovedAvatar({ toSquarePng, download = boundedAvatarRequest() }) {
  if (typeof toSquarePng!=='function') throw TypeError('Missing PNG converter');
  return async ({event, memberId, readProfile}) => {
    const id=typeof memberId==='string' && /^\d{1,24}$/.test(memberId) ? memberId : '';
    if (!id) return '';
    const signal=AbortSignal.timeout(DEADLINE_MS);
    const source = Array.isArray(event?.data?.updateMembers) ? event.data.updateMembers.slice(0,100)
      .find(m=>String(m?.id??'')===id) : undefined;
    const eventUrl = profileCandidates(source).map(avatarUrl).find(Boolean);
    try {
      let chosen=eventUrl;
      if (!chosen && typeof readProfile==='function') {
        const response=await beforeAbort(()=>readProfile(id),signal);
        chosen=profileCandidates(profileFromSdk(response,id)).map(avatarUrl).find(Boolean);
      }
      if (!chosen) return '';
      const {bytes,mime}=await beforeAbort(()=>download(chosen,{signal}),signal);
      if (!rasterSize(bytes,mime)) return '';
      return (await beforeAbort(()=>toSquarePng(bytes,mime),signal)) || '';
    } catch { return ''; }
  };
}
