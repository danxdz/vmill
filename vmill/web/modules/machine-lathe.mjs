import {createLathe,jog,setMount,indexTurret,validate,getPose} from '../core.mjs';
export const machineLatheModule=Object.freeze({
 id:'machine.lathe-slant45',apiVersion:1,kind:'machine',version:'0.6.0',
 description:'45° lathe · X diameter · Z longitudinal · indexed turret',
 capabilities:['kinematics.xy-radius','jog.xz','mount-edit','turret-index'],
 create:createLathe,jog,setMount,indexTurret,validate,getPose
});
