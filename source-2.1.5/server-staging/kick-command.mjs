const id=v=>{const s=typeof v==='string'?v:'';return /^[1-9]\d{0,31}$/.test(s)?s:'';};
// Call only through the registered-group dispatcher after timestamp and message-id dedupe.
export async function runOwnerKick({api,adapter,message,owner,registered,content,scope}) {
 const out=text=>adapter.sendText({text});
 const own=id(owner), group=id(message?.threadId), actor=id(message?.data?.uidFrom);
 if(!own||!group||actor!==own||message?.type!==1||message.isSelf!==true||scope?.authorize||scope?.passive||!registered(group))return false;
 const raw=typeof content==='string'?content.trim():'';
 if(!/^\.kick[ \t]+@[^\r\n@]+$/i.test(raw))return out('Dùng .kick @tên và chọn đúng tên trong danh sách Zalo.');
 const mentions=message.data.mentions;
 const target=Array.isArray(mentions)&&mentions.length===1?id(mentions[0]?.uid):'';
 if(!target||target===own)return out('Hãy gắn thẻ đúng một thành viên khác.');
 if(typeof api.removeUserFromGroup!=='function')return out('Bot không hỗ trợ xóa thành viên lúc này.');
 let roles;try{roles=await adapter.getGroupAdmins(group);}catch{}
 if(!id(roles?.creatorId)||!Array.isArray(roles?.adminIds)||!roles.adminIds.every(id))return out('Chưa xác nhận được quyền quản trị nhóm.');
 const protectedIds=new Set([roles.creatorId,...roles.adminIds]);
 if(!protectedIds.has(own)||protectedIds.has(target)||!registered(group))return out('Không đủ quyền hoặc người này là quản trị viên nhóm.');
 try{
  const result=await api.removeUserFromGroup([target],group);
  if(Array.isArray(result?.errorMembers)&&result.errorMembers.length>0)await out('Zalo báo không xóa được thành viên này.');
  // No card from this response. Only confirmed group events may send the card.
 }catch{await out('Chưa xác nhận được việc xóa. Kiểm tra danh sách thành viên trước khi thử lại.');}
 return true;
}
