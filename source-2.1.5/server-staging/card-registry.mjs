// Server-owned definitions. Values are plain strings, never HTML/code or command aliases.
const COMMAND_KEY=/^(?:(?:legacy|group|server)-)?[a-z][a-z0-9_-]{0,23}$/;
const DYNAMIC_KEY=/^server-[a-z][a-z0-9_-]{0,23}$/;
const COMMAND_NAME=/^[.!][a-z][a-z0-9_-]{0,23}$/;
const FIELD_KEY=/^[a-z][a-zA-Z0-9_-]{0,47}$/;
const VARIABLE=/^[a-z][a-zA-Z0-9]{0,31}$/;
const CONTROL=/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/u;
const MULTILINE_CONTROL=/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/u;
export const textVariables = s => [...s.matchAll(/\{([a-z][a-zA-Z0-9]{0,31})\}/g)].map(m=>m[1]).sort();
export const BAKHI_CARD_FIELDS=Object.freeze([
  Object.freeze({id:'cardMember',label:'Tên trên thẻ .bakhi',standard:'{ten}',limit:80,variables:Object.freeze(['ten'])}),
  Object.freeze({id:'cardScore',label:'Dòng điểm trên thẻ .bakhi',standard:'{diem}/100',limit:40,variables:Object.freeze(['diem'])}),
]);

const validText=(v,def)=>typeof v==='string'&&v.length<=def.limit
  &&!(def.multiline?MULTILINE_CONTROL:CONTROL).test(v)
  &&(!v.trim()||JSON.stringify(textVariables(v))===JSON.stringify([...def.variables].sort()));

export function createCommandCardRegistry({definitions={}, commands=[]}={}){
  if (!definitions || typeof definitions!=='object' || Array.isArray(definitions)
    || Object.keys(definitions).length>64 || !Array.isArray(commands) || commands.length>40) throw Error('Invalid card registry');
  const all=new Map(), registered=new Map(), names=new Set();
  for(const [key,fields] of Object.entries(definitions)){
    if(!COMMAND_KEY.test(key)||!Array.isArray(fields)||fields.length<1||fields.length>24)throw Error('Invalid card definition');
    const map=new Map();
    for(const raw of fields){
      if(!raw||typeof raw.id!=='string'||!FIELD_KEY.test(raw.id)||map.has(raw.id)
        ||typeof raw.label!=='string'||!raw.label.trim()||raw.label.length>80||CONTROL.test(raw.label)
        ||!Number.isSafeInteger(raw.limit)||raw.limit<1||raw.limit>400
        ||(raw.multiline!==undefined&&typeof raw.multiline!=='boolean')
        ||!Array.isArray(raw.variables)||raw.variables.length>8
        ||!raw.variables.every(x=>typeof x==='string'&&VARIABLE.test(x))
        ||typeof raw.standard!=='string'||!raw.standard.trim()||!validText(raw.standard,raw)) throw Error('Invalid card field');
      map.set(raw.id,Object.freeze({id:raw.id,label:raw.label,standard:raw.standard,limit:raw.limit,
        surface:'card',...(raw.multiline?{multiline:true}:{}),variables:Object.freeze([...raw.variables])}));
    }
    all.set(key,map);
  }
  for(const item of commands){
    if(!item||typeof item.key!=='string'||!DYNAMIC_KEY.test(item.key)||registered.has(item.key)
      ||typeof item.name!=='string'||!COMMAND_NAME.test(item.name)||names.has(item.name.slice(1))
      ||typeof item.detail!=='string'||!item.detail.trim()||item.detail.length>140||CONTROL.test(item.detail))throw Error('Invalid dynamic command');
    registered.set(item.key,Object.freeze({key:item.key,name:item.name,detail:item.detail}));
    names.add(item.name.slice(1));
  }
  const hasCommand=key=>registered.has(key);
  for(const key of all.keys()) if(key.startsWith('server-')&&!hasCommand(key))throw Error('Unregistered dynamic key');
  return Object.freeze({
    hasCommand,
    commands:()=>[...registered.values()],
    fields:key=>[...(all.get(key)?.values()??[])],
    hasField:(key,id)=>all.get(key)?.has(id)===true,
    validate(key,id,value) {
      const def=all.get(key)?.get(id);
      if(!def||!validText(value,def))throw Error('Chữ trong thẻ không hợp lệ hoặc thiếu biến.');
      return value.trim();
    },
    render(key,id,options={},vars={}) {
      const def=all.get(key)?.get(id);
      if(!def)return undefined;
      const custom=options.texts?.[id];
      const value=validText(custom,def)&&custom.trim()?custom.trim():def.standard;
      return value.replace(/\{([a-z][a-zA-Z0-9]{0,31})\}/g,(_,name)=>Object.hasOwn(vars,name)?String(vars[name]):'');
    },
    catalog(base, deployedKeys) {
      const flags=new Set(deployedKeys);
      const out={...base};
      for(const key of flags) {
        const fields=this.fields(key);
        if(!fields.length)continue;
        const combined=new Map((base[key]??[]).map(field=>[field.id,field]));
        for(const field of fields){
          if(combined.has(field.id))throw Error('Duplicate card/reply id');
          combined.set(field.id,field);
        }
        out[key]=[...combined.values()];
      }
      return out;
    },
  });
}
export const installedCards=createCommandCardRegistry({definitions:{'legacy-bakhi':BAKHI_CARD_FIELDS}});
