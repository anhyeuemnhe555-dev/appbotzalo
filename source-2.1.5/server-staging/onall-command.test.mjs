
import assert from 'node:assert/strict';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createGroupAntispam} from './group-antispam-onall.mjs';
import {createOnAllEnabler,ONALL_LEGACY,ONALL_COMMANDS} from './onall.mjs';
const dir=await mkdtemp(join(tmpdir(),'tiwen-onall-'));
try {
 const opts={file:join(dir,'flags.json'),owner:'1',isRegistered:async g=>g==='10'};
 const writes=[], sent=[], states={autoduyet:false};
 const onAll=createOnAllEnabler(Object.fromEntries(ONALL_LEGACY.map(k=>[k,{
  read:async g=>g==='10'&&states[k]===true,
  enable:async g=>{assert.equal(g,'10');writes.push(k);states[k]=true;}
 }])));
 let n=100,admin=true, bot;
 const api={
  getOwnId:()=>'1',
  getGroupInfo:async g=>({gridInfoMap:{[g]:{groupId:g,creatorId:admin?'1':'2',adminIds:['3'],memberIds:['1','2','3','4']}}}),
  getGroupBlockedMember:async()=>assert.fail('enabling must not read blocked members'),
  addGroupBlockedMember:async()=>assert.fail('enabling must not ban'),
  removeUserFromGroup:async()=>assert.fail('enabling must not kick'),
  deleteMessage:async()=>assert.fail('enabling must not delete'),
  sendMessage:async(...a)=>sent.push(a),
 };
 const msg=(ct,uid,g)=>({threadId:g,type:1,isSelf:uid==='1',data:{uidFrom:uid,idTo:g,msgId:String(n++),cliMsgId:String(n++),ts:String(Date.now()),content:ct}});
 async function run(ct,uid='3',g='10'){return bot.handle(api,msg(ct,uid,g));}
 bot=createGroupAntispam(opts);
 await run('.onall');
 assert.deepEqual(writes,[]);assert.match(sent.pop()[0],/Không thay đổi/);
 bot=createGroupAntispam({...opts,enableOnAll:onAll});
 assert.equal(await run('.onall','4'),true);
 assert.equal(await run('.onall','3','11'),true);
 admin=false;assert.equal(await run('.onall'),true);
 assert.deepEqual(writes,[]);assert.deepEqual(sent,[]);
 admin=true;await run('.onall');
 assert.deepEqual(writes,ONALL_LEGACY);assert.equal(states.autoduyet,false);
 assert.deepEqual(JSON.parse(await readFile(opts.file,'utf8')).groups,['10']);
 assert.match(sent[0][0],new RegExp(ONALL_COMMANDS.map(k=>'\\.'+k).join(', ')));
 assert.equal(sent[0][1],'10');assert.equal(sent[0][2],1);
 await run('.onall');assert.deepEqual(writes,ONALL_LEGACY);
 await run('.blockspam off');assert.deepEqual(JSON.parse(await readFile(opts.file,'utf8')).groups,[]);
 console.log('PASS: .onall command integration, exact verified seven, no network/moderation on enable, scope/role, and no-op when missing live adapters');
} finally{await rm(dir,{recursive:true,force:true});}
