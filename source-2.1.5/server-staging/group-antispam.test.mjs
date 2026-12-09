
import assert from 'node:assert/strict';
import {mkdtemp,writeFile,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createGroupAntispam,readSimpleGroupRegistry} from './group-antispam-onall.mjs';

const dir=await mkdtemp(join(tmpdir(),'tiwen-group-antispam-'));
try {
 const file=join(dir,'state.json'), registry=join(dir,'groups.json');
 let time=Date.parse('2026-12-09T13:00:00Z'),seq=100,blockReject=false,deleteReject=false;
 const now=()=>time, onResult=x=>reports.push(x);
 const reports=[], actions=[], output=[];
 const users=new Map([['10',new Set(['1','2','3','4','5','6'])],['11',new Set(['1','9'])]]);
 const bans=new Map([['10',new Set()],['11',new Set()]]);
 let botsCanAdmin=true, malformed=false, stoppedDuring=false;
 await writeFile(registry,'["10"]');
 const opts={file,owner:'2',isRegistered:readSimpleGroupRegistry(registry),now,onResult};
 let anti=createGroupAntispam(opts);
 const api={
   getOwnId:()=>'1',
   async getGroupInfo(group){
     const m=[...users.get(group)];
     return {[malformed?'unexpected':'gridInfoMap']:{[group]:{groupId:group,creatorId:'2',adminIds:botsCanAdmin?['1','3']:['3'],memberIds:m,totalMember:m.length,hasMoreMember:0}}};
   },
   async getGroupBlockedMember(payload,group){
     assert.deepEqual(payload,{page:1,count:50});
     return {blocked_members:[...bans.get(group)].map(id=>({id})),has_more:0};
   },
   async addGroupBlockedMember(uid,group){actions.push(['ban',uid,group]);if(!blockReject)bans.get(group).add(uid);return '';},
   async removeUserFromGroup(uid,group){actions.push(['kick',uid,group]);users.get(group).delete(uid);return {errorMembers:[]};},
   async deleteMessage(msg,onlyMe){
     assert.equal(onlyMe,false);assert.equal(msg.type,1);
     actions.push(['delete',msg.data.uidFrom,msg.threadId,msg.data.msgId,msg.data.cliMsgId]);
     if(stoppedDuring){stoppedDuring=false;await anti.disableGroup(msg.threadId);}
     if(deleteReject) throw Error('mock server denial');
     return {status:0};
   },
   async sendMessage(t,g,ty){output.push([t,g,ty]);},
 };
 const msg=(content,{uid='4',group='10',type=1,isSelf=false,at=time}={})=>{
   seq++;
   return {type,threadId:group,isSelf,data:{uidFrom:uid,idTo:group,content,ts:String(at),msgId:String(seq),cliMsgId:String(seq+1000)}};
 };
 const send=(ct,ids)=>anti.handle(api,msg(ct,ids));
 const burst=async(uid,group='10',count=6,body='CLICK THIS SPAM AD')=>{
   const events=[];for(let i=0;i<count;i++){time+=320;const m=msg(body,{uid,group});events.push(m);await anti.handle(api,m);}return events;
 };

 await burst('4'); assert.equal(actions.length,0,'off by default');
 assert.equal(await send('.blockspam on',{uid:'4'}),true);
 assert.equal(output.length,0,'ordinary members cannot enable');
 await send('.blockspam on',{uid:'3',group:'11'}); assert.equal(output.length,0,'unregistered group');
 await send('.blockspam on',{uid:'3',at:time-90000}); assert.equal(output.length,0,'ignore stale admin action');
 await send('.blockspam on',{uid:'3'});assert.match(output.at(-1)[0],/đang bật/);
 assert.deepEqual(JSON.parse(await readFile(file,'utf8')),{schema:1,groups:['10']});
 anti=createGroupAntispam(opts);
 assert.equal(await anti.handle(api,{type:0,threadId:'10',data:{uidFrom:'4'}}),false);
 assert.equal(await anti.handle(api,{type:1,threadId:'10',data:{uidFrom:'4',uids:['4']}}),false,'join events do not moderate');
 await burst('2');await burst('3');await burst('1');await burst('9','11');
 assert.equal(actions.length,0,'owner/admin/bot safety and group isolation');
 for(let i=0;i<12;i++){await send('distinct text number '+i);}
 assert.equal(actions.length,0,'distinct messages not punished');
 time+=61000;
 const repeated=msg('fake repeat advertising');
 for(let i=0;i<8;i++)await anti.handle(api,repeated);
 assert.equal(actions.length,0,'replayed same ID never counts as a burst');
 time+=61000;
 const old=msg('old message',{at:time-65000});await anti.handle(api,old);
 const previous=msg({title:'photo'});await anti.handle(api,previous);
 const unrelated=msg('other sender',{uid:'5'});await anti.handle(api,unrelated);
 const spam=await burst('4');
 assert.deepEqual(actions.slice(0,2),[['ban','4','10'],['kick','4','10']]);
 assert.equal(actions.length,9);
 assert.deepEqual(actions.filter(x=>x[0]==='delete').map(x=>x.slice(1,4)),[previous,...spam].reverse().map(m=>['4','10',m.data.msgId]));
 assert.equal(reports.at(-1).banVerified,true);
 assert.equal(reports.at(-1).removedVerified,true);
 assert.equal(reports.at(-1).deleteRequestsAccepted,7);
 assert.equal(bans.get('10').has('4'),true);
 assert.equal(bans.get('11').has('4'),false);
 assert.equal(users.get('10').has('4'),false);
 await anti.handle(api,spam.at(-1));assert.equal(actions.length,9,'replaying confirmed offense must not repeat');

 time+=61000;blockReject=true;
 const before=actions.length;await burst('5');
 assert.equal(actions.length,before+1);assert.equal(actions.at(-1)[0],'ban');
 assert.equal(reports.at(-1).outcome,'ban-unverified');
 assert.ok(users.get('10').has('5'),'failed ban cannot trigger removal or deletion');
 blockReject=false;

 time+=61000;botsCanAdmin=false;
 await burst('5');assert.equal(actions.length,before+1,'permission loss fails closed');
 botsCanAdmin=true;malformed=true;
 time+=61000;await burst('5');assert.equal(actions.length,before+1,'malformed group record fails closed');
 malformed=false;

 time+=61000;deleteReject=true;stoppedDuring=true;
 await burst('5');assert.equal(actions.length,before+4);
 assert.equal(reports.at(-1).deleteRequestsFailed,1);
 assert.equal(reports.at(-1).deleteRequestsAccepted,0);
 assert.equal(reports.at(-1).outcome,'moderated-with-delete-errors');
 assert.deepEqual(JSON.parse(await readFile(file,'utf8')).groups,[]);
 await send('.chanspam help',{uid:'3'});assert.match(output.at(-1)[0],/\.blockspam on/);assert.doesNotMatch(output.at(-1)[0],/\.chanspam/);
 const last=actions.length; await burst('6');assert.equal(actions.length,last,'disable aborts follow-up work');

 await send('.blockspam on',{uid:'3'});
 await writeFile(registry,'[]');await burst('6');assert.equal(actions.length,last,'deregistered group does nothing');
 await anti.disableGroup('10');await writeFile(registry,'["10"]');await burst('6');assert.equal(actions.length,last,'re-registration does not re-enable after cleanup');
 await send('.blockspam on',{uid:'3'});
 await send('.blockspam off',{uid:'3'});assert.match(output.at(-1)[0],/đang tắt/);
 time+=1000;await burst('6');assert.equal(actions.length,last);
 console.log('PASS: persisted opt-in/off, admin-only, registered group only, owner/admin/bot exempt, ordinary join, stale/replayed messages, text burst, recent explicit IDs, group-only verified ban, remove, false-positive guard, and partial failure handling.');
}finally{await rm(dir,{recursive:true,force:true});}
