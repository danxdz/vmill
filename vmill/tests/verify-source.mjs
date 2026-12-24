import { readFileSync, existsSync } from 'node:fs';
import { resolve } from 'node:path';
import assert from 'node:assert/strict';
const root=resolve(import.meta.dirname,'..');
const read=p=>readFileSync(resolve(root,p),'utf8');
const native=read('apps/desktop/src-tauri/src/main.rs');
const api=read('apps/desktop/src/api.ts');
const commands=['machine_snapshot','jog_axis','set_axis','index_turret','set_station_count','update_mount','reset_machine','load_nc','seek_nc','export_project','import_project'];
for(const command of commands){
  assert.match(native,new RegExp(`fn\\s+${command}\\s*\\(`),`Rust command missing: ${command}`);
  assert.ok(api.includes(`'${command}'`),`Frontend bridge missing: ${command}`);
}
for(const p of ['apps/desktop/index.html','apps/desktop/src/MachineView.tsx','apps/desktop/src/App.tsx','apps/desktop/src-tauri/tauri.conf.json','apps/desktop/src-tauri/icons/icon.ico']) assert.ok(existsSync(resolve(root,p)),`Missing ${p}`);
const conf=JSON.parse(read('apps/desktop/src-tauri/tauri.conf.json'));
assert.equal(conf.build.frontendDist,'../dist');
assert.equal(conf.bundle.active,false);
const pkg=JSON.parse(read('apps/desktop/package.json'));
assert.ok(pkg.dependencies['@tauri-apps/api']);
assert.ok(pkg.dependencies['@react-three/fiber']);
console.log('PASS: 11 Rust/Tauri commands matched, project structure and configs checked.');
