// VMill browser module registry v1. Uses explicit registration; no eval/dynamic arbitrary plugins.
export class ModuleRegistry {
  constructor(){this.map=new Map();this.active=new Map();this.apiVersion=1;}
  register(module){
    if(!module || typeof module.id!=='string' || !/^[a-z][a-z0-9.-]*$/.test(module.id)) throw Error('Invalid module ID');
    if(module.apiVersion!==this.apiVersion) throw Error('Incompatible module API '+module.id);
    if(!['machine','geometry','nc','cam','simulator','workbench'].includes(module.kind))throw Error('Invalid module kind');
    if(this.map.has(module.id))throw Error('Duplicate module '+module.id);
    if(!Array.isArray(module.capabilities))throw Error('Module capabilities missing');
    this.map.set(module.id,Object.freeze(module));
    if(!this.active.has(module.kind))this.active.set(module.kind,module.id);
  }
  list(){return [...this.map.values()].map(m=>({id:m.id,kind:m.kind,version:m.version,description:m.description,capabilities:m.capabilities}));}
  get(id){return this.map.get(id);}
  use(kind,id){const p=this.get(id);if(!p||p.kind!==kind)throw Error(`Unsupported ${kind} provider: ${id}`);this.active.set(kind,id);return p;}
  activeModule(kind){return this.map.get(this.active.get(kind));}
  activeId(kind){return this.active.get(kind);}
}
