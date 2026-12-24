#!/usr/bin/env node
/** Build one completely offline, self-contained interactive machining document.
 * Uses the existing desktop project's Vite/Three.js installation. No CDN.
 */
import {readFile,mkdir,writeFile} from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {normalize,fromSnapshot} from './data.mjs';
const base=path.dirname(fileURLToPath(import.meta.url));
function arg(key){const i=process.argv.indexOf(key);return i>=0?process.argv[i+1]:null;}
const input=arg('--input')||process.argv.find((x,i)=>i>1&&!x.startsWith('-')&&process.argv[i-1]!=='--out'&&process.argv[i-1]!=='--assets');
if(!input||process.argv.includes('--help')){
 console.log('Usage: node docs/build.mjs --input docs/examples/op10-demo.json [--out output/OP10.html]');
 console.log('       node docs/build.mjs --input snapshot.json --assets cad-assets.json --out output/Machine.html');
 process.exit(input?0:1);
}
const infile=path.resolve(input),output=path.resolve(arg('--out')||path.join(path.dirname(infile),path.basename(infile,path.extname(infile))+'.html'));
let source;try{source=JSON.parse(await readFile(infile,'utf8'));}catch(e){console.error('Cannot open document source:',e.message);process.exit(2);}
let doc;
try{
 if(source.schema==='vmill-docs-1')doc=normalize(source);
 else if(Array.isArray(source.nodes)){const assetsPath=arg('--assets');const assets=assetsPath?JSON.parse(await readFile(path.resolve(assetsPath),'utf8')):{};doc=fromSnapshot(source,assets);}
 else throw new Error('Unsupported input. Supply a vmill-docs-1 document or a VMill machine snapshot. Project-export JSON is not a kinematic snapshot.');
 const size=Buffer.byteLength(JSON.stringify(doc));if(size>70*1024*1024)throw new Error('Document data exceeds 70 MB');
}catch(e){console.error('Document validation:',e.message);process.exit(3);}
let js;
try{
 // A deterministic bundle using the existing Vite and three dependencies of VMill.
 const {build}=await import('vite');
 const result=await build({configFile:false,root:path.resolve(base,'..'),logLevel:'error',base:'./',build:{write:false,emptyOutDir:false,minify:'esbuild',sourcemap:false,lib:{entry:path.join(base,'viewer.js'),formats:['iife'],name:'VMillOfflineDocs',fileName:'viewer'},rollupOptions:{output:{inlineDynamicImports:true}}}});
 const outputs=Array.isArray(result)?result.flatMap(x=>x.output):result.output;
 const bundles=outputs.filter(x=>x.type==='chunk');if(bundles.length!==1)throw new Error('Expected exactly one offline JS bundle');js=bundles[0].code;
 if(/import\s*(?:\(|[\s{*])|https?:\/\//.test(js.slice(0,200)))throw new Error('Viewer was not bundled for offline use');
}catch(e){console.error('3D bundle failed (run npm install in apps/desktop only if dependencies are missing):',e.message);process.exit(4);}
const css=await readFile(path.join(base,'style.css'),'utf8');
const serialized=JSON.stringify(doc).replace(/</g,'\\u003c').replace(/\u2028/g,'\\u2028').replace(/\u2029/g,'\\u2029');
const safeJs=js.replace(/<\/script/gi,'<\\/script');
const html=`<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="color-scheme" content="dark"><title>${doc.meta.title.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/"/g,'&quot;')} — VMill Docs</title><style>${css}</style></head>
<body><div class="app" role="application" aria-label="VMill 3D machining document">
<header class="top">
 <div class="brand"><div class="mark" aria-hidden="true">V</div><div><strong>VMill <span style="color:#7fe0ee">/ Docs</span></strong><small>Interactive machining documentation</small></div></div>
 <div class="meta"><div><label>Reference</label><b id="document-ref"></b></div><div><label>Revision</label><b id="document-revision"></b></div><div><label>Source</label><b id="document-origin"></b></div></div>
</header>
<div class="layout">
 <aside class="sidebar" aria-label="Machining operations"><div class="side-head"><div class="eyebrow">Process navigator</div><h2 id="document-title"></h2><p>Select an operation to highlight the tool and show its control point.</p></div><input id="search" class="search" type="search" placeholder="Find operation or tool…" aria-label="Search operations"><div id="setup-filters" class="setuprow" role="group" aria-label="Setup filter"></div><nav id="operation-list" class="operation-list" aria-label="Operation list"></nav></aside>
 <main class="viewarea" aria-label="Interactive 3D scene">
 <div id="canvas" class="canvas-wrap"></div><div id="no-geometry" class="no-geometry"><div><h2>No geometry supplied</h2><p>Add tessellated CAD faces or basic components in the document source to enable 3D viewing.</p></div></div><div id="error" role="alert"></div>
 <div class="viewtop"><div class="viewer-tag">3D SCENE <span style="opacity:.6;padding:0 6px">·</span> <span id="object-caption">Click a component to inspect</span></div><div class="camera-actions" role="toolbar" aria-label="Camera"><button id="camera-iso" class="active">Isometric</button><button id="camera-front">Front</button><button id="camera-top">Top</button><button id="camera-fit">Fit</button><button id="toggle-explode" title="Visual exploded view">Explode</button></div></div>
 <div class="viewbottom"><div class="controls-hint"><strong>Drag</strong> free rotate &nbsp;·&nbsp; <strong>Alt + drag</strong> roll &nbsp;·&nbsp; <strong>Wheel</strong> zoom to cursor &nbsp;·&nbsp; <strong>Right drag</strong> pan</div><details class="layers-menu"><summary>Layers</summary><div class="layers" aria-label="Visibility controls"><label><input id="layer-workpiece" type="checkbox" checked> Part</label><label><input id="layer-fixture" type="checkbox" checked> Fixture</label><label><input id="layer-chuck" type="checkbox" checked> Chuck</label><label><input id="layer-tool" type="checkbox" checked> Tool</label><label><input id="layer-holder" type="checkbox" checked> Holder</label><label><input id="layer-machine" type="checkbox" checked> Machine</label><label><input id="layer-other" type="checkbox" checked> Other</label><label><input id="toggle-points" type="checkbox" checked> Points</label></div></details></div>
 </main>
 <aside class="right" aria-label="Operation and tool details"><div><div class="panel-kicker">Selected operation / component</div><h2 id="selected-title"></h2><p id="selected-kind" class="muted"></p></div><div class="separator"></div><div id="tool-panel"><h3>Tool assignment</h3><div class="toolname"><div class="toolicon">⌁</div><div><b id="detail-tool"></b><small id="detail-tool-number"></small></div></div></div><div><h3 style="margin-bottom:10px">Control point</h3><div class="control-card"><div><small>Point used</small><b id="detail-point"></b></div><div style="text-align:right"><small>Diameter / radius</small><span id="detail-diameter"></span></div></div></div><div><h3>Machining parameters</h3><div id="properties"></div></div><div><h3>Operator notes</h3><p class="note" id="operation-note"></p></div><div class="separator"></div><div><div class="action-stack"><button id="btn-png" class="primary">Save view PNG</button><button id="btn-print">Print / PDF</button><button id="btn-csv">Operations CSV</button><button onclick="document.getElementById('document-note').hidden=!document.getElementById('document-note').hidden">About data</button></div></div><div class="warn" id="document-note" hidden><span id="doc-note"></span><p style="margin-bottom:0">Interactive 3D is tessellated visualization, not an inspection instrument. Verify CAM settings against the released NC program and approved setup sheets.</p></div></aside>
</div><footer class="status"><span><i class="status-dot"></i> Offline HTML · Three.js · <span id="footer-units"></span></span><b>VMill / Docs</b></footer></div>
<h1 class="print-title" id="print-title"></h1>
<script>window.__VMILL_DOCUMENT__=${serialized};</script>
<script>${safeJs}</script>
</body></html>`;
await mkdir(path.dirname(output),{recursive:true});await writeFile(output,html,'utf8');
const meg=(Buffer.byteLength(html)/1048576).toFixed(2);console.log(`VMill Docs ready: ${output} (${meg} MB, ${doc.parts.length} components, ${doc.operations.length} operations, offline)`);
