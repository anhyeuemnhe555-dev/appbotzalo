import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,writeFile,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createCommandCardRegistry, BAKHI_CARD_FIELDS, installedCards} from './card-registry.mjs';
import {commandTextCatalog, validateCommandTexts} from './command-texts.mjs';
import {makeCommandStore,validateBuiltins} from './command-store.mjs';
import {bakhiSVG, bakhiResult} from './bakhi-card.mjs';

test('card fields depend on actual renderer installed + command loaded; old schemas still work',()=>{
  assert.equal(commandTextCatalog([{key:'bakhi'}])['legacy-bakhi'],undefined);
  const metadata={deployedCardKeys:['legacy-bakhi']};
  assert.equal(commandTextCatalog([],false,false,false,false,metadata)['legacy-bakhi'],undefined);
  const out = commandTextCatalog([{key:'bakhi'},{key:'kick'}],false,false,false,true,metadata);
  assert.deepEqual(out['legacy-bakhi'].map(x=>[x.id,x.surface,x.limit]),[['cardMember','card',80],['cardScore','card',40]]);
  assert.equal(out['legacy-kick'][0].multiline,true);
  assert.deepEqual(validateCommandTexts('legacy-kick',{removedCard:'Dòng 1\nDòng 2'}),{texts:{removedCard:'Dòng 1\nDòng 2'}});
  assert.ok(out.nhac.find(x=>x.id==='missing'));
});

test('new plain text schema validates tokens/length/control characters and escapes only at surface',()=>{
  assert.throws(()=>validateCommandTexts('legacy-bakhi',{cardScore:'119/100'}),/thiếu biến/);
  assert.throws(()=>validateCommandTexts('legacy-bakhi',{cardScore:'{diem} {diem}'}),/thiếu biến/);
  assert.throws(()=>validateCommandTexts('legacy-bakhi',{cardScore:'{diem}'+'x'.repeat(40)}),/thiếu biến/);
  assert.throws(()=>validateCommandTexts('legacy-bakhi',{cardScore:'{diem}\n'}),/thiếu biến/);
  const custom=validateCommandTexts('legacy-bakhi',{cardMember:' <b>{ten}</b> ',cardScore:'Điểm {diem}!'});
  const {svg}=bakhiSVG({score:114,rank:'Rank từ thiết lập cũ',name:'A & B',hornStyle:'off',options:custom});
  assert.match(svg,/&lt;b&gt;A &amp; B&lt;\/b&gt;/);
  assert.match(svg,/Điểm 114!/);
  assert.match(svg,/Rank từ thiết lập cũ/);
  assert.doesNotMatch(svg,/<b>|data-decoration="horns"/);
  assert.equal(installedCards.render('legacy-bakhi','cardScore',{}, {diem:114}),'114/100');
});
test('legacy settings continue to exist alongside new labels and the computed score is unchanged',()=>{
  const v=validateBuiltins({'legacy-bakhi':{enabled:true,caption:'Điểm: {diem}',bakhiHornStyle:'gold',bakhiRatings:{super:'Nhận xét theo mức cũ'},texts:{cardScore:'Tổng {diem}'}}})['legacy-bakhi'];
  assert.equal(v.caption,'Điểm: {diem}');assert.equal(v.bakhiHornStyle,'gold');
  assert.equal(v.bakhiRatings.super,'Nhận xét theo mức cũ');
  const at=Date.parse('2026-12-11T00:00:00Z');
  assert.equal(bakhiResult({seed:'abc'},'123',at,v.bakhiRatings).score,bakhiResult({seed:'abc'},'123',at).score);
  assert.equal(v.texts.cardScore,'Tổng {diem}');
});
test('future compatible registered command appears from metadata and saves with current revision, no Swift enumeration',async t=>{
  const cards=createCommandCardRegistry({
    definitions:{'legacy-bakhi':BAKHI_CARD_FIELDS,'server-phieunhom':[
      {id:'title',label:'Tiêu đề thẻ',standard:'Nhóm {ten}',limit:45,variables:['ten']}
    ]},
    commands:[{key:'server-phieunhom',name:'.phieunhom',detail:'Thẻ nhóm'}]
  });
  const dir=await mkdtemp(join(tmpdir(),'card-editor-'));t.after(()=>rm(dir,{recursive:true,force:true}));
  const file=join(dir,'commands.json');
  const catalog=join(dir,'legacy.json');
  await writeFile(catalog,JSON.stringify(['bakhi']));
  const store=makeCommandStore(file,{legacyCatalogFile:catalog,cards});
  const original=await store.read();
  assert.deepEqual(original.serverCommands,[{key:'server-phieunhom',name:'.phieunhom',detail:'Thẻ nhóm'}]);
  const write={rev:original.rev,commands:[],builtins:{'server-phieunhom':{enabled:true,texts:{title:'Thẻ của {ten}'}}}};
  const saved=await store.save(write);
  assert.notEqual(saved.rev,original.rev);
  assert.equal((await store.read()).builtins['server-phieunhom'].texts.title,'Thẻ của {ten}');
  const metadata=commandTextCatalog([],false,false,false,false,{cards,deployedCardKeys:['server-phieunhom']});
  assert.equal(metadata['server-phieunhom'][0].standard,'Nhóm {ten}');
  assert.equal(cards.render('server-phieunhom','title',saved.builtins['server-phieunhom'],{ten:'A'}),'Thẻ của A');
  assert.equal(JSON.parse(await readFile(file,'utf8')).serverCommands,undefined);
  await assert.rejects(store.save({...write,builtins:{'server-phieunhom':{enabled:true,texts:{title:'Khác {ten}'}}}}),/Danh sách đã thay đổi/);
  await assert.rejects(store.save({rev:saved.rev,commands:[],builtins:{'server-fake':{enabled:true}}}),/không hợp lệ/);
});
test('duplicate card/reply IDs and forged dynamic registration cannot widen existing write scope',()=>{
  assert.throws(()=>createCommandCardRegistry({definitions:{'server-fake':BAKHI_CARD_FIELDS}}),/Unregistered/);
  assert.throws(()=>installedCards.catalog({'legacy-bakhi':[{id:'cardScore'}]},['legacy-bakhi']),/Duplicate/);
  assert.throws(()=>validateCommandTexts('legacy-bakhi',{random:'x'}),/không hợp lệ/);
});
