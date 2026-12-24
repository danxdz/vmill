// Explicit offline benchmark: node qa/stock-resolution-bench.mjs imports/material-example-samples.json 0.01
import {readFileSync} from 'node:fs';
import {HeightfieldStock} from '../apps/desktop/src/workbenches/simulation/heightfieldStock.mjs';
const [file,grid]=process.argv.slice(2);if(!file||!grid)throw Error('Provide cutting samples JSON and cell size in mm');
const samples=JSON.parse(readFileSync(file,'utf8')),cell=Number(grid),start=performance.now();
const stock=new HeightfieldStock({size:[80,60,20],center:[0,0,-10],cell},samples),allocated=performance.now();
console.log(JSON.stringify({phase:'allocated',cell,cells:stock.nx*stock.ny,ms:allocated-start}));
stock.seek(samples.at(-1).time);const cut=performance.now();console.log(JSON.stringify({phase:'cut',ms:cut-allocated}));
const mesh=stock.mesh(),end=performance.now();
const at=(x,y)=>stock.heights[Math.floor((y-stock.y0)/stock.dy)*stock.nx+Math.floor((x-stock.x0)/stock.dx)];
const result={cell,cells:stock.nx*stock.ny,allocate_ms:allocated-start,cut_ms:cut-allocated,mesh_ms:end-cut,total_ms:end-start,triangles:mesh.indices.length/3,removed:mesh.before-mesh.after,zCenter:at(0,0),zPocket:at(15,0),zSurface:at(-30,20),peak_rss_mb:process.resourceUsage().maxRSS/1024};
console.log(JSON.stringify(result));if(result.zCenter!==-20||result.zPocket!==-14||result.zSurface!==-8)throw Error('Incorrect example depths');
