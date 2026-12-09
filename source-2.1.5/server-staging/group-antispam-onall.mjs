
import {createHash,randomUUID} from 'node:crypto';
import {readFile,writeFile,rename,unlink} from 'node:fs/promises';

const id=(v,max=32)=>((typeof v==='string'||Number.isSafeInteger(v))&&new RegExp('^[1-9][0-9]{0,'+(max-1)+'}$').test(String(v)))?String(v):null;
const ms=v=>/^\d{10}(?:\d{3})?$/.test(String(v))?(String(v).length===10?Number(v)*1000:Number(v)):NaN;
const CMD=/^[.!](?:blockspam|chanspam)(?:[ \t]+([a-z]+))?$/i;
const ONALL=/^\.onall$/i;
const FLAGS_SCHEMA=1, RECENT=60000, MAX_SENDERS=400, MAX_MESSAGES=32, MAX_FLAGS=100, MAX_SEEN=4096;
const METHODS=['getGroupInfo','getGroupBlockedMember','addGroupBlockedMember','removeUserFromGroup','deleteMessage'];
const supports=api=>METHODS.every(key=>typeof api?.[key]==='function');
const makeKey=(group,uid)=>group+':'+uid;

export function readSimpleGroupRegistry(file) {
  return async group=>{
    if(!id(group)) return false;
    try {
      const arr=JSON.parse(await readFile(file,'utf8'));
      return Array.isArray(arr)&&arr.length<=100&&arr.every(x=>id(x))&&arr.some(x=>id(x)===group);
    } catch(e) {if(e.code==='ENOENT') return false;throw e;}
  };
}

function fingerprint(content){
  if(typeof content!=='string'||content.length>4096) return null;
  const normalized=content.normalize('NFKC').toLocaleLowerCase('vi').replace(/[\u200b-\u200d\u2060\ufeff]/g,'').trim().replace(/\s+/gu,' ');
  if(normalized.length<4||/^[.!][\p{L}\p{N}]/u.test(normalized))return null;
  return createHash('sha256').update(normalized).digest('hex');
}
function repeated(rows,now,window,threshold,minimum){
  const recent=rows.filter(r=>r.fp&&now-r.at<=window);
  if(recent.length<minimum) return false;
  const n=new Map();
  return recent.some(r=>{const count=(n.get(r.fp)??0)+1;n.set(r.fp,count);return count>=threshold;});
}
function groupRecord(result,group) {
  const g=result?.gridInfoMap?.[group];
  if(!g||id(g.groupId)!==group||!id(g.creatorId)||!Array.isArray(g.adminIds)||!g.adminIds.every(x=>id(x)))return null;
  const admin=new Set([id(g.creatorId),...g.adminIds.map(x=>id(x))]);
  const members=new Set((Array.isArray(g.memberIds)?g.memberIds:[]).map(x=>id(x)).filter(Boolean));
  if(Array.isArray(g.currentMems)) for(const m of g.currentMems){const uid=id(m?.id);if(uid)members.add(uid);}
  if(Array.isArray(g.memVerList)) for(const entry of g.memVerList){
    const m=/^([1-9][0-9]{0,31})(?:_\d+)?$/.exec(String(entry));if(m)members.add(m[1]);
  }
  return {admin,members,complete:g.hasMoreMember===0&&Number.isSafeInteger(g.totalMember)&&g.totalMember===members.size};
}
async function blocked(api,group,uid){
  for(let page=1;page<=4;page++){
    const r=await api.getGroupBlockedMember({page,count:50},group);
    if(!Array.isArray(r?.blocked_members)||![0,1].includes(r.has_more)) return null;
    if(r.blocked_members.some(x=>id(x?.id)===uid))return true;
    if(r.has_more===0) return false;
  }
  return null; // no assumption when a bounded lookup cannot confirm
}

export function createGroupAntispam({file,owner,isRegistered,now=Date.now,onResult=()=>{},onError=()=>{},enableOnAll}){
  if(typeof file!=='string'||!file||!id(owner)||typeof isRegistered!=='function')throw new Error('anti-spam: invalid config');
  owner=id(owner);
  const buffers=new Map(),seen=new Map(),jobs=new Set(),snooze=new Map();
  const disabled=new Set(),pendingOnAll=new Map(); let running=0, cached=null, expires=0, writes=Promise.resolve();
  function report(cb,data){try{Promise.resolve(cb(Object.freeze(data))).catch(()=>{});}catch{}}
  function roomReset(group,lock=true){
    if(lock){disabled.add(group);if(disabled.size>=MAX_FLAGS*2)disabled.delete(disabled.values().next().value);}
    for(const key of buffers.keys())if(key.startsWith(group+':'))buffers.delete(key);
  }
  async function load(fresh=false){
    if(!fresh&&cached&&now()<expires) return cached;
    try{
      const conf=JSON.parse(await readFile(file,'utf8'));
      if(conf?.schema!==FLAGS_SCHEMA||!Array.isArray(conf.groups)||conf.groups.length>MAX_FLAGS||!conf.groups.every(x=>id(x)))throw new Error('anti-spam state invalid');
      cached=new Set(conf.groups.map(x=>id(x)));
    }catch(e){if(e.code!=='ENOENT')throw e;cached=new Set();}
    expires=now()+2000;
    return cached;
  }
  function write(group,enabled){
    if(!enabled)roomReset(group);
    const job=writes.then(async()=>{
      const flags=new Set(await load(true));if(enabled)flags.add(group);else flags.delete(group);
      if(flags.size>MAX_FLAGS)throw new Error('anti-spam enabled group cap');
      const tmp=file+'.'+randomUUID()+'.tmp';
      try{await writeFile(tmp,JSON.stringify({schema:FLAGS_SCHEMA,groups:[...flags]}),{flag:'wx',mode:0o600});await rename(tmp,file);}
      finally{await unlink(tmp).catch(()=>{});}
      cached=flags;expires=now()+2000;
      if(enabled){roomReset(group,false);disabled.delete(group);}
    });
    writes=job.catch(()=>{});
    return job;
  }
  async function active(group,fresh=false){
    return !disabled.has(group)&&(await load(fresh)).has(group)&&(await isRegistered(group))===true&&!disabled.has(group);
  }
  async function eligible(api,group,uid,own){
    if(!(await active(group,true)))return null;
    const g=groupRecord(await api.getGroupInfo(group),group);
    return g?.admin.has(own)&&!g.admin.has(uid)&&uid!==owner&&id(api.getOwnId())===own?g:null;
  }
  async function apply(api,group,uid,own,key){
    const outcome={group,uid,banVerified:false,removedVerified:false,deleteRequestsAccepted:0,deleteRequestsFailed:0,outcome:'skipped'};
    try {
      const g=await eligible(api,group,uid,own);
      if(!g?.members.has(uid))return;
      const prior=await blocked(api,group,uid);
      if(prior===null){outcome.outcome='ban-verification-unavailable';return;}
      if(!prior){
        if(!(await eligible(api,group,uid,own))?.members.has(uid))return;
        await api.addGroupBlockedMember(uid,group);
      }
      outcome.banVerified=await blocked(api,group,uid)===true;
      if(!outcome.banVerified){outcome.outcome='ban-unverified';return;}
      const postBan=await eligible(api,group,uid,own);
      if(!postBan){outcome.outcome='authorization-changed';return;}
      if(postBan.members.has(uid)){
        const res=await api.removeUserFromGroup(uid,group);
        outcome.removedVerified=Array.isArray(res?.errorMembers)&&res.errorMembers.length===0;
      }else{ outcome.removedVerified=postBan.complete; }
      if(!outcome.removedVerified){outcome.outcome='removal-unverified';return;}
      const postKick=await eligible(api,group,uid,own);
      if(!postKick){outcome.outcome='authorization-changed';return;}
      if(postKick.members.has(uid)){outcome.removedVerified=false;outcome.outcome='removal-unverified';return;}
      const rows=(buffers.get(key)??[]).filter(r=>now()-r.at<=RECENT).slice().reverse();
      for(const row of rows){
        if(disabled.has(group)||(await isRegistered(group))!==true||disabled.has(group))break;
        // Don't treat either undefined replies or unsupported request shapes as success.
        try {
          const res=await api.deleteMessage({data:{cliMsgId:row.cliMsgId,msgId:row.msgId,uidFrom:uid},threadId:group,type:1},false);
          if(res?.status===0)outcome.deleteRequestsAccepted++;
          else outcome.deleteRequestsFailed++;
        } catch {outcome.deleteRequestsFailed++;}
      }
      outcome.outcome=outcome.deleteRequestsFailed?'moderated-with-delete-errors':'moderated';
    }catch{outcome.outcome='moderation-error';}
    finally{report(onResult,outcome);}
  }

  async function handle(api,msg) {
    const d=msg?.data,group=id(msg?.threadId),uid=id(d?.uidFrom);
    if(msg?.type!==1||!group||!uid||(d?.idTo!==undefined&&id(d.idTo)!==group))return false;
    const own=typeof api?.getOwnId==='function'?id(api.getOwnId()):null;
    if(!own)return false;
    const text=typeof d.content==='string'&&d.content.length<100?d.content.trim():'';
    const all=ONALL.test(text),command=all?['.onall','onall']:CMD.exec(text);
    const at=ms(d.ts),clock=now(),msgId=id(d.msgId,48),cliMsgId=id(d.cliMsgId,48);
    if(!msgId||!cliMsgId||!Number.isFinite(at)||at-clock>3000||clock-at>15000)return Boolean(command);
    if(msg.isSelf!==true&&msg.isSelf!==false)return Boolean(command);
    const unique=group+':'+msgId;
    if(seen.has(unique))return Boolean(command);
    if(!command){
      if(uid===owner||uid===own||msg.isSelf||!(await active(group)))return false;
      if(typeof d.content!=='string'&&!d.content)return false;
    }
    // Async registry lookups may finish concurrently; repeat the dedupe at insertion.
    if(seen.has(unique))return Boolean(command);
    seen.set(unique,true);if(seen.size>MAX_SEEN)seen.delete(seen.keys().next().value);
    if(command){
      const mode=(command[1]??'status').toLowerCase();
      if(!['on','off','status','help','onall'].includes(mode))return true;
      if((await isRegistered(group))!==true||!supports(api)||typeof api.sendMessage!=='function')return true;
      if(uid===own&&msg.isSelf!==true)return true;
      const g=groupRecord(await api.getGroupInfo(group),group);
      if(!g?.admin.has(own)||!g.admin.has(uid))return true;
      if((await isRegistered(group))!==true)return true;
      if(mode==='onall'){
        if(typeof enableOnAll!=='function'){
          await api.sendMessage('Chưa cấu hình được đủ các mục cho .onall. Không thay đổi cài đặt nhóm.',group,1);
          return true;
        }
        if(pendingOnAll.has(group))return true;
        const token={cancelled:false};
        pendingOnAll.set(group,token);
        const stillAllowed=async()=>{
          if(token.cancelled||(await isRegistered(group))!==true||id(api.getOwnId())!==own)return false;
          const info=groupRecord(await api.getGroupInfo(group),group);
          return !token.cancelled&&info?.admin.has(own)&&info.admin.has(uid);
        };
        try {
          const result=await enableOnAll({
            group,
            stillAllowed,
            enableBlockspam:async target=>{
              if(target!==group||!(await stillAllowed()))return false;
              if(!(await active(group,true))){if(token.cancelled)return false;await write(group,true);}
              return !token.cancelled&&(await active(group,true));
            },
          });
          const done=Array.isArray(result?.enabled)?result.enabled.map(k=>'.'+k).join(', '):'';
          if(!token.cancelled){
            if(result?.status==='complete')await api.sendMessage('Đã bật trong nhóm này: '+done+'.',group,1);
            else if(done)await api.sendMessage('Chỉ xác minh được: '+done+'. Chưa hoàn tất .onall.',group,1);
            else await api.sendMessage('Chưa xác minh được các mục .onall.',group,1);
          }
        }finally{pendingOnAll.delete(group);}
        return true;
      }
      if(mode==='on'||mode==='off'){
        const token=pendingOnAll.get(group);if(token)token.cancelled=true;
        await write(group,mode==='on');
      }
      if(mode==='help'){await api.sendMessage('.blockspam on · Bật chống spam\n.blockspam off · Tắt\n.blockspam status · Xem trạng thái',group,1);return true;}
      const enabled=await active(group,true);
      await api.sendMessage(enabled
        ?'Chống spam đang bật. Bot tự xử lý spam rõ ràng và chỉ xóa tin gần đây mà bot đã nhận. Để tắt: .blockspam off.'
        :'Chống spam đang tắt. Bật lại bằng .blockspam on.',group,1);
      return true;
    }
    if(!supports(api)||disabled.has(group))return false;
    const key=makeKey(group,uid);
    if(clock<(snooze.get(key)??0))return false;
    let rows=(buffers.get(key)??[]).filter(r=>clock-r.at<=RECENT);
    rows.push({msgId,cliMsgId,at,fp:fingerprint(d.content)});
    if(rows.length>MAX_MESSAGES)rows=rows.slice(-MAX_MESSAGES);
    buffers.delete(key);buffers.set(key,rows);
    if(buffers.size>MAX_SENDERS){
      for(const entry of buffers.keys()){if(!jobs.has(entry)){buffers.delete(entry);break;}}
    }
    if(jobs.has(key)||running>=2||!(repeated(rows,clock,8000,6,6)||repeated(rows,clock,5000,4,10)))return false;
    // Use event time, not only arrival time, so a delayed queue cannot produce a burst.
    jobs.add(key);running++;
    try{await apply(api,group,uid,own,key);}
    finally{
      running--;jobs.delete(key);snooze.set(key,now()+RECENT);buffers.delete(key);
      if(snooze.size>MAX_SENDERS)snooze.delete(snooze.keys().next().value);
    }
    return false; // watcher never replaces normal command dispatch
  }
  return Object.freeze({
    handle:async(api,msg)=>{
      try{return await handle(api,msg);}
      catch{report(onError,{outcome:'anti-spam-unavailable'});return false;}
    },
    disableGroup:group=>{const value=id(group);if(!value)return Promise.reject(new Error('invalid group'));const token=pendingOnAll.get(value);if(token)token.cancelled=true;return write(value,false);},
  });
}
