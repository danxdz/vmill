// Display-only tie break for coplanar live-stock / final-result surfaces.
// Fixed-function polygonOffset is unreliable with explicit logarithmic depth.
export function stockDepthPriority(material){
 material.onBeforeCompile=shader=>{shader.fragmentShader=shader.fragmentShader.replace('#include <logdepthbuf_fragment>',`#include <logdepthbuf_fragment>
 #if defined( USE_LOGARITHMIC_DEPTH_BUFFER )
 gl_FragDepth = max(0.0, gl_FragDepth - 0.000002);
 #else
 gl_FragDepth = max(0.0, gl_FragCoord.z - 0.000002);
 #endif`)};
 material.customProgramCacheKey=()=> 'stock-reference-depth-priority-v1';
 return material;
}
