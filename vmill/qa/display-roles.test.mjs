import test from 'node:test';
import assert from 'node:assert/strict';
import {displayRoles} from '../apps/desktop/src/shared/displayRoles.mjs';
test('holder descendants inherit display style while a mounted cutter keeps its own controls',()=>{
 const machine={profile:'native-cam',nodes:[{id:'machine'},{id:'holder',parent:'machine'},{id:'holder-face',parent:'holder'},{id:'mounted:cutter',parent:'holder'},{id:'insert',parent:'mounted:cutter'}]};
 const d={mounting:{tools:[{native_key:'cutter'}],holders:[{native_key:'holder',roles:['toolholder']},{native_key:'machine',roles:['magazine']} ]}};
 const roles=displayRoles(machine,d);
 assert.deepEqual(roles.tools,['mounted:cutter','insert']);assert.deepEqual(roles.holders,['holder','holder-face']);
});
test('native combined assets remain together, and missing identities never select machine geometry',()=>{
 const machine={profile:'native-cam',nodes:[{id:'machine'},{id:'assembly',parent:'machine'}]};
 const roles=displayRoles(machine,{tools:[{cam_geometry_asset:'cam-tool'}],asset_nodes:{'cam-tool':['assembly','missing']},mounting:{holders:[{native_key:'absent',roles:['toolholder']}]}});
 assert.deepEqual(roles,{tools:['assembly'],holders:[]});
 assert.deepEqual(displayRoles(null,null),{tools:[],holders:[]});
});

test('milling example holder cylinder is controlled independently from its cutter',()=>{
 const nodes=[{id:'z-slide'},{id:'spindle',parent:'z-slide'},{id:'tool-mount',parent:'spindle'},{id:'tool-demo',parent:'tool-mount'},{id:'tool-tip',parent:'tool-mount'}];
 const roles=displayRoles({profile:'mill-demo',nodes,tips:[{id:'tool-demo'}]},null);
 assert.ok(roles.holders.includes('spindle'));assert.ok(roles.holders.includes('tool-mount'));
 assert.ok(!roles.holders.includes('tool-demo'));assert.ok(!roles.holders.includes('z-slide'));
 assert.ok(roles.tools.includes('tool-demo'));
 const native=displayRoles({profile:'native-cam',nodes},null);assert.ok(!native.holders.includes('spindle'));
});
