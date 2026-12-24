"""Read visible chamfer TEXT/MTEXT from native ASCII DXF, without extra packages.
These are unbound render candidates, never native annotation dimensions.
"""
from pathlib import Path
import math,re,hashlib
NUM=r'[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)'
PAIR=re.compile(rf'^\s*({NUM})\s*[xX×]\s*({NUM})\s*(?:°|%%[dD])\s*$')

def rendered_chamfers(path):
    p=Path(path);raw=p.read_bytes()
    if len(raw)>20*1024*1024: raise ValueError('DXF exceeds 20 MB text-read limit')
    if raw.startswith(b'AutoCAD Binary DXF'): raise ValueError('Binary DXF not supported')
    try:s=raw.decode('utf-8-sig')
    except UnicodeDecodeError:s=raw.decode('cp1252')
    lines=s.splitlines()
    if len(lines)%2: raise ValueError('Incomplete DXF group pair')
    records=[];kind=None;fields=[]
    for i in range(0,len(lines),2):
        try:code=int(lines[i].strip())
        except ValueError:raise ValueError('Invalid DXF group code')
        value=lines[i+1]
        if code==0:
            if kind is not None:records.append((kind,fields))
            kind=value.strip();fields=[]
        else:fields.append((code,value))
    if kind is not None:records.append((kind,fields))
    section='';texts=[]
    for kind,fields in records:
        d={}
        for c,v in fields:d.setdefault(c,[]).append(v)
        one=lambda c,default='':d.get(c,[default])[0]
        if kind=='SECTION':section=one(2).strip();continue
        if kind=='ENDSEC':section='';continue
        if section!='ENTITIES' or kind not in ('TEXT','MTEXT'):continue
        # Rotated MTEXT with explicit direction needs its own layout implementation.
        if kind=='MTEXT' and 11 in d:continue
        text=''.join(v for c,v in fields if c in (1,3))
        text=text.replace('%%d','°').replace('%%D','°')
        if '\\' in text or '{' in text or '}' in text:continue
        try:
            item=dict(text=text,handle=one(5),x=float(one(10,'nan')),y=float(one(20,'nan')),height=float(one(40,'nan')),rotation=float(one(50,'0')),layer=one(8),layout=one(410),space=one(67,'0'))
        except ValueError:continue
        if not item['handle'] or not all(math.isfinite(item[k]) for k in ('x','y','height','rotation')) or item['height']<=0:continue
        texts.append(item)
    results=[]
    def add(label,size,angle,parts):
        results.append(dict(label=label,size_text_value=size.replace(',','.'),angle_deg=angle.replace(',','.'),handles=[x['handle'] for x in parts],position=[parts[0]['x'],parts[0]['y']],source='native-dxf-rendered-text',status='unbound-render-candidate',annotation_key=None,limits=None))
    for t in texts:
        m=PAIR.fullmatch(t['text'])
        if m:add(t['text'],m[1],m[2],[t]);continue
        if t['text'].strip() not in ('×','x','X'):continue
        rad=math.radians(t['rotation']);ux,uy=math.cos(rad),math.sin(rad)
        sides=[[],[]]
        for v in texts:
            if v is t or any(v[k]!=t[k] for k in ('layer','layout','space')):continue
            if abs((v['rotation']-t['rotation']+180)%360-180)>1:continue
            dx,dy=v['x']-t['x'],v['y']-t['y'];along=dx*ux+dy*uy;cross=-dx*uy+dy*ux
            if abs(cross)>max(t['height'],v['height'])*.2 or abs(along)>max(t['height'],v['height'])*8:continue
            if along<0 and re.fullmatch(NUM,v['text'].strip()):sides[0].append(v)
            if along>0 and re.fullmatch(NUM+r'\s*°',v['text'].strip()):sides[1].append(v)
        if any(len(side)!=1 for side in sides):continue
        left,right=sides[0][0],sides[1][0]
        add(left['text']+' × '+right['text'],left['text'].strip(),right['text'].strip().removesuffix('°').strip(),[left,t,right])
    return dict(schema='tsm-dxf-rendered-chamfers/1',sha256=hashlib.sha256(raw).hexdigest(),candidates=results,texts=texts,note='Visible DXF text only; no native annotation/marker binding, tolerance or inspection requirement inferred.')

def audit_rendered_chamfers(audit,path):
    result=[]
    for doc in audit.get('documents',[]):
        ev=doc.get('rendered_text',{})
        if ev.get('status')!='exported':continue
        # Read only this fixed sibling artifact, tied to the exact read document.
        if ev.get('file')!='Native-drawing.dxf' or ev.get('revision')!=doc.get('revision'):raise ValueError('DXF evidence identity mismatch')
        drawing=Path(path).parent/'Native-drawing.dxf'
        if not drawing.is_file():
            result.append(dict(document=doc['name'],revision=doc['revision'],schema='tsm-dxf-rendered-chamfers/1',status='unavailable',candidates=[],note='Fichier DXF associé absent ; les cotes natives restent disponibles.'))
            continue
        pack=rendered_chamfers(drawing)
        if pack['sha256']!=ev.get('sha256'):raise ValueError('DXF evidence hash mismatch')
        result.append(dict(document=doc['name'],revision=doc['revision'],**pack))
    return result

def table_chamfer_matches(pack, rows):
    """Bind only a complete, uniquely located table using its printed markers.
    This is DXF table-row evidence, not a native annotation-ID relationship.
    Native nonempty values must agree; incomplete/rotated/duplicate tables fail closed.
    """
    groups={}
    for r in rows:
        if r.get('source')=='native-table':groups.setdefault(str(r.get('table_id')),[]).append(r)
    if len(groups)!=1:return {}
    native=next(iter(groups.values()))
    markers={str(r['marker']):r for r in native if not r.get('compound_part')}
    if len(markers)!=len(native) or len(markers)<3:return {}
    texts=pack.get('texts',[]);solutions=[]
    def same(a,b):
        return all(a[k]==b[k] for k in ('layer','layout','space')) and abs(a['rotation'])<.01 and abs(b['rotation'])<.01
    norm=lambda s:re.sub(r'\s+','',s).casefold()
    for header in texts:
        if header['text'].strip().casefold()!='repère' or abs(header['rotation'])>.01:continue
        h=header['height'];heads=[header]
        for label in ('valeur','tolérance','commentaire'):
            found=[t for t in texts if same(t,header) and abs(t['y']-header['y'])<h*.2 and t['text'].strip().casefold()==label]
            if len(found)!=1:break
            heads+=found
        if len(heads)!=4 or any(a['x']>=b['x'] for a,b in zip(heads,heads[1:])):continue
        anchors={}
        for marker in markers:
            found=[t for t in texts if same(t,header) and t['text'].strip()==marker and abs(t['x']-header['x'])<h*.75 and 0<header['y']-t['y']<h*8*(len(markers)+1)]
            if len(found)!=1:break
            anchors[marker]=found[0]
        if len(anchors)!=len(markers):continue
        ordered=[anchors[m]['y'] for m in sorted(markers,key=int)]
        delta=[b-a for a,b in zip(ordered,ordered[1:])]
        if not (all(x>h*1.2 for x in delta) or all(x<-h*1.2 for x in delta)):continue
        left=(heads[0]['x']+heads[1]['x'])/2;right=(heads[1]['x']+heads[2]['x'])/2
        cells={};verified=0;conflict=False
        for marker,anchor in anchors.items():
            parts=sorted([t for t in texts if same(t,header) and left<t['x']<right and abs(t['y']-anchor['y'])<h*.35],key=lambda t:t['x'])
            value=' '.join(t['text'].strip() for t in parts).strip()
            old=markers[marker].get('label') or ''
            if old:
                if norm(old)!=norm(value):conflict=True;break
                verified+=1
            cells[marker]=dict(text=value,handles=[t['handle'] for t in parts],marker_handle=anchor['handle'],header_handles=[t['handle'] for t in heads],position=[anchor['x'],anchor['y']])
        if not conflict and verified>=2:solutions.append(cells)
    return solutions[0] if len(solutions)==1 else {}
