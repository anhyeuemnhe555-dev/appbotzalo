
import assert from 'node:assert/strict';
import {createOnAllEnabler,ONALL_COMMANDS,ONALL_LEGACY} from './onall.mjs';
const groups=new Map(),writes=[];
let allowed=true,failOn='';
const state=g=>{if(!groups.has(g))groups.set(g,{unrelated:true,autoduyet:false});return groups.get(g);};
const adapters=Object.fromEntries(ONALL_LEGACY.map(key=>[key,{
  read:async g=>failOn==='unknown:'+key?undefined:state(g)[key]===true,
  enable:async g=>{writes.push([g,key]);if(failOn==='throw:'+key)throw Error('failed');state(g)[key]=true;}
}]));
assert.throws(()=>createOnAllEnabler({...adapters,autoduyet:adapters.welcome}));
const {welcome,...missing}=adapters;assert.throws(()=>createOnAllEnabler(missing));
const run=createOnAllEnabler(adapters);
const args={group:'123',stillAllowed:async()=>allowed,enableBlockspam:async group=>{
  writes.push([group,'blockspam']);return true;
}};
allowed=false; assert.equal((await run(args)).status,'unauthorized');assert.deepEqual(writes,[]);
allowed=true; failOn='unknown:chanfile';assert.equal((await run(args)).status,'unavailable');assert.deepEqual(writes,[]);
failOn='throw:chanfile';const fail=await run(args);assert.equal(fail.status,'partial');assert.deepEqual(fail.enabled,['chantuc','chanlink']);assert.equal(writes.some(([,k])=>k==='blockspam'),false);
failOn=''; const completed=await run(args);assert.equal(completed.status,'complete');assert.deepEqual(completed.enabled,ONALL_COMMANDS);
assert.deepEqual(Object.keys(state('123')).sort(),['unrelated','autoduyet',...ONALL_LEGACY].sort());
assert.equal(state('123').autoduyet,false);
assert.notDeepEqual(state('123'),state('999'));
const countBefore=writes.length;
assert.equal((await run(args)).status,'complete');assert.equal(writes.length,countBefore+1,'already-enabled six flags need no writes');
console.log('PASS: exactly seven requested flags, scoped to one group, idempotence, require permissions + all adapters, partial result never arms blockspam');
