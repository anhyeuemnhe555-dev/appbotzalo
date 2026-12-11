import {installedCards} from './card-registry.mjs';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {selectBakhiBand} from './bakhi-bands.mjs';

const clean=(value,n)=>[...String(value??'').normalize('NFC').replace(/[\p{Cc}\p{Cf}]/gu,'').trim()].slice(0,n).join('');
const escape=value=>String(value).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&apos;'}[c]));
function backdropURI(){
  try { const file=readFileSync(new URL('./public/bakhi-backdrop.png',import.meta.url));return file.length<=1000000?'data:image/png;base64,'+file.toString('base64'):''; }
  catch{return '';}
}
const backdrop=backdropURI();
export function parseBakhi(input){
  const match=/^[!./]bakhi(?:\s+(.+))?$/iu.exec(String(input??'').trim());
  return match?{seed:clean(match[1],100),name:clean(match[1],38).replace(/^@\s*/u,'')}:null;
}

const vietnamDay=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Ho_Chi_Minh'});
export function bakhiResult(query,actor,now=Date.now(),ratings){
  const hash=createHash('sha256').update(vietnamDay.format(new Date(now))+'\n'+(query.seed||String(actor))).digest();
  const score=hash[4]%8===0?101+hash[5]%20:hash.readUInt32LE(0)%101;
  return {score,...selectBakhiBand(score,ratings),name:query.name||'Bạn'};
}

export function bakhiSVG({score,rank,name,avatar,hornStyle='neon',options}){
  score=Number.isInteger(score)?Math.max(0,Math.min(score,120)):0;
  const letters=[...clean(rank,160)];const lines=[];
  while(letters.length){let take=Math.min(32,letters.length);if(take<letters.length){const space=letters.slice(0,take).lastIndexOf(' ');if(space>=14)take=space+1;}lines.push(letters.splice(0,take).join('').trim());}
  const width=920,height=386+Math.max(0,lines.length-1)*32;
  const values={ten:clean(name,38)||'Bạn',diem:score};
  const memberText=clean(installedCards.render('legacy-bakhi','cardMember',options,values),120)||values.ten;
  const memberChars=[...memberText];
  const memberLabel=memberChars.length>52?memberChars.slice(0,51).join('')+'…':memberText;
  const scoreLabel=clean(installedCards.render('legacy-bakhi','cardScore',options,values),50)||score+'/100';
  const safeName=escape(memberLabel);
  const portrait=Buffer.isBuffer(avatar)&&avatar.length>0&&avatar.length<=160000?`<image data-portrait="avatar" x="72" y="124" width="124" height="124" clip-path="url(#portrait)" xlink:href="data:image/png;base64,${avatar.toString('base64')}"/>`:'';
  const horns=score>100&&hornStyle!=='off'?`<path data-decoration="horns" d="M67 151L57 90L110 133L122 160ZM201 151L211 90L158 133L146 160Z" fill="${hornStyle==='gold'?'#f8c971':'url(#tone)'}" />`:'';
  const titleSize=Math.max(15,Math.min(52,Math.floor(520/([...memberLabel].length*.66||1))));
  const scoreSize=Math.max(16,Math.min(49,Math.floor(520/Math.max(1,[...scoreLabel].length*.64))));
  const glassLetters='fill="url(#frosted-letter)" stroke="#faffff" stroke-opacity=".57" stroke-width=".65" paint-order="stroke fill"';
  const picture=backdrop?`<image x="8" y="8" width="904" height="${height-16}" preserveAspectRatio="xMidYMid slice" clip-path="url(#card-edge)" filter="url(#soften)" xlink:href="${backdrop}"/>`:'';
  const svg=`<svg data-theme="focus-glass" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}">
  <defs><linearGradient id="bg" x1="0%" y1="0%" x2="100%" y2="100%"><stop stop-color="#f7fbff"/><stop offset=".55" stop-color="#e2ebf6"/><stop offset="1" stop-color="#ece5f5"/></linearGradient><linearGradient id="tone"><stop stop-color="#5db8ed"/><stop offset=".52" stop-color="#8a72d5"/><stop offset="1" stop-color="#b394d3"/></linearGradient><linearGradient id="glass" x2="0%" y2="100%"><stop stop-color="#45494d" stop-opacity=".84"/><stop offset=".45" stop-color="#2b2e32" stop-opacity=".76"/><stop offset="1" stop-color="#32363a" stop-opacity=".88"/></linearGradient><linearGradient id="frosted-letter" x1="0%" y1="0%" x2="5%" y2="100%"><stop stop-color="#ffffff"/><stop offset=".48" stop-color="#fbfcff"/><stop offset="1" stop-color="#dbe1e7"/></linearGradient></defs>
  <defs><clipPath id="portrait"><circle cx="134" cy="186" r="62"/></clipPath><clipPath id="card-edge"><rect x="8" y="8" width="904" height="${height-16}" rx="44"/></clipPath><filter id="soften"><feGaussianBlur stdDeviation="3.3"/></filter></defs>
  <rect x="8" y="8" width="904" height="${height-16}" rx="44" fill="url(#bg)" stroke="#fff" stroke-width="2"/>
  ${picture}
  <rect x="8" y="8" width="904" height="${height-16}" rx="44" fill="#eef7ff" fill-opacity=".02" stroke="#fff" stroke-width="2"/>
  <rect x="246" y="48" width="605" height="${height-102}" rx="77" fill="#0b0e11" opacity=".35"/>
  <rect x="245" y="45" width="606" height="${height-103}" rx="77" fill="url(#glass)" stroke="#eef1f5" stroke-opacity=".68" stroke-width="1"/>
  <g font-family="DejaVu Sans, Noto Sans, sans-serif">
  <circle cx="134" cy="186" r="69" fill="url(#glass)" stroke="#fff" stroke-width="3"/>
  <circle cx="134" cy="186" r="62" fill="#555b60" stroke="#d9dfe6" stroke-opacity=".64"/>
  ${portrait || '<g data-portrait="silhouette" clip-path="url(#portrait)" fill="#d9e3ec" fill-opacity=".76"><circle cx="134" cy="173" r="20"/><path d="M89 245v-4c0-23 20-38 45-38s45 15 45 38v4Z"/></g>'}
  ${horns}
  <text x="287" y="158" font-size="${titleSize}" font-weight="bold" ${glassLetters}>${safeName}</text>
  <text x="287" y="234" font-size="${scoreSize}" font-weight="bold" ${glassLetters}>${escape(scoreLabel)}</text>
  ${lines.map((line,i)=>`<text x="287" y="${272+i*32}" font-size="19" ${glassLetters}>${escape(line)}</text>`).join('')}
  </g></svg>`;
  return {svg,width,height};
}

export function bakhiText(result,template){
  const raw=typeof template==='string'?template.trim().slice(0,300):'';
  const base=`${result.score}/100\n${result.rank}`;
  return raw.includes('{diem}')?raw.replaceAll('{diem}',String(result.score)):[base,raw].filter(Boolean).join('\n');
}

export async function sendBakhiCard({api,chat,type,sharp,result,template}){
  const msg=bakhiText(result,template),{svg,width,height}=bakhiSVG(result);
  let png;
  try { png=await sharp(Buffer.from(svg)).png().toBuffer(); }
  catch { return api.sendMessage(msg,chat,type); }
  return api.sendMessage({msg,attachments:[{data:png,filename:'do-ba-khi.png',metadata:{width,height,totalSize:png.length}}]},chat,type);
}

export function taggedBakhiUser(message){
  const mentions=message?.data?.mentions, text=message?.data?.content;
  if(!Array.isArray(mentions)||mentions.length!==1||typeof text!=='string')return null;
  const item=mentions[0],id=String(item?.uid??'');
  if(!/^[1-9]\d{0,31}$/.test(id)||!Number.isSafeInteger(item.pos)||!Number.isSafeInteger(item.len)||item.pos<0||item.len<2||item.len>120)return null;
  if(item.pos+item.len>text.length)return null;
  const label=text.slice(item.pos,item.pos+item.len);
  if(!label.startsWith('@')||!parseBakhi(text.slice(0,item.pos))||text.slice(item.pos+item.len).trim())return null;
  return {id,name:clean(label.slice(1),38)};
}

// Use only the authenticated lookup for the one actual mention. An arbitrary
// URL typed into the command is never opened. Unknown CDNs fall back to a neutral silhouette.
export async function fetchBakhiProfile(api,id,sharp,fetchImage=fetch){
  if(typeof api.getUserInfo!=='function')return {};
  let timer;
  try{
    const response=await Promise.race([api.getUserInfo(id),new Promise(resolve=>{timer=setTimeout(()=>resolve(null),1400);timer.unref?.();})]);
    const member=response?.changed_profiles?.[id]??response?.unchanged_profiles?.[id]??response?.[id];
    if(!member)return {};
    const name=clean(member.displayName??member.zaloName,38);
    try{
      const url=new URL(member.avatar??member.avatarUrl??'');
      if(url.protocol!=='https:'||url.port||url.username||url.password||! /^(?:s[0-9]{1,4}-)?ava-talk\.zadn\.vn$/i.test(url.hostname))return {name};
      const img=await fetchImage(url,{redirect:'error',signal:AbortSignal.timeout(1800)});
      if(!img.ok||!/^image\/(?:jpeg|png|webp)(?:;|$)/i.test(img.headers.get('content-type')??'')||Number(img.headers.get('content-length'))>256000||!img.body)return {name};
      let size=0;const chunks=[];
      for await (const part of img.body){size+=part.length;if(size>256000)return {name};chunks.push(part);}
      const avatar=await sharp(Buffer.concat(chunks,size),{limitInputPixels:1000000}).rotate().resize(124,124,{fit:'cover'}).png().toBuffer();
      return {name,avatar};
    }catch{return {name};}
  }catch{return {};}
  finally{clearTimeout(timer);}
}

// Run before the legacy .bakhi handler if the host opts in to cards.
export function createBakhiCardHandler({read,sharp,registeredGroup=async()=>false,now=Date.now,onError=()=>{},profileFor=fetchBakhiProfile}){
  const seen=new Map(),last=new Map();let inFlight=0;
  const idOK=value=>/^\d{1,32}$/.test(value);
  return async(api,m)=>{
    const type=m?.type,d=m?.data;
    if(![0,1].includes(type)||typeof d?.content!=='string'||d.content.length>200)return false;
    const query=parseBakhi(d.content);if(!query)return false;
    const owner=String(api.getOwnId()??''),actor=String(d.uidFrom??''),chat=String(m.threadId??'');
    if(![owner,actor,chat].every(idOK)||(m.isSelf===true?actor!==owner:actor===owner))return false;
    if(type===0&&m.isSelf!==true&&actor!==chat)return false;
    const ts=String(d.ts??''),mid=String(d.msgId??d.cliMsgId??''),at=now();
    if(!/^\d{10}(?:\d{3})?$/.test(ts)||!/^\d{1,48}$/.test(mid)||Math.abs(at-Number(ts)*(ts.length===10?1000:1))>35000)return true;
    if(type===1&&!(await registeredGroup(chat)))return false;
    const key=chat+':'+mid;
    if(seen.has(key)||inFlight>=2||at-(last.get(chat)??0)<4000)return true;
    const book=await read().catch(()=>null);
    if(!book)return true;
    const options=book.builtins?.['legacy-bakhi']??{};
    if(options.enabled===false||(book.legacyDisabled??[]).includes('bakhi'))return true;
    if(seen.has(key)||inFlight>=2||at-(last.get(chat)??0)<4000)return true;
    seen.set(key,at);last.set(chat,at);inFlight++;
    for(const map of [seen,last]) if(map.size>512)map.delete(map.keys().next().value);
    try {
      const tag=taggedBakhiUser(m);
      const profile=tag?await profileFor(api,tag.id,sharp).catch(()=>({})):{};
      const subject=tag?{seed:tag.id,name:profile.name||tag.name}:query;
      const result={...bakhiResult(subject,actor,at,options.bakhiRatings),avatar:profile.avatar,hornStyle:options.bakhiHornStyle,options};
      await sendBakhiCard({api,chat,type,sharp,result,template:options.caption});
    }
    catch { onError(); }
    finally { inFlight--; }
    return true;
  };
}
