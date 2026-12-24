import {parseNC} from '../core.mjs';
export const ncBasicModule=Object.freeze({
 id:'nc.lathe-basic',apiVersion:1,kind:'nc',version:'0.6.0',
 description:'Strict G0/G1 X/Z simulation subset (not FANUC/Siemens production interpreter)',
 capabilities:['g0','g1','g20','g21','g90','g91','m2','m30'],
 parse:parseNC
});
