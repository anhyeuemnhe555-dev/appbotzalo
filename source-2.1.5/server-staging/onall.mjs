
export const ONALL_LEGACY=Object.freeze(['chantuc','chanlink','chanfile','chananh','goodbye','welcome']);
export const ONALL_COMMANDS=Object.freeze(['blockspam',...ONALL_LEGACY]);

// Supply only verified, group-scoped adapters. Their read must return a literal
// boolean for the same group; enable must be an idempotent explicit ON, not a
// toggle, a chat-message emulation, a global command option, or an "enable all".
export function createOnAllEnabler(adapters){
  if(!adapters||Object.keys(adapters).length!==ONALL_LEGACY.length||
    !ONALL_LEGACY.every(k=>Object.hasOwn(adapters,k)&&typeof adapters[k]?.read==='function'&&typeof adapters[k]?.enable==='function'))throw Error('exact .onall adapter set required');
  const enabledByGroup=new Set();
  return async function enableOnAll({group,stillAllowed,enableBlockspam}){
    if(typeof group!=='string'||!/^[1-9]\d{0,31}$/.test(group)||typeof stillAllowed!=='function'||typeof enableBlockspam!=='function')return {status:'unavailable',enabled:[]};
    if(enabledByGroup.has(group)||enabledByGroup.size>=8)return {status:'busy',enabled:[]};
    enabledByGroup.add(group);
    const enabled=[];
    try{
      // Validate all access/read adapters before touching any setter.
      if(!(await stillAllowed()))return {status:'unauthorized',enabled};
      const original={};
      for(const key of ONALL_LEGACY){
        const state=await adapters[key].read(group);
        if(typeof state!=='boolean')return {status:'unavailable',enabled};
        original[key]=state;
      }
      for(const key of ONALL_LEGACY){
        if(!(await stillAllowed()))return {status:'partial',enabled,failed:key};
        if(!original[key])await adapters[key].enable(group);
        if(await adapters[key].read(group)!==true)return {status:'partial',enabled,failed:key};
        enabled.push(key);
      }
      // The permission to remove and ban is sensitive. Arm it only when every
      // other requested flag is verified and re-check rights immediately before.
      if(!(await stillAllowed())||await enableBlockspam(group)!==true)return {status:'partial',enabled,failed:'blockspam'};
      enabled.unshift('blockspam');
      return {status:'complete',enabled};
    }catch{return {status:enabled.length?'partial':'unavailable',enabled};}
    finally{enabledByGroup.delete(group);}
  };
}
