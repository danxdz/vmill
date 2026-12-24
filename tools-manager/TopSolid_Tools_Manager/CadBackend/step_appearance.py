"""Recover uniform solid colors from XCAF into existing STEP mesh caches.
Read-only STEP; never replace existing explicit per-face colors. Only match
one-to-one solid and mesh envelopes in the original assembly frame (0.15 mm).
Ambiguity or unsupported style leaves the original cache unchanged.
"""
import argparse, base64, hashlib, json, os, re, subprocess, sys, tempfile
from pathlib import Path

def inspect_step(path):
    from OCP.STEPCAFControl import STEPCAFControl_Reader
    from OCP.TDocStd import TDocStd_Document
    from OCP.TCollection import TCollection_ExtendedString
    from OCP.XCAFDoc import XCAFDoc_DocumentTool,XCAFDoc_ColorGen,XCAFDoc_ColorSurf
    from OCP.TDF import TDF_LabelSequence,TDF_Label
    from OCP.TDataStd import TDataStd_Name
    from OCP.Quantity import Quantity_Color
    from OCP.TopAbs import TopAbs_SOLID,TopAbs_FACE
    from OCP.TopExp import TopExp_Explorer
    from OCP.BRepBndLib import BRepBndLib
    from OCP.Bnd import Bnd_Box
    from OCP.TopLoc import TopLoc_Location
    doc=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'))
    reader=STEPCAFControl_Reader();reader.SetColorMode(True);reader.SetNameMode(True)
    if int(reader.ReadFile(str(path)))!=1 or not reader.Transfer(doc): raise ValueError('STEP transfer failed')
    st=XCAFDoc_DocumentTool.ShapeTool_s(doc.Main());ct=XCAFDoc_DocumentTool.ColorTool_s(doc.Main());roots=TDF_LabelSequence();st.GetFreeShapes(roots)
    rows=[]
    def label_name(label):
        a=TDataStd_Name();return a.Get().ToExtString() if label.FindAttribute(TDataStd_Name.GetID_s(),a) else ''
    def color(label):
        if label.IsNull():return None
        c=Quantity_Color()
        for ty in (XCAFDoc_ColorSurf,XCAFDoc_ColorGen):
            if ct.GetColor_s(label,ty,c):
                return '#'+''.join(f'{round(255*max(0,min(1,12.92*x if x<=.0031308 else 1.055*x**(1/2.4)-.055))):02x}' for x in (c.Red(),c.Green(),c.Blue()))
        return None
    def walk(l,loc,ancestors,inherited=None,depth=0):
        if depth>20:raise ValueError('Assembly nesting too deep')
        name=label_name(l);p=ancestors+[name] if name else ancestors
        col=color(l) or inherited;seq=TDF_LabelSequence()
        if st.IsReference_s(l):
            rr=TDF_Label();st.GetReferredShape_s(l,rr);walk(rr,loc.Multiplied(st.GetLocation_s(l)),p,col,depth+1)
        elif st.IsAssembly_s(l):
            st.GetComponents_s(l,seq)
            for i in range(1,seq.Length()+1):walk(seq.Value(i),loc,p,col,depth+1)
        else:
            sh=st.GetShape_s(l);ex=TopExp_Explorer(sh,TopAbs_SOLID);i=0
            while ex.More():
                i+=1;solid=ex.Current();sl=TDF_Label();found=st.FindSubShape(l,solid,sl);solid_col=(color(sl) if found else None) or col
                b=Bnd_Box();BRepBndLib.AddOptimal_s(solid.Moved(loc),b,False,False);bounds=list(b.Get());faces=TopExp_Explorer(solid,TopAbs_FACE);fc=[]
                while faces.More():
                    fl=TDF_Label();ok=st.FindSubShape(l,faces.Current(),fl);fc.append((color(fl) if ok else None) or solid_col);faces.Next()
                uniform=fc[0] if fc and fc[0] and len(set(fc))==1 else None
                rows.append(dict(path=p,solid=i,bounds=bounds,color=uniform,face_count=len(fc)))
                ex.Next()
    for i in range(1,roots.Length()+1):walk(roots.Value(i),TopLoc_Location(),[])
    return rows,doc,reader,st,ct

def recover(payload):
    import numpy as np
    report=[];done=set();cache=payload.get('step_cache',{})
    for e in payload.get('entries',[]):
        if e.get('group')!='Tools' or not e.get('step_data'):continue
        raw=base64.b64decode(e['step_data']);sha=hashlib.sha256(raw).hexdigest();k=sha+':occt-tsm89-1:single'
        if k in done or k not in cache:continue
        done.add(k);m=cache[k];rec={'asset':e['id'],'sha256':sha,'recovered_triangles':0}
        try:
            with tempfile.TemporaryDirectory() as td:
                p=Path(td)/'source.stp';p.write_bytes(raw)
                r=subprocess.run([sys.executable,str(Path(__file__).resolve()),'--worker',str(p)],capture_output=True,text=True,timeout=45)
                if r.returncode:raise ValueError('XCAF worker failed: '+str(r.returncode))
                solids=json.loads(r.stdout.splitlines()[-1])
            v=np.frombuffer(base64.b64decode(m['v']),'<f4').reshape(-1,3);f=np.frombuffer(base64.b64decode(m['f']),'<u4');groups={}
            for rr in m['ranges']:groups.setdefault(rr.get('component','all'),[]).append(rr)
            candidates={}
            for g,ranges in groups.items():
                ids=np.concatenate([f[r['start']:r['start']+r['length']] for r in ranges]);p=v[ids];box=np.r_[p.min(axis=0),p.max(axis=0)];candidates[g]=[i for i,s in enumerate(solids) if max(abs(box-np.array(s['bounds'])))<=.15]
            rec['solids']=len(solids);rec['mesh_components']=len(groups);rec['matches']=[]
            for g,ids in candidates.items():
                if len(ids)!=1 or sum(ids[0] in x for x in candidates.values())!=1:continue
                s=solids[ids[0]];label=(re.sub(r'\s*<\d+>$','',s['path'][-2]) if len(s['path'])>2 else s['path'][-1] if s['path'] else 'Solide')+' · solide '+str(s['solid']);changed=0
                for rr in groups[g]:
                    rr['componentLabel']=label;rr['componentPath']=s['path'];rr['cadSolid']=s['solid']
                    if not rr.get('native') and s['color']:
                        rr.update(color=s['color'],native=True,colorSource='STEP XCAF uniform solid / unique envelope');changed+=rr['length']//3
                rec['matches'].append(dict(mesh=g,label=label,path=s['path'],color=s['color'],triangles_recovered=changed));rec['recovered_triangles']+=changed
            m['colored']=sum(r['length']//3 for r in m['ranges'] if r.get('native'));rec['status']='matched' if len(rec['matches'])==len(groups)==len(solids) else 'partial / unresolved'
        except Exception as exc:rec['status']=str(exc)
        report.append(rec)
    payload['step_appearance_audit']=report
    return report

def main():
    p=argparse.ArgumentParser();p.add_argument('input');p.add_argument('--out');p.add_argument('--worker',action='store_true');a=p.parse_args()
    if a.worker:
        keep=inspect_step(a.input);print(json.dumps(keep[0],ensure_ascii=True),flush=True);os._exit(0) # isolate native XCAF teardown issues
    src=Path(a.input);dest=Path(a.out) if a.out else src
    data=json.loads(src.read_text(encoding='utf-8-sig'));report=recover(data)
    tmp=dest.with_name(dest.name+'.appearance.tmp');tmp.write_text(json.dumps(data,ensure_ascii=True,separators=(',',':')),encoding='utf-8');os.replace(tmp,dest)
    print(json.dumps(report,ensure_ascii=True))
if __name__=='__main__':main()
