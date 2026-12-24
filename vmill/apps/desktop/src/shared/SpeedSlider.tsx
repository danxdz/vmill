export function SpeedSlider({speed,onChange}:{speed:number;onChange:(speed:number)=>void}){
 const label=speed>=10?`${Number(speed.toFixed(1))}x`:`${Math.round(speed*100)}%`;
 return <label className="speed-slider" title="Playback and jog speed override"><span>Speed</span><input aria-label="Machine speed override" type="range" min="-1" max="3" step="0.01" value={Math.log10(speed)} onChange={e=>onChange(10**Number(e.target.value))}/><output>{label}</output><button type="button" title="Reset speed to 100%" onClick={()=>onChange(1)}>100%</button></label>;
}
