// Dependency-free rasterizer input for the Tín Hiệu Zalo command cards.
export const TIN_HIEU_WIDTH=920;
export const TIN_HIEU_HEIGHT=206;
const configs=Object.freeze({
  photo:{label:'CHẶN ẢNH',cmd:'.chananh',accent:'#c5f369', tint:'#e5ffb2',icon:`<g transform="translate(694 25) scale(1.4)" stroke-width="5">
    <rect x="24" y="31" width="65" height="51" rx="9"/><circle cx="44" cy="48" r="7"/><path d="m28 77 17-19 15 12 12-12 14 15"/>
    <path d="M14 16 99 101" stroke="#080a0c" stroke-width="15"/><path d="M14 16 99 101"/></g>`},
  link:{label:'CHẶN LIÊN KẾT',cmd:'.chanlink',accent:'#63dbf6', tint:'#c9f6ff',icon:`<g transform="translate(708 40) scale(5.2)" stroke-width="1.65">
    <path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/>
    <path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/></g>`},
  file:{label:'CHẶN TỆP',cmd:'.chanfile',accent:'#ffa46d', tint:'#ffe1c6',icon:`<g transform="translate(710 22)" stroke-width="5.5">
    <path d="M23 12h56l28 29v105H23a9 9 0 0 1-9-9V21a9 9 0 0 1 9-9zM78 13v30h28M32 62h55M32 78h39"/>
    <rect x="41" y="91" width="86" height="38" rx="8" fill="#080a0c"/>
    <text x="84" y="120" text-anchor="middle" fill="#ff9856" stroke="none" font-family="DejaVu Sans Mono, monospace" font-size="23" font-weight="bold">*.*</text></g>`},
  language:{label:'CHẶN LỜI TỤC',cmd:'.chantuc',accent:'#f88fb1', tint:'#ffe1eb',icon:`<g transform="translate(710 33)" stroke-width="6">
    <path d="M32 14h82a13 13 0 0 1 13 13v50a13 13 0 0 1-13 13H77l-33 28V90H32a13 13 0 0 1-13-13V27a13 13 0 0 1 13-13Z"/>
    <path d="M49 51h2m21 0h2m21 0h2"/><path d="M17 14l110 107" stroke="#080a0c" stroke-width="16"/><path d="M17 14l110 107"/></g>`},
  addbot:{label:'THÊM BOT',cmd:'.addbot',accent:'#c5a5ff', tint:'#eae0ff',icon:`<g transform="translate(695 33)" stroke-width="5.4">
   <path d="M29 16h79l21 22v68l-16 15H27L11 105V38z" fill="#151124"/>
   <path d="M33 41h69l15 13v20l-10 9H30l-8-10V55z" fill="#0b0a11"/>
   <path d="M40 64h18m23 0h18" stroke-width="7"/>
   <path d="M46 16V7h43v9M21 103h33m25 0h13" opacity=".73" stroke-width="3.6"/>
   <path d="M121 82h22l17 10v20l-17 13h-22l-17-13V92z" fill="#080a0c"/>
   {{registration-mark}}
  </g>`},
});
export function tinHieuSVG({type,enabled,alreadyRegistered=false}={}) {
  if(typeof type!=='string'||!Object.hasOwn(configs,type)) throw new TypeError('Unknown Tín Hiệu card type.');
  if(typeof enabled!=='boolean'||typeof alreadyRegistered!=='boolean') throw new TypeError('Tín Hiệu card state must be boolean.');
  if(alreadyRegistered&&(type!=='addbot'||!enabled)) throw new TypeError('alreadyRegistered requires a registered addbot card.');
  const {label,cmd,accent,tint,icon}=configs[type];
  const registration=type==='addbot';
  const status=registration
    ? (alreadyRegistered?'ĐÃ CÓ BOT':enabled?'ĐÃ ĐĂNG KÝ':'CHƯA ĐĂNG KÝ')
    : enabled?'ĐANG BẬT':'ĐANG TẮT';
  const statusSize=registration?(enabled?67:59):75;
  const tone='tone-'+type;
  const caption='caption-'+type;
  const bodyIcon=registration
    ? icon.replace('{{registration-mark}}',enabled?'<path d="m121 102 7 7 14-15"/>':'<path d="M123 103h17"/>')
    :icon;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="920" height="206" viewBox="0 0 920 206" role="img" aria-labelledby="${caption}">
  <defs><linearGradient id="${tone}" x1="0%" y1="3%" x2="100%" y2="95%"><stop offset="0" stop-color="#fcfdfb"/><stop offset=".57" stop-color="${tint}"/><stop offset="1" stop-color="${enabled?tint:'#e2e8ed'}"/></linearGradient></defs>
  <title id="${caption}">${label} · ${status}</title>
  <rect x="1" y="1" width="918" height="204" rx="22" fill="#080a0c" stroke="#31363e" stroke-width="2"/>
  <path d="M2 35h10v136H2z" fill="${accent}"/>
  <text x="36" y="50" fill="${accent}" font-family="Noto Sans, DejaVu Sans, sans-serif" font-weight="800" font-size="20" letter-spacing="2.55">${label}</text>
  <text x="33" y="133" fill="url(#${tone})" font-family="Noto Sans Display, Noto Sans, DejaVu Sans, sans-serif" font-weight="900" font-size="${statusSize}" letter-spacing=".55">${status}</text>
  <text x="37" y="170" fill="#b9bec6" font-family="DejaVu Sans Mono, monospace" font-weight="600" font-size="16">${cmd}</text>
  <g fill="none" stroke="${accent}" stroke-linecap="round" stroke-linejoin="round">${bodyIcon}</g>
</svg>`;
}
