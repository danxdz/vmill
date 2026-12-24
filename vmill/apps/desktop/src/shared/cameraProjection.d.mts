import type {Camera,PerspectiveCamera,OrthographicCamera,Vector3} from 'three';
export function projectCamera(camera:Camera,target:Vector3,mode:'perspective'|'orthographic',aspect:number):PerspectiveCamera|OrthographicCamera;
export function resizeOrthographic(camera:Camera,aspect:number):void;
