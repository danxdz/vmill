import {useState,type ReactNode} from 'react';
import type {Node,FixedMate} from '../../types';
import {name} from '../../shared/editorUtils';
type Action='rename'|'duplicate'|'hide'|'lock'|'export-kit'|'remove';
type Props={nodes:Node[];selected:string;mates?:FixedMate[];onSelect:(id:string)=>void;onAction:(action:Action,id:string)=>void;onReparent:(id:string,parent:string)=>void};
/** One tree owns selection, names, drag-parenting and right-click actions. IDs never change on rename. */
export function Tree({nodes,selected,mates=[],onSelect,onAction,onReparent}:Props){
 const [closed,setClosed]=useState<string[]>([]);
 const [menu,setMenu]=useState<{id:string;x:number;y:number}|null>(null);
 const [over,setOver]=useState<string|null>(null);
 const byId=new Map(nodes.map(n=>[n.id,n]));
 const isMated=(id:string)=>mates.some(m=>m.child===id);
 const dynamic=(id:string)=>/^(part|holder|tool)-\d+$/.test(id);
 function render(parent:string|null,depth:number):ReactNode{
  return nodes.filter(n=>n.parent===parent).sort((a,b)=>a.id.localeCompare(b.id,undefined,{numeric:true})).map(n=>{
   const children=nodes.some(c=>c.parent===n.id),expanded=!closed.includes(n.id);
   const canDrag=n.id.startsWith('part-')&&!n.locked&&!isMated(n.id);
   return <div key={n.id}>
    <div className={'tree-row '+(selected===n.id?'selected ':'')+(over===n.id?'drop-target ':'')+(n.hidden?'tree-hidden ':'')}
      style={{paddingLeft:7+depth*11}}
      onDragOver={e=>{if(e.dataTransfer.types.includes('text/plain')){e.preventDefault();setOver(n.id)}}}
      onDragLeave={()=>{if(over===n.id)setOver(null)}}
      onDrop={e=>{e.preventDefault();setOver(null);const id=e.dataTransfer.getData('text/plain');if(id&&id!==n.id)onReparent(id,n.id)}}
      onContextMenu={e=>{e.preventDefault();onSelect(n.id);setMenu({id:n.id,x:Math.min(e.clientX,window.innerWidth-180),y:Math.min(e.clientY,window.innerHeight-255)})}}>
     <button className="twisty" disabled={!children} aria-label="Expand/collapse" onClick={()=>setClosed(old=>expanded?[...old,n.id]:old.filter(x=>x!==n.id))}>{children?(expanded?'▾':'▸'):'·'}</button>
     <button className="tree-pick" draggable={canDrag} onDragStart={e=>{e.dataTransfer.setData('text/plain',n.id);e.dataTransfer.effectAllowed='move'}} onClick={()=>{setMenu(null);onSelect(n.id)}} title={canDrag?'Drag to another parent or right-click for actions':'Right-click for actions'}>
      <span className="obj-icon">{n.id.startsWith('station-')?'◉':n.axis?'↔':n.geometry_uri?'◇':'▣'}</span>
      {n.label||name(n.id)}{n.locked&&<span title="Locked"> 🔒</span>}{n.hidden&&<span title="Hidden"> ◌</span>}
      {dynamic(n.id)&&(isMated(n.id)?<span title="Mated" className="mate-tree-icon"> ◆</span>:null)}
     </button>{n.axis&&<small>{n.axis}</small>}
    </div>{children&&expanded&&render(n.id,depth+1)}
   </div>;
  });
 }
 return <div className="tree-content" onKeyDown={e=>{if(e.key==='Escape')setMenu(null)}}>
  {render(null,0)}
  {menu&&<><button className="context-dismiss" aria-label="Close object menu" onClick={()=>setMenu(null)}/>
   <div className="object-menu" style={{left:menu.x,top:menu.y}} role="menu" aria-label={`Actions for ${byId.get(menu.id)?.label||name(menu.id)}`}>
    {(['rename',...(menu.id.startsWith('part-')?['duplicate']:[]),'hide','lock',...(dynamic(menu.id)?['export-kit']:[]),...(dynamic(menu.id)?['remove']:[])] as Action[]).map(action=><button role="menuitem" key={action} onClick={()=>{onAction(action,menu.id);setMenu(null)}}>
     {action==='hide'?(byId.get(menu.id)?.hidden?'Show':'Hide'):action==='lock'?(byId.get(menu.id)?.locked?'Unlock':'Lock'):action==='rename'?'Rename':action==='duplicate'?'Duplicate':action==='export-kit'?'Save as component kit':'Remove'}
    </button>)}
   </div></>}
 </div>;
}
