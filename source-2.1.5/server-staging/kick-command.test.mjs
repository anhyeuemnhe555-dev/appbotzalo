import {test} from 'node:test';
import assert from 'node:assert/strict';
import {runOwnerKick} from './kick-command.mjs';
import {kickSvg} from './kick-release-svg.mjs';
const fx=(uid='203')=>{
 const calls=[],notices=[];
 return {calls,notices,req:{api:{removeUserFromGroup:async(...a)=>{calls.push(a);return {errorMembers:[]};}},adapter:{getGroupAdmins:async()=>({creatorId:'101',adminIds:['102']}),sendText:async({text})=>notices.push(text)},message:{threadId:'501',type:1,isSelf:true,data:{uidFrom:'101',mentions:[{uid}]}},owner:'101',registered:g=>g==='501',content:'.kick @Mẫu'}};
};
test('owner can request exactly one removal in verified group, no command-based card',async()=>{
 const {req,calls,notices}=fx();await runOwnerKick(req);assert.deepEqual(calls,[[['203'],'501']]);assert.deepEqual(notices,[]);
});
test('reject outsider, direct chat, permissions, delegated scope, arbitrary textual mention and owner/admin targets',async()=>{
 for(const change of [
  r=>r.message.isSelf=false,r=>r.message.type=0,r=>r.message.threadId='502',r=>r.scope={authorize:()=>true},
  r=>r.message.data.mentions=[],r=>r.message.data.mentions.push({uid:'204'}),
  r=>r.message.data.mentions[0].uid='101',r=>r.message.data.mentions[0].uid='102',
  r=>r.adapter.getGroupAdmins=async()=>({creatorId:'200',adminIds:[]}),
  r=>r.content='.kick @Mẫu @Hai'
 ]){const {req,calls}=fx();change(req);await runOwnerKick(req);assert.equal(calls.length,0);}
});
test('failed removal never produces a success card',async()=>{
 const {req,notices}=fx();req.api.removeUserFromGroup=async()=>({errorMembers:['203']});
 await runOwnerKick(req);assert.match(notices[0],/không xóa được/);
});
test('card always shows sticker; unknown avatar falls back, and name and note are escaped',()=>{
 const s=kickSvg({member:'Minh An',note:'A & B <C>',avatarData:'https://example.org/photo.png'});
 assert.match(s,/data-sticker="poop"/);assert.match(s,/>MA</);assert.match(s,/A &amp; B &lt;C&gt;/);assert.doesNotMatch(s,/<image|example\.org/);
});
