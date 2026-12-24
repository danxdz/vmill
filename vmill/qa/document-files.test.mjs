import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {readDocument,controllerSetup} from '../apps/desktop/src/shared/documentFiles.mjs';
const example=JSON.parse(fs.readFileSync(new URL('../examples/controller-xyz.vmill-nc.json',import.meta.url),'utf8'));
test('controller example routes to controller instead of machine importer',()=>{const doc=readDocument(JSON.stringify(example));assert.equal(doc.kind,'controller');assert.equal(doc.setup.channels[0].source,example.channels[0].source);});
test('existing unversioned controller setups remain supported',()=>{const legacy={...example};delete legacy.schema;const doc=readDocument(JSON.stringify(legacy));assert.equal(doc.kind,'controller');assert.equal(doc.setup.schema,'vmill-controller/1');});
test('machine projects retain project routing and embedded controller setup',()=>{const doc=readDocument(JSON.stringify({schema:7,mounts:[],controller_setup:example}));assert.equal(doc.kind,'project');assert.equal(doc.project.schema,7);assert.equal(doc.setup.channels[0].id,1);});
test('native CAM projects without controller setup retain routing',()=>{const doc=readDocument('{"schema":"vmill-cam/1","machine":{}}');assert.equal(doc.kind,'project');assert.equal(doc.setup,null);});
test('invalid file types and malformed setups produce descriptive errors',()=>{assert.throws(()=>readDocument('{}'),/Unrecognized JSON/);assert.throws(()=>readDocument('{"schema":"vmill-controller/99"}'),/Unsupported VMill file schema/);assert.throws(()=>controllerSetup({...example,channels:[{}]}),/Invalid controller channel/);});
test('UTF-8 BOM from exported text is accepted',()=>{assert.equal(readDocument('\uFEFF'+JSON.stringify(example)).kind,'controller');});


test('bundled 791-line browser project uses its format tag instead of the colliding numeric schema',()=>{const source=fs.readFileSync(new URL('../examples/lathe-project-v06.json',import.meta.url),'utf8');const doc=readDocument(source);assert.equal(doc.kind,'project');assert.equal(doc.project.format,'vmill.project/0.6');assert.equal(doc.project.schema,1);});
test('unknown legacy versions and ambiguous incomplete numeric schemas are rejected explicitly',()=>{assert.throws(()=>readDocument('{"format":"vmill.project/9","schema":1,"machine":{}}'),/Unsupported legacy browser/);assert.throws(()=>readDocument('{"schema":1,"machine":{}}'),/mounts are missing/);});
