// Display roles use node identities, never translated labels or parent visibility.
export function displayRoles(machine,data){
 const nodes=machine?.nodes??[],ids=new Set(nodes.map(n=>n.id)),tools=new Set(),holders=new Set();
 const add=(set,id)=>{if(typeof id==='string'&&ids.has(id))set.add(id)};
 if(machine?.profile==='native-cam'){
  const mounting=data?.mounting??{};
  for(const t of mounting.tools??[]){add(tools,t.native_key);add(tools,`mounted:${t.native_key}`)}
  for(const t of data?.tools??[])for(const asset of [t.cam_geometry_asset,t.asset])for(const id of data?.asset_nodes?.[asset]??[])add(tools,id);
  for(const h of mounting.holders??[])if(h.roles?.includes('toolholder')){add(holders,h.native_key);add(holders,`mounted:${h.native_key}`)}
 }else{
  for(const tip of machine?.tips??[])add(tools,tip.id);
  for(const n of nodes){
   if(['tool-demo','tool-tip'].includes(n.id)||/^tool-\d+$/.test(n.id))add(tools,n.id);
   if(n.id==='tool-mount'||/^holder-\d+$/.test(n.id))add(holders,n.id);
  }
  // The milling demonstration stores the visible holder cylinder on spindle;
  // tool-mount is only a 0.1 mm placement node. Do not apply this to native machines.
  if(machine?.profile==='mill-demo')add(holders,'spindle');
 }
 // An assembly exported as one asset stays together under Tools.
 for(const id of tools)holders.delete(id);
 // Inherit only the nearest explicit role. Hiding a holder never hides an
 // independently identified cutter mounted below it (world transforms persist).
 const explicitTools=new Set(tools),explicitHolders=new Set(holders),byId=new Map(nodes.map(n=>[n.id,n]));
 for(const n of nodes){let id=n.id;const seen=new Set();while(id&&!seen.has(id)){
  seen.add(id);
  if(explicitTools.has(id)){tools.add(n.id);break}
  if(explicitHolders.has(id)){holders.add(n.id);break}
  id=byId.get(id)?.parent;
 }}
 return {tools:[...tools],holders:[...holders]};
}
