import type {Triple} from '../types';
const names:Record<string,string>={base:'Bed',headstock:'Headstock',spindle:'Main spindle',chuck:'Chuck',saddle:'Z saddle',cross:'X slide','turret-support':'Turret support','turret-frame':'Turret mount',turret:'Turret'};
export const name=(id:string)=>names[id]??id.replace(/^(part|station|holder|tool)-(\d+)$/i,(_,k,n)=>(k==='station'?'Pocket':k[0].toUpperCase()+k.slice(1))+' '+n);
export const fmt=(n:number)=>Number(n.toFixed(3)).toString();
export function triple(v:string[]):Triple{if(v.some(x=>!x.trim()||!Number.isFinite(Number(x))))throw Error('Enter three finite coordinates');return v.map(Number) as Triple;}
export function download(content:string){const url=URL.createObjectURL(new Blob([content],{type:'application/json'}));const a=document.createElement('a');a.href=url;a.download='vmill-project.json';a.click();setTimeout(()=>URL.revokeObjectURL(url),2000);}
