import {readFile} from 'node:fs/promises';
export const COMMAND_DEFS=Object.freeze({
 ping:Object.freeze({file:'ping.js',category:'utility'}),
 id:Object.freeze({file:'id.js',category:'utility'}),
 groupinfo:Object.freeze({file:'groupinfo.js',category:'group'}),
 boxinfo:Object.freeze({file:'boxinfo.js',category:'group'}),
 help:Object.freeze({file:'help.js',category:'utility'}),
 balo:Object.freeze({file:'balo.js',category:'game'}),
 cauca:Object.freeze({file:'cauca.js',category:'game'}),
 hoso:Object.freeze({file:'hoso.js',category:'game'}),
 nongtrai:Object.freeze({file:'nongtrai.js',category:'game'}),
 pokemon:Object.freeze({file:'pokemon.js',category:'game'}),
 work:Object.freeze({file:'work.js',category:'game'}),
 welcome:Object.freeze({file:'welcome.js',category:'group'}),
 goodbye:Object.freeze({file:'goodbye.js',category:'group'}),
 kick:Object.freeze({file:'kick.js',category:'group'}),
 canhcao:Object.freeze({file:'warn.js',category:'group'}),
 bakhi:Object.freeze({file:'bakhi.js',category:'game'}),
 coin:Object.freeze({file:'coin.js',category:'game'}),
 chon:Object.freeze({file:'chon.js',category:'game'}),
 gio:Object.freeze({file:'gio.js',category:'utility'}),
 uptime:Object.freeze({file:'uptime.js',category:'utility'}),
 xucxac:Object.freeze({file:'xucxac.js',category:'game'}),
 chananh:Object.freeze({file:'chananh.js',category:'group'}),
 chanlink:Object.freeze({file:'chanlink.js',category:'group'}),
 chanfile:Object.freeze({file:'chanfile.js',category:'group'}),
 chantuc:Object.freeze({file:'chantuc.js',category:'group'}),
});
export const LEGACY_KEYS=Object.freeze(Object.keys(COMMAND_DEFS));
const available=new Set(LEGACY_KEYS);
export function legacyKey(x){return typeof x==='string'&&available.has(x);}
export async function loadLegacyCatalog(file){
 if(!file)return [];
 try{
  const raw=await readFile(file,'utf8');if(raw.length>16000)return [];
  const entries=JSON.parse(raw);
  if(!Array.isArray(entries)||entries.length>LEGACY_KEYS.length)return [];
  return entries.filter(e=>legacyKey(e?.key)&&typeof e.name==='string'&&/^[!.][a-z0-9]+$/.test(e.name)&&e.name.slice(1)===e.key&&typeof e.detail==='string'&&e.detail.length<=180).filter((e,i,a)=>a.findIndex(x=>x.key===e.key)===i).map(({key,name,detail})=>({key,name,detail}));
 }catch{return [];}
}
