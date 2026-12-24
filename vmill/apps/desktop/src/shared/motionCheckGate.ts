import type {Snapshot} from '../types';
// Every motion pose waits for its own answer. UI inspection may still coalesce.
export class MotionCheckGate {
 private waiting=new Map<Snapshot,((ok:boolean)=>void)[]>();
 wait(machine:Snapshot){return new Promise<boolean>(resolve=>{const list=this.waiting.get(machine)??[];list.push(resolve);this.waiting.set(machine,list);});}
 finish(machine:Snapshot,ok:boolean){const list=this.waiting.get(machine);this.waiting.delete(machine);list?.forEach(resolve=>resolve(ok));}
 cancel(){for(const machine of this.waiting.keys())this.finish(machine,false);}
}
