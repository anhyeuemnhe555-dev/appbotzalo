import {installedCards} from './card-registry.mjs';
import {commandTextKey, kickCardTextInfo} from './kick-editor-legacy.mjs';
// Editable, audited outgoing text. No eval, no command execution, no access
// to credentials. Variable names are declared per reply; values come from runtime.
const row=(id,label,standard,variables=[])=>({id,label,standard,variables});
const spec={
 [commandTextKey]:[kickCardTextInfo],
 nhac:[
  row('invalid','Tên bài không hợp lệ','Tên bài nhạc không hợp lệ hoặc quá dài.'),
  row('missing','Bài chưa có trong kho','Chưa có bản âm thanh được phép gửi cho bài này trong kho nhạc của bot.'),
  row('unsupported','Không gửi được thoại','Kết nối Zalo hiện tại chưa gửi được tin nhắn thoại.'),
  row('failed','Zalo báo lỗi gửi thoại','Zalo chưa gửi được bản âm thanh này. Thử lại sau nhé.'),
 ],
 nhacremix:[
  row('missing','Kho remix trống','Kho remix chưa có MP3. Chủ bot có thể thêm tệp trong app.'),
  row('unsupported','Không gửi được thoại','Kết nối Zalo này chưa gửi được tin nhắn thoại.'),
  row('failed','Không đọc được kho','Chưa đọc được kho remix. Thử lại sau nhé.'),
 ],
 icon:[
  row('missing','Trích dẫn không có dữ liệu ảnh','Bot thấy bạn đã trích dẫn, nhưng Zalo chưa gửi dữ liệu ảnh. Hãy gửi lại ảnh rồi trả lời ảnh đó bằng !icon.'),
  row('expired','Ảnh không tải được','Bot không tải được ảnh đã trích dẫn. Hãy gửi lại ảnh rồi thử !icon.'),
 ],
 ai:[
  row('off','AI đang tắt','AI hỏi đáp chưa được bật.'),
  row('long','Câu hỏi quá dài','Bạn rút gọn câu hỏi xuống 500 ký tự nhé.'),
  row('empty','Chưa có dữ liệu shop','AI chưa có thông tin shop để trả lời.'),
  row('provider','AI tạm thời không phản hồi','AI tạm thời không phản hồi. Bạn thử lại sau hoặc hỏi trực tiếp shop nhé.'),
  row('unknown','Không có câu trả lời đã xác nhận','Mình chưa có thông tin đã xác nhận để trả lời câu này. Bạn cho mình biết rõ sản phẩm hoặc vấn đề đang hỏi nhé.'),
 ],
 donhayff:[
  row('invalidDevice','Không nhận diện được mẫu máy','Không nhận diện được mẫu máy này. Kiểm tra lại tên máy nhé.'),
 ],
 'group-addbot':[
  row('exists','Nhóm đã đăng ký','Bot đã được đăng ký ở nhóm này. Gõ .menu để xem lệnh.'),
  row('added','Đăng ký thành công','Đã đăng ký bot cho nhóm này. Gõ .menu để xem lệnh. Không tự xóa tin hoặc kick thành viên.'),
 ],
 'group-removebot':[row('removed','Hủy đăng ký thành công','Đã hủy đăng ký bot cho nhóm này.')],
 'group-ping':[row('alive','Bot đang chạy','Bot đang chạy trong nhóm này.')],
 'group-mute':[
  row('unregistered','Nhóm chưa đăng ký','Gõ .addbot trong nhóm này trước khi dùng .mute.'),
  row('ask','Yêu cầu chọn thành viên','Bạn muốn cấm chat ai? Hãy @ đúng một thành viên trong nhóm trong 60 giây.'),
  row('unavailable','Kết nối không hỗ trợ cấm chat','Chưa cấm chat: kết nối Zalo này chưa hỗ trợ cấm riêng một thành viên. Bot không kick hay đổi quyền cả nhóm.'),
  row('failed','Zalo không xác nhận thao tác','Chưa cấm chat: Zalo không xác nhận thao tác hoặc bot thiếu quyền.'),
 ],
 'legacy-chananh':[row('removed','Cảnh báo sau khi gỡ ảnh','⚠️ Đã gỡ ảnh. Nhóm này đang bật bộ lọc tương ứng.')],
 'legacy-chanlink':[row('removed','Cảnh báo sau khi gỡ liên kết','⚠️ Đã gỡ liên kết. Nhóm này đang bật bộ lọc tương ứng.')],
 'legacy-chanfile':[row('removed','Cảnh báo sau khi gỡ tệp','⚠️ Đã gỡ tệp. Nhóm này đang bật bộ lọc tương ứng.')],
 'legacy-chantuc':[row('removed','Cảnh báo sau khi gỡ lời tục','⚠️ Đã gỡ tin nhắn có lời tục. Nhóm này đang bật bộ lọc tương ứng.')],
 'legacy-ping':[row('pong','Kết quả kiểm tra độ trễ','🏓 Pong! Bot đang phản hồi ổn định ({ms}ms).',['ms'])],
 'legacy-id':[row('ids','Kết quả tra ID','🆔 ID người gửi: {senderId}\n🧵 ID cuộc trò chuyện: {threadId}\n📌 Loại cuộc trò chuyện: {threadType}',['senderId','threadId','threadType'])],
 'legacy-groupinfo':[
  row('private','Gọi lệnh ngoài nhóm','🏠 Lệnh này chỉ có thể sử dụng trong nhóm.'),
  row('failed','Không lấy được dữ liệu nhóm','⚠️ Chưa thể lấy thông tin nhóm lúc này. Vui lòng thử lại sau.'),
 ],
};
export const COMMAND_TEXTS=Object.freeze(spec);
const tokens=s=>[...s.matchAll(/\{([a-z][a-zA-Z0-9]{0,31})\}/g)].map(m=>m[1]).sort();
export function validateCommandTexts(key,values,cards=installedCards){
 if(values===undefined)return {};
 if((!Object.hasOwn(spec,key)&&!cards.fields(key).length)||!values||typeof values!=='object'||Array.isArray(values))throw Error('Mẫu trả lời không hợp lệ.');
 const out={};
 for(const [id,value] of Object.entries(values)){
  if(cards.hasField(key,id)){
   const normalized=cards.validate(key,id,value);
   if(normalized)out[id]=normalized;
   continue;
  }
  const def=spec[key]?.find(x=>x.id===id);
  if(!def||typeof value!=='string'||value.length>400||/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/u.test(value))throw Error('Mẫu trả lời không hợp lệ.');
  if(!value.trim())continue;
  if(JSON.stringify(tokens(value))!==JSON.stringify([...def.variables].sort()))throw Error('Mẫu trả lời phải giữ nguyên các biến trong ngoặc nhọn.');
  out[id]=value.trim();
 }
 return Object.keys(out).length?{texts:out}:{};
}
export function commandText(key,id,opts={},vars={}){
 const def=Object.hasOwn(spec,key)?spec[key].find(x=>x.id===id):null;
 if(!def)throw Error('Unknown command text');
 const value=opts.texts?.[id]||def.standard;
 return value.replace(/\{([a-z][a-zA-Z0-9]{0,31})\}/g,(_,name)=>String(vars[name]??''));
}
const legacyMatchers={
 'legacy-ping': [['pong',/^🏓 Pong! Bot đang phản hồi ổn định \((\d+)ms\)\.$/u]],
 'legacy-id': [['ids',/^🆔 ID người gửi: (\d+)\n🧵 ID cuộc trò chuyện: (\d+)\n📌 Loại cuộc trò chuyện: ([^\r\n]{1,60})$/u]],
 'legacy-groupinfo': [['private',null],['failed',null]],
};
export function editableLegacyTextAdapter(adapter,message,key,read){
 const name='legacy-'+key,matchers=legacyMatchers[name];
 if(!matchers)return adapter;
 return Object.assign(Object.create(adapter),{async sendText(params){
  if(typeof params?.text!=='string'||String(params.threadId??'')!==String(message?.threadId??'')||params.attachments||params.mentions?.length)return adapter.sendText(params);
  for(const [id,pattern] of matchers){
   const def=spec[name].find(x=>x.id===id), match=pattern?pattern.exec(params.text):(params.text===def.standard?[]:null);
   if(!match)continue;
   let opts;try{opts=(await read())?.builtins?.[name];}catch{return adapter.sendText(params);}
   if(!opts?.texts?.[id])return adapter.sendText(params);
   const vars=Object.fromEntries(def.variables.map((name,i)=>[name,match[i+1]]));
   return adapter.sendText({...params,text:commandText(name,id,opts,vars)});
  }
  return adapter.sendText(params);
 }});
}
export const FILTER_REMOVAL_KEYS=Object.freeze(['chananh','chanlink','chanfile','chantuc']);
const filterRemovals=new Set(FILTER_REMOVAL_KEYS);
export function commandTextCatalog(loaded=[],legacy=false,filterRuntime=false,deviceValidationRuntime=false,kickCardRuntime=false,{cards=installedCards, deployedCardKeys=[]}={}){
 const keys=new Set(loaded.map(x=>x.key));
 const base=Object.fromEntries(Object.entries(spec).filter(([key])=>{
  if(key===commandTextKey)return kickCardRuntime && keys.has('kick');
  if(key==='donhayff')return deviceValidationRuntime;
  if(!key.startsWith('legacy-'))return true;
  const name=key.slice(7);
  return keys.has(name)&&(filterRemovals.has(name)?filterRuntime:legacy);
 }));
 if(base[commandTextKey]){
  // Old kick values remain valid; mark the existing field as a card field.
  base[commandTextKey]=base[commandTextKey].map(x=>({...x,surface:'card',limit:400,multiline:true}));
 }
 const requested=deployedCardKeys.filter(key=>!key.startsWith('legacy-')||keys.has(key.slice(7)));
 return cards.catalog(base,requested);
}
