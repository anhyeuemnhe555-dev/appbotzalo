
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {stageLiveOnAll} from './stage-live-onall-adapters.mjs';
const filtersSource=[
 'const read=(db,g,n)=>db.get(g+":"+n)===true;',
 'const write=(db,g,n,value)=>db.set(g+":"+n,value);',
 'export function allFilterCommand(){',
 'const names=["chananh","chanlink","chanfile","chantuc"];',
 'return {async run({db,threadId,action}){',
 "if(action!=='status')for(const name of names)write(db,threadId,name,action==='on');",
 'return names.every(n=>read(db,threadId,n));',
 '}};}',
].join('\n');
const noticesSource=[
 'export function groupExtras({file,registered,read,own,now=Date.now}){',
 'const dbx=()=>file;',
 "const somethingElse=8,state=(g,k)=>dbx().prepare('SELECT v FROM notice WHERE g=? AND k=?').get(g,k)?.v===1;",
 "return {read:state,set:(g,name,sub)=>dbx().prepare('INSERT INTO notice VALUES(?,?,?) ON CONFLICT(g,k) DO UPDATE SET v=excluded.v').run(g,name,sub==='on'?1:0)};",
 '}',
].join('\n');
const h=s=>createHash('sha256').update(s).digest('hex');
const config={filtersSource,noticesSource,filtersSHA256:h(filtersSource),noticesSHA256:h(noticesSource)};
const {filters,notices}=stageLiveOnAll(config);
const readModule=code=>import('data:text/javascript;base64,'+Buffer.from(code).toString('base64'));
const filtersModule=await readModule(filters),noticesModule=await readModule(notices);
const db=new Map(), noticesDb=new Map();
const dbx={prepare:sql=>sql.startsWith('SELECT')?{get:(g,k)=>({v:noticesDb.get(g+':'+k)})}:{run:(g,k,v)=>noticesDb.set(g+':'+k,v)}};
const filterAdapters=filtersModule.createVerifiedOnAllFilterAdapters(db);
let noticeAdapters;
const oldNotice=noticesModule.groupExtras({file:dbx,captureVerifiedOnAllNoticeAdapters:x=>{noticeAdapters=x;}});
assert.deepEqual(Object.keys(filterAdapters),['chantuc','chanlink','chanfile','chananh']);
assert.deepEqual(Object.keys(noticeAdapters),['goodbye','welcome']);
for(const entry of Object.values({...filterAdapters,...noticeAdapters})){
 assert.equal(await entry.read('10'),false);await entry.enable('10');assert.equal(await entry.read('10'),true);
 assert.equal(await entry.read('11'),false);await assert.rejects(()=>entry.enable('../not-a-group'));
}
const oldFilters=filtersModule.allFilterCommand();
assert.equal(await oldFilters.run({db,threadId:'10',action:'status'}),true);
assert.equal(await oldFilters.run({db,threadId:'10',action:'off'}),false);
assert.equal(await noticeAdapters.welcome.read('10'),true,'old legacy filter off did not touch welcome');
oldNotice.set('10','goodbye','off');
assert.equal(await noticeAdapters.goodbye.read('10'),false);
assert.equal(await noticeAdapters.welcome.read('10'),true);
assert.throws(()=>stageLiveOnAll({...config,filtersSource:filtersSource+'\n'}),/baseline hash/);
assert.throws(()=>stageLiveOnAll({...config,noticesSource:noticesSource+noticesSource,noticesSHA256:h(noticesSource+noticesSource)}),/anchor must appear exactly once/);
const comma=noticesSource.replace('?.v===1;','?.v===1, other=3;');
assert.throws(()=>stageLiveOnAll({...config,noticesSource:comma,noticesSHA256:h(comma)}),/end its declaration/);
console.log('PASS: four existing settings and two SQLite notice upserts; per-group scope, old filter off/status unchanged, unchanged notices unless asked, reject incompatible source.');
