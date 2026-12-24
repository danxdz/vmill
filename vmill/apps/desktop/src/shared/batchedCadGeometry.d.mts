import type {BufferGeometry} from 'three';
import type {Face} from '../types';
export function batchedCadGeometry(faces:Face[],colorForFace:(face:Face)=>string|number):BufferGeometry;
