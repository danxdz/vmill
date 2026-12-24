// Offline, non-destructive upgrade of an existing standalone Dossier.html.
const fs=require('node:fs'),path=require('node:path');
try {
 const input=process.argv[2];if(!input)throw Error('Usage: node Upgrade-Workshop-Dossier.js "C:\\path\\Dossier.html"');
 const full=path.resolve(input),src=fs.readFileSync(full,'utf8'),re=/<script type="application\/json" id="dossier-data">([\s\S]*?)<\/script>/g,matches=[...src.matchAll(re)];
 if(matches.length!==1)throw Error('Expected exactly one Workshop dossier payload.');
 const data=JSON.parse(matches[0][1]);if(!Array.isArray(data.entries)||!Array.isArray(data.tools)||!Array.isArray(data.operations))throw Error('Invalid Workshop dossier payload.');
 // Keep the original export version and the complete payload, including prepared views.
 // Escape literal HTML-significant characters; no schema migration or evidence fabrication.
 const payload=matches[0][1].replace(/[<>&]/g,c=>({'<':'\\u003c','>':'\\u003e','&':'\\u0026'}[c]));
 if(data.geometry_pipeline!=='step_only')throw Error('Legacy dossier: re-export native STEP first.');const dir=path.join(__dirname,'Documentation');let html=fs.readFileSync(path.join(dir,'Dossier.template.html'),'utf8');
 for(const [tag,file] of [['MOUNT_ENGINE','MountingEngine.js'],['CUTTING_ROLES','CuttingRoles.js']])html=html.replace('__TSM_'+tag+'__',()=>fs.readFileSync(path.join(dir,file),'utf8'));
 const assets={'pv-three-b64':'three.module.min.js','pv-room-b64':'RoomEnvironment.js','pv-occ-b64':'occt-import-js.js','pv-wasm-b64':'occt-import-js.wasm'};html=html.replace('__TSM_RENDER_ASSETS__',()=>Object.entries(assets).map(([id,f])=>`<script type="application/octet-stream" id="${id}">${fs.readFileSync(path.join(dir,'RenderVendor',f)).toString('base64')}</script>`).join('\n'));
 html=html.replace('__TSM_DOSSIER_DATA__',()=>payload);
 const output=path.join(path.dirname(full),path.basename(full,path.extname(full))+'-viewer-v9.19.95.html');fs.writeFileSync(output,html,{encoding:'utf8',flag:'wx'});console.log('Created: '+output+'\nOriginal untouched. Source export version retained.');
} catch(e){console.error(e.message);process.exitCode=1;}
