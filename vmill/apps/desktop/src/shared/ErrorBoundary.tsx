import {Component,type ReactNode} from 'react';
export class ErrorBoundary extends Component<{label:string;children:ReactNode},{error:string|null}>{
 state={error:null as string|null};
 static getDerivedStateFromError(error:unknown){return {error:String(error)}}
 render(){return this.state.error?<div className="empty" role="alert"><div><b>{this.props.label} failed</b><p>{this.state.error}</p><button onClick={()=>this.setState({error:null})}>Retry module</button> <button onClick={()=>window.location.reload()}>Reload</button></div></div>:this.props.children;}
}
