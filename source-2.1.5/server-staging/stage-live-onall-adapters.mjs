
import {createHash} from 'node:crypto';
import {readFile,writeFile,mkdir} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';

const FILTER_ANCHOR='export function allFilterCommand(){';
const NOTICE_FACTORY='export function groupExtras({file,registered,read,own,now=Date.now})';
const NOTICE_STATE="state=(g,k)=>dbx().prepare('SELECT v FROM notice WHERE g=? AND k=?').get(g,k)?.v===1";
const NOTICE_UPSERT="INSERT INTO notice VALUES(?,?,?) ON CONFLICT(g,k) DO UPDATE SET v=excluded.v";
const FILTER_SET="if(action!=='status')for(const name of names)write(db,threadId,name,action==='on');";
const FILTERS=['chantuc','chanlink','chanfile','chananh'];
const NOTICES=['goodbye','welcome'];
function once(source,anchor,replacer,description){
 const p=source.indexOf(anchor);
 if(p===-1||source.indexOf(anchor,p+anchor.length)!==-1)throw Error(description+' anchor must appear exactly once');
 return source.slice(0,p)+replacer(anchor)+source.slice(p+anchor.length);
}
function sourceAtHash(content,hash,module){
 if(typeof hash!=='string'||!/^[a-f0-9]{64}$/.test(hash)||createHash('sha256').update(content).digest('hex')!==hash)throw Error(module+' baseline hash mismatch');
 if(content.includes('createVerifiedOnAllFilterAdapters')||content.includes('captureVerifiedOnAllNoticeAdapters'))throw Error(module+' already includes candidate bindings');
}
export function stageLiveOnAll({filtersSource,noticesSource,filtersSHA256,noticesSHA256}){
 sourceAtHash(filtersSource,filtersSHA256,'filters');sourceAtHash(noticesSource,noticesSHA256,'notices');
 if(!filtersSource.includes(FILTER_SET)||!noticesSource.includes(NOTICE_UPSERT))throw Error('verified existing write calls not found');
 // Add only fresh adapters. No changes to allFilterCommand or existing individual setters.
 const filterCode='export function createVerifiedOnAllFilterAdapters(db){'+
  'if(!db||typeof read!=="function"||typeof write!=="function")throw Error("actual live settings DB and module readers/writers required");'+
  'const valid=g=>typeof g==="string"&&/^[1-9][0-9]{0,31}$/.test(g);'+
  'return Object.fromEntries('+JSON.stringify(FILTERS)+'.map(k=>[k,{'+
  'read:async g=>{if(!valid(g))throw Error("invalid group");const v=await read(db,g,k);'+
  'if(typeof v!=="boolean")throw Error("unexpected state shape");return v;},'+
  'enable:async g=>{if(!valid(g))throw Error("invalid group");return write(db,g,k,true);}'+
  '}]));}\n';
 const filters=once(filtersSource,FILTER_ANCHOR,a=>filterCode+a,'allFilterCommand');
 let notices=once(noticesSource,NOTICE_FACTORY,a=>a.replace('now=Date.now','now=Date.now,captureVerifiedOnAllNoticeAdapters'),'groupExtras');
 // Insert after the declaration statement only. The state expression may appear
 // inside a comma-delimited declaration, so cannot insert directly after expression.
 const start=notices.indexOf(NOTICE_STATE);
 if(start===-1||notices.indexOf(NOTICE_STATE,start+NOTICE_STATE.length)!==-1)throw Error('notice state anchor must appear exactly once');
 const end=start+NOTICE_STATE.length;
 const tail=notices.slice(end);
 const stmt=/^\s*(?:;|\r?\n)/.exec(tail);
 if(!stmt)throw Error('notice state must end its declaration statement; inspect exact source');
 const insertion=';\n if(typeof captureVerifiedOnAllNoticeAdapters==="function"){'+
  'const valid=g=>typeof g==="string"&&/^[1-9][0-9]{0,31}$/.test(g);'+
  'captureVerifiedOnAllNoticeAdapters(Object.fromEntries('+JSON.stringify(NOTICES)+'.map(k=>[k,{'+
  'read:async g=>{if(!valid(g))throw Error("invalid group");return state(g,k);},'+
  'enable:async g=>{if(!valid(g))throw Error("invalid group");return dbx().prepare('+JSON.stringify(NOTICE_UPSERT)+').run(g,k,1);}'+
  '}])))'+
  '}\n';
 notices=notices.slice(0,end)+insertion+notices.slice(end+stmt[0].length);
 return {filters,notices};
}
function check(code){
 const r=spawnSync(process.execPath,['--input-type=module','--check'],{input:code});
 if(r.status!==0)throw Error('candidate did not pass Node syntax check');
}
async function cli(){
 const [filters, notices, hashes, dest]=process.argv.slice(2);
 if(!filters||!notices||!hashes||!dest)throw Error('usage: node stage-live-onall-adapters.mjs <live-group-filters.mjs> <live-group-original.mjs> <verified-hashes.json> <new-staging-directory>');
 const candidates=stageLiveOnAll({
  filtersSource:await readFile(filters,'utf8'),
  noticesSource:await readFile(notices,'utf8'),
  ...JSON.parse(await readFile(hashes,'utf8')),
 });
 check(candidates.filters);check(candidates.notices);
 await mkdir(dest,{mode:0o700});
 await writeFile(join(dest,'live-group-filters.mjs'),candidates.filters,{flag:'wx',mode:0o600});
 await writeFile(join(dest,'live-group-original.mjs'),candidates.notices,{flag:'wx',mode:0o600});
 console.log('Two additive candidate modules written to NEW staging directory; not installed.');
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url))await cli().catch(e=>{console.error(e.message);process.exitCode=1;});
