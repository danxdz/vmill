"""Read only missing source cells from a vector PDF; match the native table first."""
import hashlib,re
from collections import defaultdict
from pathlib import Path
from decimal import Decimal

def clean(x):return ' '.join(str(x or '').replace('\u00a0',' ').split())
def label_key(x):return re.sub(r'\s+','',clean(x)).replace('×','x').replace('X','x').replace('⌀','Ø').replace('ø','Ø').replace(',','.')

def cell_text(page,rect):
    # Ignore rotated drawing-frame lettering, not horizontal dimension text.
    lines=[]
    for block in page.get_text('rawdict',clip=rect)['blocks']:
        for line in block.get('lines',[]):
            if line['dir'][0]<.99:continue
            for s in line['spans']:
                for c in s['chars']:lines.append((c['origin'][1],c['origin'][0],c['c']))
    bands=[]
    for y,x,s in sorted(lines):
        if bands and abs(y-bands[-1][0])<1.5:bands[-1][1].append((x,s))
        else:bands.append((y,[(x,s)]))
    return '\n'.join(''.join(s for _,s in sorted(b)) for _,b in bands).strip()

def grids(page,n,width):
    # Repeated horizontal cell edges identify the real columns, even when the
    # outer drawing frame crosses the table. Include clipped top-row boundary.
    import pymupdf
    edges=defaultdict(set)
    for d in page.get_drawings():
        if 's' not in d['type']:continue
        for i in d['items']:
            if i[0]!='l':continue
            a,b=i[1:]
            if abs(a.y-b.y)<.15 and abs(a.x-b.x)>5:
                edges[tuple(sorted((round(a.x,1),round(b.x,1))))].add(round(a.y,1))
    links={k:v for k,v in edges.items() if len(v)>=max(2,n-1)}
    def chain(xs,ys):
        if len(xs)==width+1:
            for k in (n+1,n+2):
                ordered=sorted(ys)
                for j in range(len(ordered)-k+1):
                    y=ordered[j:j+k]
                    if min(b-a for a,b in zip(y,y[1:]))<3:continue
                    rows=[]
                    for a,b in zip(y,y[1:]):
                        rows.append([cell_text(page,pymupdf.Rect(x,a,z,b)&page.rect) for x,z in zip(xs,xs[1:])])
                    yield (xs[0],y[0],xs[-1],y[-1]),rows
            return
        for (a,b),v in links.items():
            if a==xs[-1]:yield from chain(xs+[b],ys&v)
    for (a,b),ys in links.items():yield from chain([a,b],ys)
    # Generic fallback for intact rectangular tables (e.g. rectangle operators).
    for t in page.find_tables().tables:
        if t.col_count==width:yield t.bbox,t.extract()

def tol_pair(text,control):
    text=clean(text)
    if not text:return ()
    # Only plain explicit deviations, not an invented interpretation of fits.
    m=re.fullmatch(r'\[\s*([+-]?\d+(?:[,.]\d+)?)\s*;\s*([+-]?\d+(?:[,.]\d+)?)\s*\]',text)
    if m:parts=m.groups()
    else:
        m=re.fullmatch(r'([+-]?\d+(?:[,.]\d+)?)\s+([+-]?\d+(?:[,.]\d+)?)',text)
        if not m:return None
        parts=m.groups()
    return tuple(sorted(Decimal(p.replace(',','.')) for p in parts))

def propose_pdf(path,raw,control):
    try:import pymupdf
    except ImportError as e:raise ValueError('Installer le module PDF avec Installer-PDF.cmd.') from e
    # Native rows remain authoritative. Do not invent a repère or associate by order.
    tables=defaultdict(list)
    for r in raw:
        if r.get('source') in ('native-table','topsolid-csv') and not r.get('compound_part'):
            tables[(r.get('document'),r.get('revision'),r.get('table_id'))].append(r)
    if len(tables)!=1:raise ValueError('Un seul tableau source à la fois pour la récupération PDF.')
    rows=next(iter(tables.values()));base={str(r['marker']):r for r in rows}
    if len(base)!=len(rows):raise ValueError('Repères source dupliqués.')
    path=Path(path)
    if path.stat().st_size>50_000_000:raise ValueError('PDF trop volumineux.')
    data=path.read_bytes();sha=hashlib.sha256(data).hexdigest();matches=[]
    width=6 if any(clean(r.get('source_column_6')) for r in rows) else 4
    with pymupdf.open(stream=data,filetype='pdf') as doc:
        if doc.needs_pass or len(doc)>50:raise ValueError('PDF protégé ou supérieur à 50 pages.')
        for p in doc:
            seen=[]
            for bbox,grid in grids(p,len(rows),width):
                grid=[[clean(v) for v in row] for row in grid if any(clean(v) for v in row)]
                if grid and grid[0][0].casefold()=='repère':grid=grid[1:]
                if len(grid)!=len(rows) or any(len(r)!=width for r in grid):continue
                index={r[0]:r for r in grid}
                if len(index)!=len(grid) or set(index)!=set(base):continue
                ok=True;known=0
                for k,r in base.items():
                    x=index[k]
                    if clean(r.get('label')):
                        known+=1
                        if label_key(x[1])!=label_key(r['label']):ok=False;break
                    old=clean(r.get('tolerance_raw'));new=x[2]
                    if (clean(r.get('label')) or old) and label_key(old)!=label_key(new) and (tol_pair(old,control) is None or tol_pair(old,control)!=tol_pair(new,control)):
                        ok=False;break
                    if label_key(x[3])!=label_key(r.get('other_raw')):ok=False;break
                    if width==6 and (x[4]!=clean(r.get('source_column_5')) or x[5]!=clean(r.get('source_column_6'))):ok=False;break
                if not ok or known<1:continue
                sig=tuple(tuple(r) for r in grid)
                # Deduplicate only overlapping detections, not two identical tables elsewhere.
                if not any(sig==old and min(bbox[2],b[2])-max(bbox[0],b[0])>0.9*min(bbox[2]-bbox[0],b[2]-b[0]) and min(bbox[3],b[3])-max(bbox[1],b[1])>0.9*min(bbox[3]-bbox[1],b[3]-b[1]) for b,old in seen):
                    matches.append((p.number+1,index));seen.append((bbox,sig))
    if len(matches)!=1:raise ValueError('Aucun tableau PDF unique correspondant aux repères, valeurs connues et tolérances API.')
    page,index=matches[0];proposals=[]
    for key,r in base.items():
        text,tol,comment=index[key][1:4]
        if r.get('nominal') is not None or clean(r.get('label')) or not text or tol or comment:continue
        try:control.recover_pdf_source_row(r,text,'')
        except ValueError:continue
        proposals.append(dict(key=control.row_key(r),marker=key,text=text,tolerance='',page=r.get('source_column_5'),zone=r.get('source_column_6'),pdf_sha256=sha,pdf_page=page))
    return proposals
