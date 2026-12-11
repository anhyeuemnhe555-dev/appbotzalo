export const BAKHI_BANDS=Object.freeze([
 ['low',20,'Ẩn tu, chờ ngày xuất sơn'],['rising',40,'Bá khí đang tích tụ'],
 ['steady',60,'Khí chất bắt đầu lên'],['high',80,'Hào quang áp đảo'],
 ['elite',100,'Trùm cuối'],['super',120,'Siêu cấp bá khí']
].map(Object.freeze));

export function selectBakhiBand(score,ratings={}) {
 const [key,limit,fallback]=BAKHI_BANDS.find(([,max])=>score<=max)??BAKHI_BANDS.at(-1);
 return {key,limit,rank:typeof ratings?.[key]==='string'&&ratings[key].trim()?ratings[key]:fallback};
}
