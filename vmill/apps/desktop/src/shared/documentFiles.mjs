// Shared file dispatch for the project and controller pickers.
const object=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
export function controllerSetup(value){
 if(!object(value)||!Array.isArray(value.channels)||value.channels.length<1||value.channels.length>8||!object(value.files)||!object(value.macros))throw Error('Invalid controller setup: expected channels, files and macros.');
 if(value.schema!==undefined&&value.schema!=='vmill-controller/1')throw Error('Unsupported controller setup schema.');
 for(const channel of value.channels){
  if(!object(channel)||!Number.isInteger(channel.id)||typeof channel.source!=='string'||!Array.isArray(channel.axes)||!Array.isArray(channel.tools)||!object(channel.offsets))throw Error('Invalid controller channel: expected id, source, axes, tools and offsets.');
  for(const axis of channel.axes)if(!object(axis)||typeof axis.name!=='string'||typeof axis.target!=='string'||!['min','max','position'].every(k=>Number.isFinite(axis[k]))||typeof axis.rotary!=='boolean')throw Error('Invalid controller axis definition.');
  for(const tool of channel.tools)if(!object(tool)||!Number.isInteger(tool.slot)||!Number.isFinite(tool.radius)||!Number.isFinite(tool.length))throw Error('Invalid controller tool definition.');
 }
 if(!Object.values(value.files).every(v=>typeof v==='string')||!Object.values(value.macros).every(v=>typeof v==='string'))throw Error('Controller files and macros must contain text.');
 if(value.backup_program!==undefined&&(typeof value.backup_program!=='string'||!Object.hasOwn(value.files,value.backup_program)))throw Error('Selected backup program is missing.');
 if(value.max_seconds!==undefined&&!Number.isFinite(value.max_seconds))throw Error('Invalid controller preview duration.');
 return {...value,schema:'vmill-controller/1'};
}
export function readDocument(source){
 const data=JSON.parse(source.replace(/^\uFEFF/,''));
 if(!object(data))throw Error('Expected a VMill project or controller setup object.');
 if(data.schema==='vmill-controller/1'||(data.schema===undefined&&Array.isArray(data.channels)&&data.mounts===undefined&&data.machine===undefined))return {kind:'controller',setup:controllerSetup(data)};
 if(typeof data.format==='string'&&data.format.startsWith('vmill.project/')){
  if(data.format!=='vmill.project/0.6'||data.schema!==1)throw Error('Unsupported legacy browser project version: '+data.format);
  if(!object(data.machine)||!Array.isArray(data.machine.components))throw Error('Invalid legacy browser machine: components are missing.');
  return {kind:'project',project:data,setup:data.controller_setup==null?null:controllerSetup(data.controller_setup)};
 }
 if(Number.isInteger(data.schema)&&data.schema>=1&&data.schema<=7&&!Array.isArray(data.mounts))throw Error('This file is not a desktop machine project: mounts are missing. Older browser projects require format vmill.project/0.6.');
 if(data.schema==='vmill-cam/1'||(Number.isInteger(data.schema)&&data.schema>=1&&data.schema<=7))return {kind:'project',project:data,setup:data.controller_setup==null?null:controllerSetup(data.controller_setup)};
 if(data.schema===undefined)throw Error('Unrecognized JSON file: expected a VMill machine project or controller setup.');
 throw Error('Unsupported VMill file schema: '+String(data.schema));
}
