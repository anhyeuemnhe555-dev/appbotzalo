import {installedCards} from './card-registry.mjs';
import {validateCommandTexts} from './command-texts.mjs';
import {validateCommandReplies} from "./group-command-replies.mjs";
import {legacyKey,loadLegacyCatalog,LEGACY_KEYS} from './legacy-control.mjs';
import {readFile,writeFile,rename,unlink} from 'node:fs/promises';
import {GROUP_COMMANDS} from './group-command-catalog.mjs';
import {randomUUID} from 'node:crypto';
import {BAKHI_BANDS} from './bakhi-bands.mjs';
export const RESERVED=new Set(['menu','help','h','ping','p','id','bot','icon','nhac','nhacremix','donhayff','onbot','addbot','removebot','mute','ai']);
export const MAX_BODY=786432;
export class RuleError extends Error {}
function need(ok,msg){if(!ok)throw new RuleError(msg);}
export const normalizeCommand=s=>String(s??'').trim().toLowerCase().replace(/^[!.]/,'');
export function checkRules(input,previous=[]){
 need(input&&Array.isArray(input.commands)&&input.commands.length<=24,'Tối đa 24 lệnh riêng.');
 const seen=new Set();let total=0;
 return input.commands.map(v=>{
  need(v&&typeof v==='object','Lệnh không hợp lệ.');
  const name=normalizeCommand(v.name);
  need(/^[a-z][a-z0-9_-]{0,23}$/.test(name)&&!RESERVED.has(name)&&!seen.has(name),'Tên lệnh bị trùng, dành riêng hoặc không hợp lệ.');
  seen.add(name);
  need(typeof v.enabled==='boolean','Thiếu trạng thái lệnh.');
  const reply=String(v.reply??'').trim(),guide=String(v.guide??'').trim(),image=String(v.image??'');
  need(reply.length<=800&&guide.length<=140,'Câu trả lời hoặc hướng dẫn quá dài.');
  const videoId=v.videoId===undefined&&!image?(previous.find(rule=>rule.name===name)?.videoId??''):(v.videoId??'');
  need(typeof videoId==='string'&&(!videoId||/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/.test(videoId)),'Video không hợp lệ.');
  need(!(image&&videoId),'Chỉ chọn một ảnh hoặc một video.');
  need(!v.enabled||reply||image||videoId,'Thêm nội dung, ảnh hoặc video trước khi bật lệnh.');
  if(image){
   total+=image.length;
   need(total<=700000&&image.length<=420000&&image.length%4===0&&/^[A-Za-z0-9+/]+={0,2}$/.test(image),'Ảnh quá lớn hoặc không hợp lệ.');
   const buf=Buffer.from(image,'base64');
   need(buf.length>4&&buf[0]===255&&buf[1]===216&&buf[2]===255&&buf.at(-2)===255&&buf.at(-1)===217&&buf.toString('base64')===image,'Chỉ nhận ảnh JPEG đã nén.');
  }
  return {name,enabled:v.enabled,reply,guide,image,...(videoId?{videoId}:{})};
 });
}
export function validateBuiltins(input,cards=installedCards){
 if(input==null)return undefined;
 need(typeof input==='object'&&!Array.isArray(input)&&Object.keys(input).length<=64,'Cấu hình lệnh có sẵn không hợp lệ.');
 const settings={};
 const valid=key=>cards.hasCommand(key)||['menu','nhac','nhacremix','icon','ai','donhayff'].includes(key)||GROUP_COMMANDS.some(x=>'group-'+x.name.slice(1)===key)||(key.startsWith('legacy-')&&legacyKey(key.slice(7)));
 for(const [key,v] of Object.entries(input)){
  need(valid(key)&&v&&typeof v==='object'&&!Array.isArray(v),'Lệnh có sẵn không hợp lệ.');
  need(typeof v.enabled==='boolean','Thiếu trạng thái lệnh.');
  for(const k of ['textOnly','spotify','soundcloud'])need(v[k]===undefined||typeof v[k]==='boolean','Tùy chọn lệnh không hợp lệ.');
  const caption=String(v.caption??'').trim(),help=String(v.help??'').trim();
  need(caption.length<=300&&help.length<=300,'Nội dung tối đa 300 ký tự.');
  const visual={};
  if(v.bakhiRatings!==undefined){
   need(key==='legacy-bakhi'&&v.bakhiRatings&&typeof v.bakhiRatings==='object'&&!Array.isArray(v.bakhiRatings),'Sáu mức bá khí không hợp lệ.');
   const known=new Set(BAKHI_BANDS.map(([band])=>band));
   const ratings={};
   for(const [band,value] of Object.entries(v.bakhiRatings)){
    need(known.has(band)&&typeof value==='string'&&value.length<=160&&!/[\x00-\x1f\x7f]/u.test(value),'Mỗi nhận xét bá khí tối đa 160 ký tự.');
    if(value.trim())ratings[band]=value.normalize('NFC').trim();
   }
   if(Object.keys(ratings).length)visual.bakhiRatings=ratings;
  }
  if(v.bakhiHornStyle!==undefined){
   need(key==='legacy-bakhi'&&['neon','gold','off'].includes(v.bakhiHornStyle),'Kiểu sừng bá khí không hợp lệ.');
   visual.bakhiHornStyle=v.bakhiHornStyle;
  }
  if(key==='menu'){
   for(const [field,max] of [['menuTitle',48],['menuFooter',90]]){
    if(v[field]===undefined)continue;
    need(typeof v[field]==='string'&&v[field].length<=max&&!/[\x00-\x1f\x7f]/u.test(v[field]),'Chữ trong ảnh menu không hợp lệ hoặc quá dài.');
    const value=v[field].trim();if(value)visual[field]=value;
   }
   if(v.menuTheme!==undefined){
    need(['midnight','graphite','plum'].includes(v.menuTheme),'Màu ảnh menu không hợp lệ.');
    visual.menuTheme=v.menuTheme;
   }
  }
  settings[key]={enabled:v.enabled,caption,help,textOnly:v.textOnly??false,spotify:v.spotify??true,soundcloud:v.soundcloud??true,...visual,...validateCommandTexts(key,v.texts,cards),...validateCommandReplies(key,v.commandReplies)};
 }
 return settings;
}
export function checkLegacyDisabled(values=[]){
 need(Array.isArray(values)&&values.length<=LEGACY_KEYS.length&&values.every(legacyKey),'Danh sách lệnh gốc không hợp lệ.');
 return [...new Set(values)].sort();
}
export function makeCommandStore(file,{legacyCatalogFile=process.env.BOT_LEGACY_CATALOG_FILE,checkVideo,cards=installedCards}={}){
 const extras=async()=>{const x=await loadLegacyCatalog(legacyCatalogFile);const dynamic=cards.commands();return {editableCommands:true,...(x.length?{legacyCommands:x}:{}),...(dynamic.length?{serverCommands:dynamic}:{})};};
 let pending=Promise.resolve();
 const read=async()=>{try{const raw=await readFile(file,'utf8');need(Buffer.byteLength(raw)<=MAX_BODY,'Tệp lệnh quá lớn.');const data=JSON.parse(raw);return {rev:data.rev,commands:checkRules(data),builtins:validateBuiltins(data.builtins,cards),groupCommands:GROUP_COMMANDS,...(data.legacyDisabled==null?{}:{legacyDisabled:checkLegacyDisabled(data.legacyDisabled)}),...await extras()};}catch(e){if(e.code==='ENOENT')return {rev:'0',commands:[],groupCommands:GROUP_COMMANDS,...await extras()};throw e;}};
 const save=body=>{
  const job=pending.then(async()=>{
   const old=await read();const commands=checkRules(body,old.commands),builtins=validateBuiltins(body.builtins??old.builtins,cards);
   const legacyDisabled=checkLegacyDisabled(body.legacyDisabled??old.legacyDisabled);
   if(body.legacyDisabled!==undefined){
    const loaded=new Set((old.legacyCommands??[]).map(x=>x.key));
    const prior=new Set(old.legacyDisabled??[]);
    const nextKeys=new Set(legacyDisabled);
    for(const key of new Set([...prior,...nextKeys]))need(prior.has(key)===nextKeys.has(key)||loaded.has(key),'Lệnh gốc này chưa được nạp trên máy chủ.');
   }
   const loaded=new Set((old.legacyCommands??[]).map(x=>x.key));
   for(const [key,value] of Object.entries(builtins??{}))if(key.startsWith('legacy-')&&!loaded.has(key.slice(7)))need(JSON.stringify(value)===JSON.stringify(old.builtins?.[key]),'Lệnh gốc này chưa được nạp trên máy chủ.');
   const stable=book=>JSON.stringify([book.commands,book.legacyDisabled??[],Object.entries(book.builtins??{}).sort(([a],[b])=>a.localeCompare(b))]);
   if(stable({commands,builtins,legacyDisabled})===stable(old))return old;
   need(body?.rev===old.rev,'Danh sách đã thay đổi. Tải lại trước khi lưu.');
   if(checkVideo){
    const oldVideos=new Map(old.commands.map(({name,videoId})=>[name,videoId]));
    for(const {name,videoId} of commands){
     if(videoId&&oldVideos.get(name)!==videoId)need(await checkVideo(videoId),'Không tìm thấy video đã tải lên.');
    }
   }
   const next={rev:randomUUID(),commands,builtins,...(legacyDisabled.length||body.legacyDisabled!==undefined?{legacyDisabled}:{})};
   need(Buffer.byteLength(JSON.stringify(next))<=MAX_BODY,'Tổng dung lượng lệnh quá lớn.');
   const tmp=file+'.'+randomUUID()+'.tmp';
   try{await writeFile(tmp,JSON.stringify(next),{mode:0o640,flag:'wx'});await rename(tmp,file);}finally{await unlink(tmp).catch(()=>{});}
   return {...next,groupCommands:GROUP_COMMANDS,...await extras()};
  });
  pending=job.catch(()=>{});return job;
 };
 return {read,save};
}
export function findCommand(state,text){
 if(typeof text!=='string'||!(/^[!.][a-z][a-z0-9_-]{0,23}$/i.test(text.trim())))return undefined;
 return state.commands.find(c=>c.enabled&&c.name===normalizeCommand(text));
}

