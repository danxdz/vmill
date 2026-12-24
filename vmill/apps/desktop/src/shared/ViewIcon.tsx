import type {ReactNode} from 'react';
const paths:Record<string,ReactNode>={
 edges:<><path d="m12 2 9 5v10l-9 5-9-5V7zM3 7l9 5 9-5M12 12v10"/><circle cx="12" cy="2" r="1"/><circle cx="3" cy="17" r="1"/><circle cx="21" cy="17" r="1"/></>,
 settings:<><path d="M4 6h16M4 12h16M4 18h16"/><path d="M8 3v6M16 9v6M10 15v6"/></>,
 play:<path d="m7 4 14 8-14 8z"/>,
 pause:<path d="M8 4v16M16 4v16"/>,
 stop:<path d="M5 5h14v14H5z"/>,
 rewind:<><path d="M5 4v16m14-16L7 12l12 8z"/></>,
 step:<><path d="m5 4 12 8-12 8zM20 4v16"/></>,
 camera:<><path d="M3 7h4l2-3h6l2 3h4v13H3z"/><circle cx="12" cy="13" r="4"/></>,
 cube:<><path d="m12 2 9 5v10l-9 5-9-5V7zM3 7l9 5 9-5M12 12v10"/></>,
 fit:<><path d="M9 3H3v6m12-6h6v6M3 15v6h6m12-6v6h-6"/><path d="M8 8h8v8H8z"/></>,
 select:<path d="m5 3 14 9-7 1-3 7z"/>,
 eye:<><path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/></>,
 hide:<><path d="m3 3 18 18M10 5h2c6 0 10 7 10 7l-3 4M6 6 2 12s4 7 10 7l4-1"/></>,
 fade:<><circle cx="12" cy="12" r="9"/><path d="M12 3v18M6 6l6 6-6 6"/></>,
 axes:<><path d="M6 18h15M6 18V3M6 18l9-9M18 15l3 3-3 3M3 6l3-3 3 3"/></>,
 palette:<><path d="M12 3a9 9 0 1 0 0 18h2a2 2 0 0 0 0-4h-1a2 2 0 0 1 0-4h5c5 0 3-10-6-10z"/><path d="M7 8h.01M12 6h.01M17 8h.01M6 13h.01"/></>,
 speed:<><path d="M4 19a10 10 0 1 1 16 0M12 13l5-6"/><circle cx="12" cy="13" r="2"/></>,
 isolate:<><path d="M8 3H3v5m13-5h5v5M3 16v5h5m13-5v5h-5M8 8h8v8H8z"/></>,
};
export function ViewIcon({name}:{name:string}){return <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">{paths[name]??paths.cube}</svg>}
