const esc = x => String(x).replace(/[<>&"']/g, c=>({'<':'&lt;','>':'&gt;','&':'&amp;','"':'&quot;',"'":'&apos;'}[c]));
const label = (x,y,s,size,color,opts='')=>`<text x="${x}" y="${y}" font-size="${size}" fill="${color}" ${opts}>${esc(s)}</text>`;
const bold='font-weight="700"';
const spaced='font-weight="700" letter-spacing="2"';
const mono='font-family="DejaVu Sans Mono, monospace" font-weight="700"';
const wrap=(s,n)=>{const out=[],a=[...s];while(a.length){let i=Math.min(n,a.length);if(i<a.length){const j=a.slice(0,i).lastIndexOf(' ');if(j>Math.floor(n/2))i=j+1;}out.push(a.splice(0,i).join('').trim());}return out;};
const clean=(s,n)=>[...String(s??'').normalize('NFC').replace(/[\p{Cc}\p{Cf}]+/gu,' ').replace(/\s+/gu,' ').trim()].slice(0,n).join('');
// Insert after clean() in renderer.mjs. avatarData is optional, sanitized PNG data only.
const kickRaster = value => {
 if (typeof value !== 'string' || value.length > 350_000 ||
     !/^data:image\/png;base64,[A-Za-z0-9+/]+={0,2}$/.test(value)) return '';
 const encoded = value.slice('data:image/png;base64,'.length);
 const bytes = Buffer.from(encoded, 'base64');
 if (bytes.length < 45 || bytes.toString('base64') !== encoded ||
     bytes.subarray(0, 8).toString('hex') !== '89504e470d0a1a0a' ||
     bytes.readUInt32BE(8) !== 13 || bytes.subarray(12, 16).toString('ascii') !== 'IHDR' ||
     !bytes.subarray(-12).equals(Buffer.from('0000000049454e44ae426082', 'hex'))) return '';
 const w = bytes.readUInt32BE(16), h = bytes.readUInt32BE(20);
 return w >= 1 && w <= 768 && h >= 1 && h <= 768 ? value : '';
};
const sticker=`<g data-sticker="poop" transform="translate(151 152)">
 <circle r="29" fill="#D9E7F9" cy="2"/>
 <circle r="27" fill="#FFFFFF" stroke="#E0E9F5" stroke-width="1.25"/>
 <path d="M-13 14c-7 0-10-9-3-11-3-5 0-8 5-9-1-4 3-6 7-7 2-1 4-4 3-8 6 2 9 5 9 9 6 1 9 6 6 10 8 1 8 16 0 16z" fill="#945126" stroke="#783C1D" stroke-width=".65"/>
 <path d="M-11-3q7 3 18 0M-12 10q12 5 23 0" fill="none" stroke="#BA7444" stroke-width="1.7" stroke-linecap="round"/>
 <ellipse cx="-6" cy="3" rx="3.6" ry="4" fill="#fff"/><ellipse cx="6" cy="3" rx="3.6" ry="4" fill="#fff"/>
 <circle cx="-5.6" cy="3.5" r="1.4" fill="#392017"/><circle cx="5.6" cy="3.5" r="1.4" fill="#392017"/>
 <path d="M-4 9Q0 14 4 9Z" fill="#FFF5ED"/>
 </g>`;
export function kickSvg({member,note,avatarData}={}){
 const name=clean(member,38)||'Một thành viên';
 const terms=name.match(/[\p{L}\p{N}][\p{L}\p{M}\p{N}]*/gu)||[];
 const pick=x=>([...x][0]??'').toLocaleUpperCase('vi');
 const initial=terms.length>1?pick(terms[0])+pick(terms.at(-1)):terms.length?pick(terms[0]):'TV';
 const photo=kickRaster(avatarData);
 const lines=wrap(clean(note,400)||'Thành viên đã được mời ra khỏi nhóm.',40);
 const h=222+Math.max(0,lines.length-1)*26;
 const fit=[...name].length>24?26:33;
 return `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="640" height="${h}" viewBox="0 0 640 ${h}" font-family="DejaVu Sans, sans-serif" role="img" aria-label="Đã xóa thành viên">
 <title>Đã xóa thành viên</title>
 <defs><clipPath id="kick-crop"><circle cx="105" cy="108" r="59"/></clipPath></defs>
 <rect x="1" y="1" width="638" height="${h-2}" rx="25" fill="#FFFFFF" stroke="#D2E2F6" stroke-width="2"/>
 <rect x="19" y="19" width="170" height="184" rx="21" fill="#EAF4FF"/>
 <circle cx="105" cy="108" r="65" fill="#FFF" stroke="#BEDBFB" stroke-width="1.5"/>
 <circle cx="105" cy="108" r="59" fill="#D2E7FF"/>
 ${photo?`<image x="46" y="49" width="118" height="118" xlink:href="${photo}" preserveAspectRatio="xMidYMid slice" clip-path="url(#kick-crop)"/>`:label(105,122,initial,40,'#105293',`${bold} text-anchor="middle"`)}
 ${sticker}
 ${label(214,49,'NHẬT KÝ QUẢN TRỊ',14,'#0062CF',spaced)}
 ${label(608,49,'.kick',15,'#536886',`${mono} text-anchor="end"`)}
 ${label(212,92,name,fit,'#132949',bold)}
 ${label(214,124,'Đã xóa khỏi nhóm',21,'#0063D1',bold)}
 <path d="M214 145H608" stroke="#E0EAF7" />
 ${lines.map((s,i)=>label(214,174+i*26,s,18,'#425B7B')).join('')}
 </svg>`;
}
export const kickHtml=opts=>`<!doctype html><html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>.kick · Thông báo quản trị</title><style>body{margin:0;padding:12px;background:#eaf2fc;display:grid;justify-items:center}svg{display:block;max-width:100%;height:auto}</style></head><body>${kickSvg(opts)}</body></html>`;
