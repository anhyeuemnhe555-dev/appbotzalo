import {createCommandReplyExpiry} from './group-reply-expiry.mjs';
import {tinHieuSVG,TIN_HIEU_WIDTH,TIN_HIEU_HEIGHT} from './tin-hieu-runtime.mjs';
export const REPLY_KEYS = new Set(['welcome','goodbye','chananh','chanlink','chanfile']);
const MODERATION_TYPES = Object.freeze({chananh:'photo',chanlink:'link',chanfile:'file',chantuc:'language'});
const groupStatusKey = key => REPLY_KEYS.has(key) || Object.hasOwn(MODERATION_TYPES,key);
let sharpPromise;
function loadSharp() { return sharpPromise ??= import('sharp').then(x=>x.default,()=>null); }
const phases = new Set(['status','on','off']);
export function validateCommandReplies(key, replies) {
 if(replies===undefined)return {};
 if(!key.startsWith('legacy-')||!REPLY_KEYS.has(key.slice(7))||!replies||typeof replies!=='object'||Array.isArray(replies))throw new Error('Mẫu phản hồi không hợp lệ.');
 const values={};
 for(const [phase,text] of Object.entries(replies)){
  if(!phases.has(phase)||typeof text!=='string'||text.length>300||/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/u.test(text))throw new Error('Mẫu phản hồi tối đa 300 ký tự.');
  if(text.trim())values[phase]=text.trim();
 }
 return Object.keys(values).length?{commandReplies:values}:{};
}
const subjects = {
 welcome:['.welcome','thông báo chào thành viên mới'],
 goodbye:['.goodbye','thông báo thành viên rời nhóm'],
 chananh:['chặn ảnh'],chanlink:['chặn liên kết'],chanfile:['chặn tệp','chặn file'],chantuc:['chặn lời tục','chặn tục'],
};
function commandOutcome(key,rawAction,original){
 if(!groupStatusKey(key)||typeof original!=='string')return null;
 const action=String(rawAction||'status').toLowerCase();
 if(!phases.has(action))return null;
 const normalized=original.trim().toLowerCase().replace(/^(?:🎉|👋|✅)\s*/u,'');
 if(normalized.includes('\n'))return null;
 const tail='(?: (?:cho nhóm này|trong nhóm này))?\\.?';
 for(const subject of subjects[key]){
  const escaped=subject.replace(/^\./,'\\.');
  for(const state of ['bật','tắt']){
   const expected=action==='status'?escaped+' đang '+state:'đã '+state+' '+escaped;
   if(action!=='status'&&state!==(action==='on'?'bật':'tắt'))continue;
   if(!new RegExp('^'+expected+tail+'$','u').test(normalized))continue;
   return {action,enabled:state==='bật',value:(action==='status'?'Đang ':'Đã ')+state};
  }
 }
 return null;
}
export function renderCommandReply(key,rawAction,original,book) {
 const outcome=commandOutcome(key,rawAction,original);
 if(!outcome)return original;
 const {action,value}=outcome;
 const template=book?.builtins?.['legacy-'+key]?.commandReplies?.[action];
 if(typeof template!=='string'||!template.trim())return original;
 return template.includes('{trangthai}')?template.replaceAll('{trangthai}',value):template+'\n'+value+'.';
}
export function createGroupReplyRuntime({read,logger,now,schedule,sharp,moderationCards=true}){
 const expiry=createCommandReplyExpiry({logger,now,schedule});
 const runtime={
  observe:expiry.observe,
  wrap(adapter,message,key,args=[]){
   const scoped=expiry.wrap(adapter,message,key,{trackAttachments:Object.hasOwn(MODERATION_TYPES,key)});
   if(!groupStatusKey(key)||message?.type!==1)return adapter;
   return Object.assign(Object.create(scoped),{async sendText(params){
    if(String(params?.threadId??'')!==String(message.threadId)||params?.threadType==='user'||params?.attachments||
      (Array.isArray(params?.mentions)&&params.mentions.length))return adapter.sendText(params);
    const outcome=commandOutcome(key,args[0],params?.text);
    if(!outcome)return adapter.sendText(params);
    let book;
    try{book=await read();}catch{logger?.warn?.('Không đọc được mẫu phản hồi; dùng câu mặc định.');}
    const text=renderCommandReply(key,args[0],params?.text,book);
    if(moderationCards&&adapter.supportsModerationCards===true&&Object.hasOwn(MODERATION_TYPES,key)){
      let image;
      try{
        const render=sharp??await loadSharp();
        if(typeof render==='function'){
          const data=await render(Buffer.from(tinHieuSVG({type:MODERATION_TYPES[key],enabled:outcome.enabled}))).png().toBuffer();
          if(Buffer.isBuffer(data)&&data.length>0) image={data,filename:'trang-thai-bo-loc.png',metadata:{width:TIN_HIEU_WIDTH,height:TIN_HIEU_HEIGHT,totalSize:data.length}};
        }
      }catch{logger?.warn?.('Không tạo được ảnh trạng thái; dùng câu văn bản.');}
      if(image)return scoped.sendText({...params,text,attachments:[image]});
    }
    return scoped.sendText({...params,text});
   }});
  },
  // Alternate integration for the narrow management-command responder on the VPS.
  send(api,message,key,args=[],send=api.sendMessage.bind(api)){
   const scoped=runtime.wrap({raw:api,supportsModerationCards:true,sendText:({text,threadId,attachments})=>send(attachments?{msg:text,attachments}:text,threadId,1)},message,key,args);
   return (payload,thread,type)=>type!==1||typeof payload!=='string'||String(thread)!==String(message?.threadId)
    ?send(payload,thread,type):scoped.sendText({text:payload,threadId:thread,threadType:'group'});
  },
 };
 return runtime;
}
