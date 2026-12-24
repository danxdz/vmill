"""Offline inspection preview from the native TopSolid dimension-table audit.
No TopSolid API calls. Prefer the validated table; fall back to individual native dimensions.
"""
import argparse, csv, html, json, re, hashlib, io, os, tempfile
from decimal import Decimal
from pathlib import Path

NUM = r'[+-]?\d+(?:[.,]\d+)?'
DIM = re.compile(rf'\s*(Ø|⌀|R)?\s*({NUM})\s*(°)?\s*', re.I)
TOL = re.compile(rf'\s*\[\s*({NUM})(?:\s*;\s*|,\s+)({NUM})\s*\]\s*')
def dec(s): return Decimal(s.replace(',', '.'))
def f(d): return None if d is None else format(d, 'f')
def normalize(s): return str(s or '').strip().replace('−','-').replace('\u00a0',' ')

# Direct dimensions: the native numeric value may be in internal units. Use
# explicit displayed values only. Keep the original API payload for review.
DIRECT = re.compile(rf'\s*(?P<symbol>Ø|⌀|R)?\s*(?P<nom>{NUM})\s*(?P<unit>mm|°)?\s*(?P<tol>±\s*{NUM}|\+/-\s*{NUM}|\[\s*{NUM}(?:\s*;\s*|,\s+){NUM}\s*\])?\s*', re.I)

def explicit_bounds(text):
    text=normalize(text)
    t=TOL.fullmatch(text)
    if t:
        l,h=dec(t[1]),dec(t[2])
    else:
        t=re.fullmatch(rf'(?:±|\+/-)\s*({NUM})',text)
        if not t: return None,None
        v=dec(t[1]); l,h=-v,v
    return (l,h) if l<h else (None,None)

# ISO 286-2:2010 selected size zones, micrometres; 0 < nominal <= 500 mm.
# Reference cross-check: https://cncvia.com/en/tools/fits/ and
# https://www.sizemarker.com/tools/iso-286-tolerance-chart
FIT_STEPS=(3,6,10,18,30,50,80,120,180,250,315,400,500)
IT6=(6,8,9,11,13,16,19,22,25,29,32,36,40)
IT7=(10,12,15,18,21,25,30,35,40,46,52,57,63)
G6_UPPER=(-2,-4,-5,-6,-7,-9,-10,-12,-14,-15,-17,-18,-20)
# ISO 286-2:2010 tables 13 and 29. Size subranges matter for u8/U8.
U_STEPS=(3,6,10,18,24,30,40,50,65,80,100,120,140,160,180,200,225,250,280,315,355,400,450,500)
U_LOWER=(18,23,28,33,41,48,60,70,87,102,124,144,170,190,210,236,258,284,315,350,390,435,490,540)
U_UPPER=(32,41,50,60,74,81,99,109,133,148,178,198,233,253,273,308,330,356,396,431,479,524,587,637)
FIT_CODE=r'(?:H7|h6|g6|u8|U8)' 
FIT_TOKEN=r'[A-Za-z]{1,2}[0-9]{1,2}'
FIT_LABEL=re.compile(rf'\s*(Ø|ø|⌀)?\s*({NUM})\s*({FIT_TOKEN})\s*')
CHAMFER=re.compile(rf'\s*(?:C\s*({NUM})|({NUM})\s*[xX×]\s*({NUM})\s*°)\s*',re.I)
def fit_bounds(nominal,code):
    n=Decimal(str(nominal))
    if not n.is_finite() or n<=0 or n>500 or code not in ('H7','h6','g6','u8','U8'): return None,None
    if code in ('u8','U8'):
        i=next(i for i,v in enumerate(U_STEPS) if n<=v)
        a,b=U_LOWER[i],U_UPPER[i]
        if code=='U8': a,b=-b,-a
        return Decimal(a)/1000,Decimal(b)/1000
    i=next(i for i,v in enumerate(FIT_STEPS) if n<=v)
    a,b=(0,IT7[i]) if code=='H7' else (-IT6[i],0) if code=='h6' else (G6_UPPER[i]-IT6[i],G6_UPPER[i])
    return Decimal(a)/1000,Decimal(b)/1000

def resolve_fit(r,code):
    if r.get('type') not in ('linear','diameter') or r.get('unit')!='mm' or r.get('nominal') is None: return r
    n=Decimal(r['nominal']);lo,hi=fit_bounds(n,code)
    r['fit_code']=code
    if lo is None:
        r.update(status='fit-unsupported',lower=None,upper=None,minimum=None,maximum=None,tolerance_origin='Ajustement non pris en charge - vérifier')
    else:
        r.update(lower=f(lo),upper=f(hi),minimum=f(n+lo),maximum=f(n+hi),status='limits-from-fit-review',fit_code=code,tolerance_origin='ISO 286-2 '+code+' (à vérifier)')
    return r

def table_row(raw, document, revision, table_id, row, source):
    marker,label,tol,extra,page,zone=map(normalize,raw)
    m=DIM.fullmatch(label)
    nom=lo=hi=None; kind=unit=None
    if m and not (m[1] and m[3]):
        nom=dec(m[2]); kind='angle' if m[3] else 'diameter' if m[1] in ('Ø','⌀','ø') else 'radius' if m[1] else 'linear'; unit='°' if m[3] else 'mm'
    if '°' in label and not m:
        a=angular_value(label)
        if a is not None:nom=a;kind='angle';unit='°'
    if nom is not None and not extra: lo,hi=angular_bounds(tol) if kind=='angle' else explicit_bounds(tol)
    result=dict(document=document,revision=revision,table_id=table_id,row=row,marker=int(marker),label=raw[1].strip(),type=kind,unit=unit,nominal=f(nom),tolerance_raw=raw[2],other_raw=raw[3],source_column_5=raw[4],source_column_6=raw[5],lower=f(lo),upper=f(hi),minimum=f(nom+lo) if lo is not None else None,maximum=f(nom+hi) if hi is not None else None,element_key=None,operation=None,status='limits-from-table-review' if lo is not None else 'nominal-missing' if nom is None else 'tolerance-unresolved',raw_cells=raw,source=source)
    chamfer=CHAMFER.fullmatch(label)
    if chamfer:
        n=dec(chamfer[1] or chamfer[2]); a=dec(chamfer[3]) if chamfer[3] else None
        if n>0 and (a is None or 0<a<180):
            # Keep composite angle as separate evidence, do not export a size as if it checked the angle.
            result.update(type='chamfer',unit='mm',nominal=f(n),chamfer_angle=f(a),status='tolerance-unresolved')
            lo,hi=explicit_bounds(tol) if a is None and not extra else (None,None)
            if lo is not None: result.update(lower=f(lo),upper=f(hi),minimum=f(n+lo),maximum=f(n+hi),status='limits-from-table-review')
    fit=FIT_LABEL.fullmatch(label)
    if fit and not extra:
        n=dec(fit[2]);code=fit[3]
        result.update(nominal=f(n),type='diameter' if fit[1] else 'linear',unit='mm',tolerance_raw=raw[2] if tol else code,status='tolerance-unresolved',fit_code=code)
        if not tol or tol==code:resolve_fit(result,code)
        else:
            lo,hi=explicit_bounds(tol);a,b=fit_bounds(n,code)
            if lo is not None and (a is None or (lo,hi)==(a,b)):
                # Explicit numeric limits remain the source of truth. Unknown fit is recorded, not calculated.
                result.update(lower=f(lo),upper=f(hi),minimum=f(n+lo),maximum=f(n+hi),status='limits-from-table-review')
            else:
                result.update(status='fit-conflict',tolerance_origin='Ajustement / intervalle à vérifier')
    elif kind in ('linear','diameter') and not extra and re.fullmatch(FIT_TOKEN,tol):
        resolve_fit(result,tol)
    # TopSolid's literal bracketed GPS text is a characteristic, not an empty dimension.
    gps=parse_table_gps(label) if not tol and not extra else None
    if gps:
        name,t,zone,datums=gps
        result.update(type='geometric',unit='mm',nominal='0',tolerance_raw=f(t),gdt_symbol=name,gdt_zone=zone,gdt_datums=list(datums),status='gps-table-review',tolerance_origin='GPS du tableau - preuve native ou contrôle requis')
    elif nom is None and not tol and not extra and re.fullmatch(r'[A-Z]',label):
        result.update(type='datum',status='datum-reference',tolerance_origin='Référence GPS - hors CAP numérique')
    elif label.casefold()=='texte par défaut' and not tol and not extra:
        result.update(type='note',status='placeholder-review',tolerance_origin='Texte par défaut - vérifier le plan')
    elif nom is None and not tol and not extra and label and not label.startswith('[') and not re.search(r'\d',label):
        result.update(type='qualitative',status='visual-review',tolerance_origin='Exigence non numérique - à contrôler')
    elif nom is None and not tol and not extra and label.casefold().startswith('brut '):
        result.update(type='qualitative',status='visual-review',tolerance_origin='Exigence matière/brut - à contrôler')
    return result

def expand_compound_rows(rows):
    out=[]
    for r in rows:
        a=r.get('chamfer_angle')
        if r.get('type')=='chamfer' and a is not None and r.get('status')=='tolerance-unresolved' and not normalize(r.get('tolerance_raw')) and not normalize(r.get('other_raw')):
            # Keep source marker, page, zone and raw text; distinguish each requirement.
            h=dict(r,chamfer_angle=None,compound_part='height',compound_angle_deg=a)
            ang=dict(r,marker=str(r['marker'])+'.A',element_key=(r['element_key']+'|angle' if r.get('element_key') else None),type='angle',unit='°',nominal=a,chamfer_angle=None,compound_part='angle',compound_angle_deg=a,lower=None,upper=None,minimum=None,maximum=None,status='tolerance-unresolved')
            out.extend((h,ang))
        else: out.append(r)
    return out

def read_topsolid_csv(path):
    data=path.read_bytes()
    # The supplied native export is UTF-8 BOM, semicolon-separated.
    reader=csv.reader(io.StringIO(data.decode('utf-8-sig'),newline=''),delimiter=';',strict=True)
    header=next(reader,None)
    expected=['Repère','Valeur','Tolérance','Commentaire','Page','Zone']
    if header not in (expected,expected[:4]):
        raise ValueError('En-tête CSV TopSolid non reconnu (4 ou 6 colonnes).')
    seen=set(); result=[]
    for raw in reader:
        if not raw or not any(raw): continue
        if len(raw)!=len(header) or not re.fullmatch(r'[1-9]\d*',raw[0].strip()) or int(raw[0]) in seen:
            raise ValueError(f'CSV TopSolid : ligne {reader.line_num} invalide ou repère dupliqué.')
        seen.add(int(raw[0]))
        # The CSV contains no drawing revision or PN. Fingerprint is evidence identity, not a PDM revision.
        result.append(table_row(raw+['']*(6-len(raw)),path.stem,'CSV SHA256:'+hashlib.sha256(data).hexdigest(),None,len(result),'topsolid-csv'))
    if not result: raise ValueError('CSV TopSolid vide.')
    flag_csv_basic_candidates(result)
    return expand_compound_rows(sorted(result,key=lambda r:r['marker']))

# ISO 2768-1:1989, table 1 (linear dimensions except broken edges).
# No radius inference: a radius could be a broken edge (table 2).
ISO_RANGES = ('3','6','30','120','400','1000','2000','4000')
ISO_VALUES = {
    'f': ('0.05','0.05','0.1','0.15','0.2','0.3','0.5',None),
    'm': ('0.1','0.1','0.2','0.3','0.5','0.8','1.2','2'),
}
def angular_value(text):
    text=normalize(text)
    if re.fullmatch(NUM,text):return dec(text)
    m=re.fullmatch(rf'([+-]?)(\d+(?:[.,]\d+)?)\s*°(?:\s*(\d{{1,2}})\s*[′\'])?(?:\s*(\d{{1,2}}(?:[.,]\d+)?)\s*[″"])?',text)
    if m:
        degrees=dec(m[2]);minutes=int(m[3] or 0);seconds=dec(m[4] or '0')
        if minutes>=60 or seconds>=60 or (m[4] and not m[3]):return None
        if (m[3] or m[4]) and degrees!=degrees.to_integral_value():return None
        v=degrees+Decimal(minutes)/60+seconds/3600
        return -v if m[1]=='-' else v
    m=re.fullmatch(r"([+-]?)(\d+(?:[.,]\d+)?)\s*[′']",text)
    if m:return (-1 if m[1]=='-' else 1)*dec(m[2])/60
    return None

def angular_bounds(text):
    text=normalize(text)
    if text.startswith(('±','+/-')):
        v=angular_value(text[1:] if text.startswith('±') else text[3:])
        if v is not None and v>0:return -v,v
    if text.startswith('[') and text.endswith(']'):
        parts=re.split(r'\s*;\s*|,\s+',text[1:-1])
        if len(parts)==2:
            lo,hi=map(angular_value,parts)
            if lo is not None and hi is not None and lo<hi:return lo,hi
    return None,None

def iso_edge_tolerance(nominal,grade):
    n=Decimal(str(nominal))
    if grade not in ('m','f') or not n.is_finite() or n<Decimal('.5'): return None
    return Decimal('.2' if n<=3 else '.5' if n<=6 else '1')

def iso_angle_tolerance(shorter_side,grade):
    n=Decimal(str(shorter_side))
    if grade not in ('m','f') or not n.is_finite() or n<=0: return None
    return Decimal(60 if n<=10 else 30 if n<=50 else 20 if n<=120 else 10 if n<=400 else 5)/60

def iso_linear_tolerance(nominal, grade):
    if grade not in ISO_VALUES: raise ValueError('Classe ISO non prise en charge.')
    n=Decimal(str(nominal))
    if not n.is_finite() or n<Decimal('0.5'): return None
    for upper,value in zip(ISO_RANGES,ISO_VALUES[grade]):
        if n<=Decimal(upper): return Decimal(value) if value is not None else None
    return None

def apply_general_tolerances(rows, grade='off'):
    if grade not in ('off','f','m'): raise ValueError('Classe ISO non prise en charge.')
    result=[]
    for original in rows:
        r=dict(original)
        explicit=r.get('status') in ('limits-from-table-review','limits-from-native-review','limits-from-fit-review')
        r['tolerance_origin']=r.get('tolerance_origin') or ('Plan (explicite)' if explicit else 'Non résolue')
        r['iso_class']=None
        # Native missing tolerance is not evidence of absence. Propose only for plain
        # dimensions from a table or confirmed transcription; CAP requires plan confirmation.
        if (grade!='off' and not explicit and r.get('source') in ('topsolid-csv','native-table','manual-source')
            and r.get('status')=='tolerance-unresolved' and r.get('unit')=='mm'
            and r.get('type') in ('linear','diameter') and r.get('nominal') is not None
            and not normalize(r.get('tolerance_raw')) and (not normalize(r.get('other_raw')) or r.get('source')=='native-dimension')
            and all(r.get(k) is None for k in ('lower','upper','minimum','maximum'))):
            t=iso_linear_tolerance(r['nominal'],grade)
            if t is not None:
                n=Decimal(r['nominal'])
                r.update(lower=f(-t),upper=f(t),minimum=f(n-t),maximum=f(n+t),
                         status='limits-from-iso-proposal',iso_class=grade,
                         tolerance_origin='ISO 2768-1:1989 '+grade+' (proposition - plan à vérifier)')
        if (grade!='off' and r.get('source') in ('topsolid-csv','native-table','manual-source') and r.get('type')=='chamfer'
            and r.get('chamfer_angle') is None and r.get('status')=='tolerance-unresolved'
            and not normalize(r.get('tolerance_raw')) and not normalize(r.get('other_raw'))):
            t=iso_edge_tolerance(r['nominal'],grade)
            if t is not None:
                n=Decimal(r['nominal']);r.update(lower=f(-t),upper=f(t),minimum=f(n-t),maximum=f(n+t),status='limits-from-iso-proposal',iso_class=grade,tolerance_origin='ISO 2768-1:1989 '+grade+' (chanfrein - proposition)')
        # A recovered height can carry an ISO proposal after the ordinary export
        # confirmation. Prefixes, zero angles and unknown tolerances stay unresolved.
        if (grade!='off' and r.get('status')=='dxf-table-review'
            and r.get('source')=='native-table' and r.get('rendered_evidence')
            and r.get('compound_part')=='height' and r.get('type')=='chamfer'
            and not normalize(r.get('tolerance_raw')) and not normalize(r.get('other_raw'))
            and re.fullmatch(rf'{NUM}\s*[×xX]\s*{NUM}\s*°',normalize(r.get('label')))
            and Decimal(str(r.get('compound_angle_deg') or '0'))>0
            and all(r.get(k) is None for k in ('lower','upper','minimum','maximum'))):
            t=iso_edge_tolerance(r['nominal'],grade)
            if t is not None:
                n=Decimal(r['nominal'])
                r.update(lower=f(-t),upper=f(t),minimum=f(n-t),maximum=f(n+t),
                         status='limits-from-iso-proposal',iso_class=grade,
                         tolerance_origin='ISO 2768-1:1989 '+grade+' table 2 (hauteur chanfrein, texte DXF à confirmer)')
        if r.get('source')=='native-dimension' and r.get('status')=='tolerance-unresolved':
            r['tolerance_origin']='Tolérance individuelle non accessible - vérifier le plan ou importer CSV TopSolid'
        result.append(r)
    return result

def row_key(row):
    return hashlib.sha256(json.dumps(row,sort_keys=True,ensure_ascii=False,allow_nan=False).encode('utf-8')).hexdigest()

def read_edits(path):
    if path is None or not path.exists(): return {}
    obj=json.loads(path.read_text(encoding='utf-8-sig'))
    if obj.get('schema')!='tsm-inspection-edits/1' or not isinstance(obj.get('edits'),dict): raise ValueError('Corrections invalides.')
    return obj['edits']

def write_edits(path,edits):
    path.parent.mkdir(parents=True,exist_ok=True)
    temp=None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as fp:
            temp=Path(fp.name);fp.write(json.dumps({'schema':'tsm-inspection-edits/1','edits':edits},ensure_ascii=False,indent=2).encode('utf-8'));fp.flush();os.fsync(fp.fileno())
        os.replace(temp,path)
    finally:
        if temp is not None and temp.exists(): temp.unlink()

def strict_decimal(value):
    if not isinstance(value,str) or not re.fullmatch(NUM,normalize(value)) or len(value)>40: raise ValueError('Valeur numérique invalide.')
    return dec(normalize(value))

def can_confirm_general(raw):
    if raw.get('status')!='tolerance-unresolved' or raw.get('unit')!='mm' or raw.get('type') not in ('linear','diameter') or raw.get('nominal') is None or normalize(raw.get('tolerance_raw')): return False
    if raw.get('source')=='native-dimension' and 'native_prefix' in raw:
        prefix,suffix=normalize(raw['native_prefix']),normalize(raw.get('native_suffix'))
        if prefix not in (('', 'Ø','⌀') if raw['type']=='diameter' else ('',)) or suffix not in ('','mm'): return False
        if normalize(raw.get('other_raw'))!=normalize(' '.join(x for x in (prefix,suffix) if x)): return False
        # Native display text can contain unrecognized fit codes or annotations. Refuse them.
        match=DIRECT.fullmatch(normalize(raw.get('native_display')))
        if not match or match['tol'] or (match['symbol'] and (raw['type']!='diameter' or match['symbol'] not in ('Ø','⌀','ø'))): return False
    elif normalize(raw.get('other_raw')): return False
    return True

def edited_row(raw,edit):
    if edit.get('confirmed') is not True: raise ValueError('Confirmation du plan obligatoire.')
    r=dict(raw); mode=edit.get('mode'); kind=edit.get('type',raw.get('type'))
    unit='°' if kind=='angle' else 'mm'
    if kind not in ('linear','diameter','radius','chamfer','angle') or raw.get('unit') not in (unit,None) or edit.get('unit')!=unit: raise ValueError('Type ou unité incompatible.')
    if raw.get('type')=='angle' and kind!='angle' or raw.get('type')=='chamfer' and kind!='chamfer': raise ValueError('Ne pas convertir angle/chanfrein en cote simple.')
    if raw.get('chamfer_angle') is not None and kind=='chamfer': raise ValueError('Chanfrein composé : séparer les exigences de taille et angle sur le plan avant CAP.')
    if raw.get('type') in ('basic','datum','qualitative','geometric','surface'): raise ValueError('Caractéristique spéciale : ne pas convertir en cote dimensionnelle.')
    n=strict_decimal(edit['nominal'])
    if n<=0: raise ValueError('Nominal positif requis.')
    if mode in ('general','general-verified'):
        if mode=='general-verified' and edit.get('individual_tolerance_checked') is not True: raise ValueError('Vérification individuelle de la tolérance obligatoire.')
        if not can_confirm_general(raw) or kind!=raw.get('type'): raise ValueError('ISO général : cote non admissible ou exigence particulière présente.')
        if n!=Decimal(raw['nominal']): raise ValueError('Corriger le nominal séparément avec les limites vérifiées.')
        grade=edit['iso_class'];t=iso_linear_tolerance(n,grade)
        if t is None: raise ValueError('Hors domaine ISO 2768.')
        lo,hi=-t,t;origin='ISO 2768-1:1989 '+grade+' (confirmation manuelle)'
        r.update(iso_class=grade,status='limits-from-iso-proposal')
    elif mode=='angle-iso':
        if kind!='angle' or raw.get('type')!='angle' or normalize(raw.get('tolerance_raw')) or raw.get('status') not in ('tolerance-unresolved','dxf-table-review') or n!=Decimal(raw['nominal']): raise ValueError('Angle avec exigence existante ou non confirmé.')
        leg=strict_decimal(edit['shorter_side']);grade=edit['iso_class'];t=iso_angle_tolerance(leg,grade)
        if t is None: raise ValueError('Côté court positif requis.')
        lo,hi=-t,t;origin='ISO 2768-1:1989 '+grade+' (angle, côté court '+f(leg)+' mm)';r.update(iso_class=grade,status='limits-from-manual-review',shorter_side_mm=f(leg))
    elif mode=='edge-iso':
        if kind not in ('radius','chamfer') or raw.get('type')!=kind or normalize(raw.get('tolerance_raw')) or raw.get('status') not in ('tolerance-unresolved','dxf-table-review') or n!=Decimal(raw['nominal']): raise ValueError('Arête avec exigence existante ou non confirmée.')
        t=iso_edge_tolerance(n,edit['iso_class'])
        if t is None: raise ValueError('Hors domaine ISO 2768.')
        lo,hi=-t,t;origin='ISO 2768-1:1989 '+edit['iso_class']+' (arête confirmée)';r.update(iso_class=None,status='limits-from-manual-review')
    elif mode=='radius-iso':
        if kind!='radius' or raw.get('type')!=kind or normalize(raw.get('tolerance_raw')) or raw.get('status')!='tolerance-unresolved' or n!=Decimal(raw['nominal']): raise ValueError('Rayon avec exigence existante ou non confirmé.')
        t=iso_linear_tolerance(n,edit['iso_class'])
        if t is None:raise ValueError('Hors domaine ISO 2768.')
        lo,hi=-t,t;origin='ISO 2768-1:1989 '+edit['iso_class']+' (rayon hors arête confirmé)';r.update(iso_class=None,status='limits-from-manual-review')
    elif mode=='manual':
        lo,hi=strict_decimal(edit['lower']),strict_decimal(edit['upper']);origin='Correction manuelle (plan vérifié)'
        r.update(iso_class=None,status='limits-from-manual-review')
    elif mode=='fit':
        code=edit['fit_code'];lo,hi=fit_bounds(n,code)
        if kind not in ('linear','diameter') or lo is None: raise ValueError('Ajustement non pris en charge.')
        origin='ISO 286-2 '+code+' (saisie manuelle)';r.update(fit_code=code,iso_class=None,status='limits-from-fit-review')
    else: raise ValueError('Mode de correction inconnu.')
    if hi<=lo or n+lo<0: raise ValueError('Intervalle invalide.')
    comment=edit.get('comment','')
    if not isinstance(comment,str) or len(comment)>240 or any(ch in comment for ch in ';\r\n\t'): raise ValueError('Commentaire invalide.')
    r.update(type=kind,unit=unit,nominal=f(n),lower=f(lo),upper=f(hi),minimum=f(n+lo),maximum=f(n+hi),tolerance_origin=origin,inspection_comment=comment,manual_confirmation=True)
    return r

def prepared_rows(raw,grade='off',edits=None):
    edits=edits or {};result=[]
    for r,default in zip(raw,apply_general_tolerances(raw,grade)):
        key=row_key(r); edit=edits.get(key)
        # Old per-row general confirmations are superseded by the global selector.
        # Keep the saved evidence on disk; explicit manual/fit corrections still win.
        out=edited_row(r,edit) if edit is not None and edit.get('mode')!='general' else default
        out['can_confirm_general']=can_confirm_general(r) and out.get('status')=='tolerance-unresolved'
        if r.get('source_recovery'):
            out['tolerance_origin']='Transcription vérifiée | '+str(out.get('tolerance_origin') or 'Non résolue')
        out['evidence_key']=key;out['effective_key']=row_key(out);result.append(out)
    return result

def update_edits(raw,edits,request):
    by_key={row_key(r):r for r in raw};pending=dict(edits)
    changes=request.get('changes')
    if not isinstance(changes,list) or not changes: raise ValueError('Aucune correction.')
    for change in changes:
        key=change['key']
        if key not in by_key: raise ValueError('Source modifiée : relire le plan.')
        if change.get('edit') is None: pending.pop(key,None)
        else: edited_row(by_key[key],change['edit']);pending[key]=change['edit']
    return pending

def recover_source_row(raw, text, tolerance):
    """Explicit transcription from the drawing; never infer a missing label.
    Keep the raw source and parent identity, including page/zone.
    """
    if raw.get('compound_part') or raw.get('status') not in ('nominal-missing','tolerance-unresolved','nominal-conflict','native-angle-review','native-table-unread','fit-unsupported','fit-conflict'):
        raise ValueError('Restauration réservée aux cotes non résolues du plan.')
    text=normalize(text);tolerance=normalize(tolerance)
    if not text or len(text)>160 or len(tolerance)>160 or any(ord(c)<32 for c in text+tolerance) or ';' in text:
        raise ValueError('Texte de cote invalide.')
    old_tol=normalize(raw.get('tolerance_raw'))
    if old_tol and not tolerance: raise ValueError('Conserver ou transcrire la tolérance explicite du plan.')
    # The parser accepts numeric markers. Restore native nonnumeric identity after parsing.
    values=['1',text,tolerance,normalize(raw.get('other_raw')) if raw.get('source')!='native-dimension' else '',raw.get('source_column_5'),raw.get('source_column_6')]
    r=table_row(values,raw['document'],raw['revision'],raw.get('table_id'),raw['row'],'manual-source')
    if r.get('nominal') is None or Decimal(r['nominal'])<=0: raise ValueError('Cote non reconnue : saisir p. ex. 1,3 × 45°, 30°, R0,5 ou Ø25 u8.')
    if raw.get('type') and r['type']!=raw['type'] and not (raw['type']=='linear' and r['type']=='diameter'):
        raise ValueError('Type de cote différent de la source ; utiliser la correction manuelle si nécessaire.')
    if tolerance and r.get('status') in ('tolerance-unresolved','fit-conflict') and not r.get('chamfer_angle'):
        raise ValueError('Tolérance non reconnue ; saisir les limites vérifiées dans la correction manuelle.')
    r.update(marker=raw['marker'],element_key=raw.get('element_key'),source_column_5=raw.get('source_column_5'),source_column_6=raw.get('source_column_6'),source_recovery=True,source_parent_key=row_key(raw),original_label=raw.get('label'),original_tolerance=raw.get('tolerance_raw'),raw_cells=raw.get('raw_cells'),manual_confirmation=True)
    if r.get('status')=='limits-from-table-review':r.update(status='limits-from-manual-review',tolerance_origin='Transcription du plan vérifiée')
    return expand_compound_rows([r])

def recover_pdf_source_row(raw,text,tolerance):
    # A displayed zero-angle annotation is real text, but not a qualified chamfer.
    m=re.fullmatch(r'\s*(\d+(?:[,.]\d+)?)\s*[×xX]\s*0(?:[,.]0+)?\s*°\s*',text)
    if m and raw.get('status')=='nominal-missing' and not normalize(raw.get('label')) and not tolerance:
        return [dict(raw,label=text,type='chamfer',unit='mm',nominal=f(dec(m[1])),compound_angle_deg='0',status='native-angle-review',source_recovery=True,original_label=raw.get('label'),source_parent_key=row_key(raw),manual_confirmation=True,tolerance_origin='Angle 0° : annotation à vérifier, hors CAP')]
    return recover_source_row(raw,text,tolerance)

def recover_source_rows(raw, edits):
    result=[]
    for r in raw:
        edit=edits.get(row_key(r))
        if edit is None: result.append(r);continue
        if edit.get('confirmed') is not True: raise ValueError('Transcription non confirmée.')
        is_pdf=re.fullmatch(r'[0-9a-f]{64}',str(edit.get('pdf_sha256',''))) and isinstance(edit.get('pdf_page'),int) and edit['pdf_page']>0
        recovered=(recover_pdf_source_row if is_pdf else recover_source_row)(r,edit['text'],edit.get('tolerance',''))
        if re.fullmatch(r'[0-9a-f]{64}',str(edit.get('pdf_sha256',''))) and isinstance(edit.get('pdf_page'),int) and edit['pdf_page']>0:
            for row in recovered:row.update(pdf_sha256=edit['pdf_sha256'],pdf_page=edit['pdf_page'],source_recovery_method='pdf-text-confirmed')
        result.extend(recovered)
    return result

def read_source(path):
    if path.suffix.lower()=='.csv':return read_topsolid_csv(path)
    audit=json.loads(path.read_text(encoding='utf-8-sig'))
    return recover_rendered_rows(rows_from(audit),audit,path)

def rendered_evidence(audit,path):
    import importlib.util
    spec=importlib.util.spec_from_file_location('drawing_rendered_text',Path(__file__).with_name('DraftingRenderedText.py'))
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module,module.audit_rendered_chamfers(audit,path)

def copy_audit_companion(source,destination):
    """Keep the verified sibling DXF when saving an audit under another path."""
    source,destination=Path(source),Path(destination)
    audit=json.loads(source.read_text(encoding='utf-8-sig'))
    _,packs=rendered_evidence(audit,source)
    if not any(pack.get('sha256') for pack in packs):return
    original=source.parent/'Native-drawing.dxf';target=destination.parent/original.name
    data=original.read_bytes()
    if target.exists():
        if target.read_bytes()!=data:raise ValueError('Un autre DXF existe dans ce dossier. Choisir un dossier vide pour conserver cet audit.')
    else:
        with target.open('xb') as fp:fp.write(data)

def recover_rendered_rows(rows,audit,path):
    module,packs=rendered_evidence(audit,path)
    recovered=list(rows)
    for pack in packs:
        selected=[r for r in rows if r['revision']==pack['revision'] and r['document']==pack['document']]
        matches=module.table_chamfer_matches(pack,selected)
        for i,raw in enumerate(recovered):
            if raw not in selected or raw.get('source')!='native-table' or normalize(raw.get('label')) or raw.get('status')!='nominal-missing':continue
            cell=matches.get(str(raw['marker']))
            if not cell:continue
            # Keep prefixes/suffixes as visible text and require review, never discard them.
            m=re.fullmatch(rf'\s*([^\d×]*)({NUM})\s*[×xX]\s*({NUM})\s*°\s*([^\d]*)',cell['text'])
            if not m or dec(m[2])<=0 or not 0<=dec(m[3])<180:continue
            row=dict(raw,label=cell['text'],nominal=f(dec(m[2])),type='chamfer',unit='mm',
                     chamfer_angle=None,compound_angle_deg=f(dec(m[3])),status='dxf-table-review',
                     lower=None,upper=None,minimum=None,maximum=None,tolerance_origin='Texte DXF du tableau — vérifier le plan',
                     rendered_evidence=dict(cell,sha256=pack['sha256'],revision=pack['revision'],method='dxf-table-marker',native_annotation_id=None))
            if dec(m[3])==0:row.update(status='native-angle-review',tolerance_origin='Angle 0° affiché — vérifier le plan, hors CAP')
            recovered[i]=row
    # Each size and angle is a separate requirement. Neither receives inferred limits.
    out=[]
    for r in recovered:
        if r.get('rendered_evidence') and r.get('status')=='dxf-table-review':
            out.append(dict(r,compound_part='height'))
            out.append(dict(r,marker=str(r['marker'])+'.A',type='angle',unit='°',nominal=r['compound_angle_deg'],compound_part='angle'))
        else:out.append(r)
    return out

def make_report_html(rows,packs):
    preview=make_html(rows)
    if not packs:return preview
    evidence=['<section><h2>Texte complémentaire du plan — DXF</h2><p>Valeurs rapprochées par les repères du tableau, à vérifier sur le plan. Les tolérances et liens aux cotes natives restent non déduits.</p><ul>']
    for pack in packs:
        if pack.get('status')=='unavailable':evidence.append('<li>'+html.escape(pack['note'])+'</li>')
        for candidate in pack.get('candidates',[]):
            evidence.append('<li>'+html.escape(candidate['label'])+' · DXF '+html.escape(', '.join(candidate['handles']))+'</li>')
    return preview.replace('</html>',''.join(evidence)+'</ul></section></html>')

import math as _m

def native_rows(doc):
    seen=set()
    result=[]
    # ChamferTextEntity is a drawing annotation, not a DimensionEntity.
    # Retain exact native IDs even when the API cannot provide a nominal.
    # Never treat table-cell copies or styles as additional characteristics.
    items=list(doc.get('dimensions',[]))
    present={i.get('id') for i in items}
    for candidate in doc.get('chamfer_candidates',[]):
        if candidate.get('native_type')!='TopSolid.Cad.Drafting.DB.Detailing.Chamfers.ChamferTextEntity':continue
        eid=candidate.get('id')
        if not isinstance(eid,str) or not eid or eid in present:continue
        present.add(eid)
        items.append(dict(id=eid,key=doc['revision']+'|'+eid,native_type=candidate['native_type'],status='chamfer-read-unavailable',data={},friendly_name=candidate.get('friendly_name'),annotation_type=candidate.get('annotation_type'),view_ids=candidate.get('view_ids',[])))
    for item in items:
        read_status=item.get('status')
        if read_status not in ('raw-read','chamfer-read-unavailable','dimension-read-unavailable'):continue
        if read_status!='raw-read':item=dict(item,data=item.get('data') or {})
        key=item.get('key'); eid=item.get('id'); data=item.get('data')
        if not isinstance(key,str) or not key or key in seen or not isinstance(eid,str) or not eid or not isinstance(data,dict):
            raise ValueError('Missing or duplicate native dimension identity')
        seen.add(key)
        display=data.get('outDisplayedText'); prefix=data.get('outPrefix'); suffix=data.get('outSuffix')
        display=display if isinstance(display,str) else ''
        prefix=prefix if isinstance(prefix,str) else ''
        suffix=suffix if isinstance(suffix,str) else ''
        native_type=item.get('native_type','')
        kind=next((k for pattern,k in ((r'(?:Angular|Angle)DimensionEntity$', 'angle'),(r'DiameterDimensionEntity$', 'diameter'),(r'(?:ChamferDimension|\.Chamfers\.ChamferText)Entity$', 'chamfer'),(r'(?:Radial|Radius)DimensionEntity$', 'radius'),(r'LinearDimensionEntity$', 'linear')) if re.search(pattern,native_type)),None)
        annotation_type=item.get('annotation_type')
        if kind is None:
            kind={'LinearDimension':'linear','AngularDimension':'angle','ChamferDimension':'chamfer'}.get(annotation_type)
            if annotation_type=='CircleDimension' or re.search(r'(?:HalfPart|Circle|CellContent)DimensionEntity$',native_type):
                # CircleDimension is not enough to distinguish diameter from radius.
                symbol=normalize(prefix) or normalize(display)[:1]
                kind='diameter' if symbol in ('Ø','ø','⌀') else 'radius' if symbol.upper()=='R' else None
        unit_symbol=normalize(data.get('outUnitSymbol'))
        unit='°' if unit_symbol=='deg' and kind=='angle' else unit_symbol if unit_symbol in ('mm','°') else None
        nom=lo=hi=None; raw_tol=''; status='nominal-missing'
        m=DIRECT.fullmatch(normalize(display))
        # Prefix/suffix may encode additional requirements (e.g. fit, reference,
        # thread). Never calculate SPC limits when they are not recognized.
        prefix_ok=normalize(prefix) in ('','Ø','⌀','R')
        suffix_ok=normalize(suffix) in ('','mm','°')
        if m:
            nom=dec(m['nom']); raw_tol=m['tol'] or ''
            shown_unit=m['unit']; shown_symbol=m['symbol'] or normalize(prefix)
            status='tolerance-unresolved'
            symbol_ok=(not (m['symbol'] and normalize(prefix) and m['symbol'].upper()!=normalize(prefix).upper()) and (not shown_symbol or (shown_symbol.upper()=='R' and kind=='radius') or (shown_symbol in ('Ø','⌀','ø') and kind=='diameter')))
            # Native unit and text must agree; do not assume mm from missing unit.
            if shown_unit and shown_unit.lower()!=unit: unit=None
            if normalize(suffix) in ('mm','°') and normalize(suffix)!=unit: unit=None
            if kind=='angle' and unit!='°' or kind in ('linear','diameter','radius') and unit!='mm': unit=None
            if raw_tol and kind and unit and prefix_ok and suffix_ok and symbol_ok:
                if raw_tol.startswith(('±','+/-')):
                    v=dec(raw_tol[1:] if raw_tol.startswith('±') else raw_tol[3:]); l,h=-v,v
                else:
                    t=TOL.fullmatch(raw_tol); l,h=dec(t[1]),dec(t[2])
                if l<h: lo,hi=l,h; status='limits-from-native-review'
        label=display.strip() or (('Chanfrein — '+eid+' (valeur non lue)') if kind=='chamfer' else ('Élément '+eid))
        result.append(dict(document=doc['name'],revision=doc['revision'],table_id=None,row=len(result),marker=eid,label=label,type=kind,unit=unit,nominal=f(nom),tolerance_raw=raw_tol,other_raw=' '.join(x for x in (prefix,suffix) if x),source_column_5=None,source_column_6=None,lower=f(lo),upper=f(hi),minimum=f(nom+lo) if lo is not None else None,maximum=f(nom+hi) if hi is not None else None,element_key=key,operation=None,status=status,source='native-dimension',native_type=native_type,view_ids=item.get('view_ids',[]),native_display=display,native_unit_symbol=unit_symbol))
        r=result[-1]
        raw_value=data.get('outValue')
        if data.get('outUnitType')=='Length' and unit_symbol=='mm' and isinstance(raw_value,(int,float)) and not isinstance(raw_value,bool):
            candidate=Decimal(str(raw_value))*1000
            if candidate.is_finite() and abs(candidate)<Decimal('1e12'):
                r['native_nominal_mm']=f(candidate.quantize(Decimal('0.000000001')).normalize())
        r['native_prefix']=prefix;r['native_suffix']=suffix
        if annotation_type:r['annotation_type']=annotation_type
        if kind=='chamfer' and unit_symbol=='mm' and normalize(prefix) in ('','C') and not normalize(suffix):
            ch=CHAMFER.fullmatch(normalize(display)) or CHAMFER.fullmatch(normalize(prefix)+' '+normalize(display))
            if ch:
                n=dec(ch[1] or ch[2]); a=dec(ch[3]) if ch[3] else None
                if n>0 and (a is None or 0<a<180):
                    r.update(unit='mm',nominal=f(n),chamfer_angle=f(a),status='tolerance-unresolved',lower=None,upper=None,minimum=None,maximum=None)
        if kind=='angle' and not normalize(prefix) and normalize(suffix) in ('','°') and unit_symbol in ('','°','deg'):
            angular=re.fullmatch(rf'\s*({NUM}\s*°(?:\s*\d{{1,2}}\s*[′\'])?(?:\s*\d{{1,2}}(?:[.,]\d+)?\s*[″"])?)\s*(.*)',normalize(display))
            if angular:
                n=angular_value(angular[1]);t=normalize(angular[2]);a,b=angular_bounds(t)
                if n is not None and n>=0:
                    r.update(unit='°',nominal=f(n),tolerance_raw=t,lower=f(a),upper=f(b),minimum=f(n+a) if a is not None else None,maximum=f(n+b) if b is not None else None,status='limits-from-native-review' if a is not None else 'tolerance-unresolved')
        if kind=='angle' and unit_symbol in ('','°','deg') and data.get('outUnitType')=='Angle' and isinstance(raw_value,(int,float)) and not isinstance(raw_value,bool):
            # Native angular value is indicative only; the display remains authoritative for review.
            import math
            if math.isfinite(raw_value):
                r['native_angle_deg']=str(round(math.degrees(raw_value),9))
                if r.get('nominal') is None and 0 < float(r['native_angle_deg']) <= 360:
                    r['label']='Angle API : '+r['native_angle_deg']+'° (à vérifier)'
                    r['status']='native-angle-review';r['unit']='°'
            if m and not raw_tol and not normalize(prefix) and normalize(suffix) in ('','°'):
                r['unit']='°'
            if r.get('nominal') is not None and r.get('native_angle_deg') is not None and abs(Decimal(r['nominal'])-Decimal(r['native_angle_deg']))>Decimal('0.00000001'):
                r.update(status='nominal-conflict',lower=None,upper=None,minimum=None,maximum=None,tolerance_origin='Angle API / affichage différent - vérifier')
        # Never infer sheet zones from drawing-space coordinates alone.
        r['source_column_5']=item.get('page') if item.get('page') is not None else ('1' if doc.get('page_count')==1 else None)  # one-page drawing
        r['source_column_6']=item.get('zone')
        if read_status!='raw-read':r['native_read_status']=read_status
        r['native_evidence_sha256']=hashlib.sha256(json.dumps(item,sort_keys=True,ensure_ascii=False).encode('utf-8')).hexdigest()
        # A fit must be explicit, unambiguous and a diameter, never a generic default.
        fit=FIT_LABEL.fullmatch(normalize(display))
        if kind in ('linear','diameter') and unit_symbol=='mm':
            if fit and (not fit[1] or kind=='diameter') and not normalize(suffix) and normalize(prefix) in (('','Ø','⌀') if kind=='diameter' else ('',)):
                r.update(nominal=f(dec(fit[2])),unit='mm',tolerance_raw=fit[3]);resolve_fit(r,fit[3])
            elif m and not raw_tol and prefix_ok and re.fullmatch(FIT_TOKEN,normalize(suffix)):
                r['tolerance_raw']=normalize(suffix);resolve_fit(r,normalize(suffix))
        if r.get('native_nominal_mm') is not None and r.get('nominal') is not None and Decimal(r['native_nominal_mm'])!=Decimal(r['nominal']):
            r['nominal_conflict']=True
            r.update(status='nominal-conflict',lower=None,upper=None,minimum=None,maximum=None,tolerance_origin='Nominal API / affichage différent - vérifier')
        if native_type == 'TopSolid.Cad.Drafting.DB.Detailing.Tolerancing.Dimensions.LinearBasicDimensionEntity':
            r.update(type='basic',status='basic-reference',lower=None,upper=None,minimum=None,maximum=None,tolerance_origin='Cote théorique exacte - pas de tolérance ISO indépendante')
    return sorted(result,key=lambda r:(r['element_key'],))

# ISO 1101 characteristic names (French) for TopSolid ToleranceSymbolType enum names.
GDT_NAMES={'Straightness':'Rectitude','Flatness':'Planéité','Circularity':'Circularité','Roundness':'Circularité','Cylindricity':'Cylindricité',
 'LineProfile':'Forme de ligne','ProfileOfALine':'Forme de ligne','SurfaceProfile':'Forme de surface','ProfileOfASurface':'Forme de surface',
 'Parallelism':'Parallélisme','Perpendicularity':'Perpendicularité','Angularity':'Inclinaison','Position':'Localisation',
 'Concentricity':'Concentricité','Coaxiality':'Coaxialité','Symmetry':'Symétrie','CircularRunout':'Battement circulaire','Runout':'Battement circulaire','TotalRunout':'Battement total'}
NO_MODIFIER=('','None','Nothing','NoModifier','Undefined')

def parse_table_gps(text):
    # Only the explicit, simple TopSolid export form. Unknown symbols/modifiers stay unresolved.
    m=re.fullmatch(r'\[\s*([^|\[\]]+)\|\s*(SØ|Ø|⌀)?\s*('+NUM+r')\s*((?:\|\s*[A-Z]\s*)*)\]',normalize(text))
    if not m:return None
    name=m[1].strip();t=dec(m[3]);datums=tuple(x.strip() for x in m[4].split('|') if x.strip())
    if name not in GDT_NAMES.values() or t<=0:return None
    return name,t,('Sphere' if m[2]=='SØ' else 'Cylinder' if m[2] else 'None'),datums

def gps_signature(r):
    if r.get('type')!='geometric' or not r.get('tolerance_raw'):return None
    try:t=Decimal(r['tolerance_raw'])
    except (ValueError,ArithmeticError):return None
    name=GDT_NAMES.get(r.get('gdt_symbol'),r.get('gdt_symbol'))
    zone=r.get('gdt_zone')  # no inference between distinct native zone enums
    return name,t,zone,tuple(r.get('gdt_datums') or [])

def reconcile_table_annotations(table_rows,native):
    # Match the complete multiset of explicit frames, not a row-to-element association.
    # Equal repeated frames cannot be assigned native IDs by order or value alone.
    from collections import defaultdict
    table_groups=defaultdict(list);native_groups=defaultdict(list)
    for r in table_rows:
        sig=gps_signature(r)
        if sig is not None:table_groups[sig].append(r)
    for r in native:
        sig=gps_signature(r)
        if sig is not None:native_groups[sig].append(r)
    consumed=set()
    for sig,rows in table_groups.items():
        candidates=native_groups.get(sig,[])
        if len(rows)==len(candidates) and all(r['status']=='limits-from-native-review' for r in candidates) and all(r['status']=='gps-table-review' for r in rows):
            for r in rows:
                t=sig[1]
                r.update(nominal='0',lower='0',upper=f(t),minimum='0',maximum=f(t),status='limits-from-table-review',tolerance_origin='GPS tableau + ensemble natif concordant (ID individuel non établi)',gdt_symbol=candidates[0]['gdt_symbol'])
            consumed.update(id(r) for r in candidates)
        elif candidates:
            # Keep each row and native evidence visible, but do not export a duplicate frame.
            for r in candidates:
                r.update(status='gps-table-conflict',lower=None,upper=None,minimum=None,maximum=None,tolerance_origin='Correspondance tableau GPS non établie - vérifier')
    return [r for r in native if id(r) not in consumed]

def flag_csv_basic_candidates(rows):
    # TopSolid CSV omits the basic-dimension box. With GPS present, an unqualified
    # linear dimension may be theoretical; require individual plan verification.
    if not any(r.get('type')=='geometric' for r in rows):return
    for r in rows:
        if r.get('type')=='linear' and r.get('status')=='tolerance-unresolved' and not normalize(r.get('tolerance_raw')):
            r.update(status='possible-basic-reference',tolerance_origin='CSV sans type natif : vérifier cote théorique avant ISO')

def flag_basic_candidates(rows,doc):
    if not any(x.get('native_type')=='TopSolid.Cad.Drafting.DB.Detailing.Tolerancing.Dimensions.LinearBasicDimensionEntity' for x in doc.get('dimensions',[])):return
    basic=[r for r in native_rows(doc) if r.get('type')=='basic' and r.get('nominal') is not None]
    for r in rows:
        if r.get('source')!='native-table' or r.get('type')!='linear' or r.get('status')!='tolerance-unresolved' or r.get('nominal') is None or normalize(r.get('tolerance_raw')):continue
        candidates=[b for b in basic if Decimal(b['nominal'])==Decimal(r['nominal'])]
        if not candidates:continue
        r.update(status='possible-basic-reference',tolerance_origin='Cote théorique possible - vérifier sur plan avant ISO')
        # Do not assign a native ID just because the value matches.
        r['basic_candidate_keys']=[b['element_key'] for b in candidates]

def _read(entry):
    return entry.get('value') if isinstance(entry,dict) and entry.get('status')=='read' else None

def annotation_rows(doc):
    """Typed IAnnotations evidence → review rows. A frame is CAP-admissible only when the
    tolerance value is a native Length, positive, without material/other modifier."""
    out=[]
    for g in doc.get('geometric_tolerances') or []:
        geo=g.get('geometric') or {}
        frames=geo.get('frames') or []
        if not frames:continue  # datum feature symbols carry no tolerance
        for fr in frames:
            fields=fr.get('fields') or {}
            sym=_read(fields.get('GetGeometricToleranceFrameToleranceSymbolType'))
            zone=_read(fields.get('GetGeometricToleranceFrameToleranceZoneType'))
            val=_read(fields.get('GetGeometricToleranceFrameToleranceValue'))
            mods=[_read(fields.get(k)) for k in ('GetGeometricToleranceFrameModifierType','GetGeometricToleranceFrameOtherModifierType')]
            datums=[]
            for grp in fr.get('datum_groups') or []:
                parts=[]
                for mem in grp.get('members') or []:
                    data=_read(mem.get('data')) or {}
                    txt=data.get('outText');mod=data.get('outModifiers')
                    txt=[str(x) for x in (txt if isinstance(txt,list) else [txt] if txt else [])]
                    mod=[str(x) for x in (mod if isinstance(mod,list) else [mod] if mod else []) if str(x) not in NO_MODIFIER]
                    parts.append(''.join(txt)+(('('+','.join(mod)+')') if mod else ''))
                if parts:datums.append('-'.join(parts))
            t=None
            if isinstance(val,dict) and isinstance(val.get('si_value'),(int,float)) and not isinstance(val.get('si_value'),bool) and str(val.get('unit_type') or '') in ('Length','') and _m.isfinite(val['si_value']):
                # SI metres → mm; unit_type '' only when the struct exposes no unit (then stays to review).
                t=(Decimal(str(val['si_value']))*1000).quantize(Decimal('0.000001')).normalize()
            name=GDT_NAMES.get(str(sym),str(sym) if sym else 'Tolérance géométrique')
            # TopSolid 7.20 ToleranceZoneType: None, Box, Cylinder, Sphere, GraphicCylinder, GraphicSphere (live enum, 18/12/2026).
            diam='Ø' if str(zone or '') in ('Cylinder','GraphicCylinder') else 'SØ' if str(zone or '') in ('Sphere','GraphicSphere') else ''
            extra=[m for m in mods if m is not None and str(m) not in NO_MODIFIER]
            label=f"{name} {diam}{f(t) if t is not None else '?'}"+(' '+' '.join(map(str,extra)) if extra else '')+(' | '+' | '.join(datums) if datums else '')
            marker=f"{g['id']}" if len(frames)==1 else f"{g['id']}.{fr.get('index',0)+1}"
            known=sym in GDT_NAMES
            # A failed getter is not the enum 'None'. Require all frame evidence,
            # exact native group/member counts, and no modifiers (including datums).
            groups=fr.get('datum_groups') or []
            datum_ok=_read(fields.get('GetGeometricToleranceFrameDatumFeatureSystemCount'))==len(groups)
            for group in groups:
                members=group.get('members') or []
                datum_ok=datum_ok and _read(group.get('count'))==len(members)
                for member in members:
                    md=_read(member.get('data'))
                    datum_ok=datum_ok and isinstance(md,dict) and bool(md.get('outText')) and isinstance(md.get('outModifiers'),list) and all(str(m)=='None' for m in md['outModifiers'])
            ok=(t is not None and t>0 and str(val.get('unit_type'))=='Length' and known
                and zone in ('None','Box','Cylinder','Sphere','GraphicCylinder','GraphicSphere')
                and all(m=='None' for m in mods) and datum_ok
                and not geo.get('truncated') and _read(geo.get('count'))==len(frames))
            r=dict(document=doc['name'],revision=doc['revision'],table_id=None,row=0,marker=marker,label=label,type='geometric',unit='mm',
                   nominal='0' if ok else None,tolerance_raw=f(t) if t is not None else '',other_raw=' '.join(map(str,extra)),source_column_5=('1' if doc.get('page_count')==1 else None),source_column_6=None,
                   lower='0' if ok else None,upper=f(t) if ok else None,minimum='0' if ok else None,maximum=f(t) if ok else None,
                   element_key=g['key']+('' if len(frames)==1 else '|'+str(fr.get('index',0))),operation=None,
                   status='limits-from-native-review' if ok else 'tolerance-unresolved',source='native-annotation',native_type=g.get('native_type'),
                   view_ids=g.get('view_ids',[]),gdt_symbol=str(sym) if sym else None,gdt_zone=str(zone) if zone else None,gdt_datums=datums,gdt_modifiers=[str(m) for m in extra],
                   tolerance_origin='Tolérance géométrique native (à vérifier)' if ok else ('Modificateur à vérifier (bonus possible)' if extra else 'Valeur native non lue'))
            r['native_evidence_sha256']=hashlib.sha256(json.dumps(g,sort_keys=True,ensure_ascii=False).encode('utf-8')).hexdigest()
            out.append(r)
    for sf in doc.get('surface_finishes') or []:
        text=_read(sf.get('text'));text=normalize(text) if isinstance(text,str) else ''
        r=dict(document=doc['name'],revision=doc['revision'],table_id=None,row=0,marker=sf['id'],label=('État de surface '+text) if text else 'État de surface (texte non lu)',type='surface',unit=None,
               nominal=None,tolerance_raw=text,other_raw='',source_column_5=('1' if doc.get('page_count')==1 else None),source_column_6=None,lower=None,upper=None,minimum=None,maximum=None,
               element_key=sf['key'],operation=None,status='surface-review',source='native-annotation',native_type=sf.get('native_type'),view_ids=sf.get('view_ids',[]),tolerance_origin='État de surface : contrôle séparé (hors CAP)')
        out.append(r)
    return out

def rows_from(a):
    if a.get('schema') != 'tsm-drafting-dimensions-audit/1' or a.get('read_only') is not True: raise ValueError('Unsupported audit format')
    if a.get('status') != 'read-completed-review-required': raise ValueError('Incomplete audit')
    out=[]
    for doc in a['documents']:
        if doc.get('dirty_unchanged') is not True or doc.get('dirty_before') != doc.get('dirty_after'): raise ValueError('Drawing dirty state not verified')
        start=len(out)
        for table in doc.get('tables',[]):
            if table['native_type'] != 'TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity': continue
            width=table['columns']
            if width not in (4,6): raise ValueError('Unrecognized table layout; expected four or six columns')
            cells={}
            for c in table['cells']:
                k=(c['row'],c['column'])
                if k in cells or c.get('status') not in ('read','unread') or not isinstance(c.get('text'),str): raise ValueError('Duplicate or unread cell')
                cells[k]=c
            if set(cells)!={(r,c) for r in range(table['rows']) for c in range(width)}: raise ValueError('Incomplete table')
            linked={x['element_key']:x for x in native_rows(doc)} if any(c.get('linked_element_id') for c in cells.values()) else {}
            seen=set()
            for r in range(table['rows']):
                evidence=[cells[r,c] for c in range(width)]
                raw=[c['text'] for c in evidence]+['']*(6-width)
                marker, label, tol, extra, page_raw, zone = map(normalize,raw)
                if r==0 and [normalize(v).casefold() for v in raw[:width]]==['repère','valeur','tolérance','commentaire','page','zone'][:width]:continue
                if not re.fullmatch(r'[1-9]\d*',marker) or marker in seen: raise ValueError('Unrecognized or duplicate marker')
                seen.add(marker)
                row=table_row(raw,doc['name'],doc['revision'],table['id'],r,'native-table')
                if width==4 and doc.get('page_count')==1: row['source_column_5']='1'
                if not label and evidence[1].get('linked_element_id'):
                    native=linked.get(doc['revision']+'|'+evidence[1]['linked_element_id'])
                    # Recover only a literal value from the exact linked element. Never use an ElementItem owner as a substitute.
                    if native and native.get('type') in ('chamfer','angle','linear','diameter','radius') and native.get('nominal') is not None and native.get('status')!='nominal-conflict' and not native.get('nominal_conflict'):
                        value=native.get('native_display','')
                        prefix=normalize(native.get('native_prefix'))
                        if prefix in ('Ø','⌀','R') and not normalize(value).startswith(('Ø','⌀','R','ø')):value=prefix+value
                        candidate=table_row([raw[0],value,*raw[2:]],doc['name'],doc['revision'],table['id'],r,'native-table')
                        if candidate.get('type')==native['type'] and candidate.get('nominal')==native['nominal'] and not normalize(native.get('tolerance_raw')) and not normalize(native.get('native_suffix')):
                            row=candidate;row.update(linked_native_key=native['element_key'],table_original_value=raw[1],raw_cells=raw)
                if any(c['status']=='unread' for c in evidence[1:4]):
                    row.update(status='native-table-unread',lower=None,upper=None,minimum=None,maximum=None,tolerance_origin='Cellule native non lue - vérifier')
                if any(c.get('status')!='read' or c.get('recovered_text') or c.get('linked_element_id') or c.get('value_type') or c.get('text_warning') for c in evidence):row['table_cell_evidence']=evidence
                out.append(row)
        annotations=annotation_rows(doc)
        if len(out)==start:
            out.extend(native_rows(doc));out.extend(annotations)
        else:
            flag_basic_candidates(out[start:],doc)
            out.extend(reconcile_table_annotations(out[start:],annotations))
    if not out: raise ValueError('Aucune cote exploitable lue (tableau ou cote native). Consultez le fichier Drafting-dimensions.json : dimensions, skipped et warnings.')
    return expand_compound_rows(sorted(out,key=lambda x:(x['document'],x['revision'],str(x['table_id'] or ''), (0,x['marker']) if isinstance(x['marker'],int) else (1,str(x['marker'])))))

def csv_safe(v):
    if v is None:return ''
    s=' / '.join(map(str,v)) if isinstance(v,(list,tuple)) else str(v)
    if s.startswith(('=','+','-','@','\t','\r')) and not re.fullmatch(NUM,s): return "'"+s
    return s

def make_html(rows):
    h=html.escape
    def val(v):return h('—' if v is None or v=='' else str(v))
    body=[]
    for x in rows:
        attrs=f'data-min="{val(x["minimum"] if x.get("status") in ("limits-from-table-review","limits-from-native-review") else None)}" data-max="{val(x["maximum"] if x.get("status") in ("limits-from-table-review","limits-from-native-review") else None)}"'
        td=''.join('<td>'+val(x.get(k))+'</td>' for k in ('marker','label','nominal','unit','lower','upper','minimum','maximum','source_column_6','type','status','tolerance_origin'))
        inp=''.join('<td><input inputmode="decimal" aria-label="Mesure '+str(i)+' repère '+h(str(x['marker']),quote=True)+'"></td>' for i in range(1,4))
        body.append(f'<tr {attrs}>{td}{inp}<td class="result">À vérifier</td></tr>')
    doc=', '.join(sorted(set(x['document'] for x in rows)))
    return '''<!doctype html><html lang="fr"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Contrôle cotes — aperçu</title><style>body{font:14px system-ui;margin:28px;color:#18303c;background:#f5f7f8}h1{margin-bottom:4px}p{max-width:1000px}table{width:100%;border-collapse:collapse;background:white}td,th{padding:9px;border-bottom:1px solid #dce3e6;text-align:left}th{background:#183744;color:white;position:sticky;top:0}input{width:78px;border:1px solid #aebcc3;padding:6px;border-radius:4px}tr.ok .result{color:#176630;font-weight:bold}tr.nok .result{color:#a32222;font-weight:bold}tr.review .result{color:#765619}button{padding:8px 14px} .scroll{overflow:auto}@media print{body{margin:0}th{position:static}button{display:none}input{width:55px}}</style><h1>Contrôle cotes — aperçu</h1><p>''' + h(doc) + '''</p><p>Vérifier le PN, la révision, la cotation nominale et les tolérances sur le plan. Les propositions ISO et valeurs DXF restent à confirmer. Trois mesures valides dans les limites donnent le résultat OK. Les mesures ne sont pas enregistrées automatiquement.</p><div class="scroll"><table><thead><tr><th>Repère / ID</th><th>Cote</th><th>Nominal</th><th>Unité</th><th>Tol−</th><th>Tol+</th><th>Min</th><th>Max</th><th>Zone*</th><th>Type</th><th>Statut</th><th>Origine tolérance</th><th>Mesure 1</th><th>Mesure 2</th><th>Mesure 3</th><th>Résultat</th></tr></thead><tbody>''' + ''.join(body) + '''</tbody></table></div><p>* Colonne 6 du tableau natif, interprétation à confirmer.</p><button onclick="window.print()">Imprimer</button><script>for(const tr of document.querySelectorAll('tbody tr')){const a=[...tr.querySelectorAll('input')],o=tr.querySelector('.result');function update(){const valid=s=>/^[+-]?\\d+(?:[.,]\\d+)?$/.test(s.trim());const raw=a.map(x=>x.value.trim());const n=raw.map(x=>Number(x.replace(',','.'))),lo=Number(tr.dataset.min),hi=Number(tr.dataset.max);let status='À vérifier',c='review';if(Number.isFinite(lo)&&Number.isFinite(hi)){if(raw.some((s,i)=>s&&valid(s)&&Number.isFinite(n[i])&&(n[i]<lo-1e-10||n[i]>hi+1e-10))){status='NOK';c='nok'}else if(raw.every(valid)&&n.every(Number.isFinite)){status='OK';c='ok'}else if(raw.some(s=>s&&!valid(s)))status='Mesure invalide';else status='À compléter'}o.textContent=status;tr.className=c}a.forEach(x=>x.addEventListener('input',update));update()}</script></html>'''

def main():
    p=argparse.ArgumentParser();p.add_argument('audit',type=Path);p.add_argument('--out',type=Path);p.add_argument('--iso',choices=('off','m','f'),default='off');p.add_argument('--edits',type=Path);p.add_argument('--edit-request',type=Path);args=p.parse_args()
    # PowerShell can emit NaN for undefined angle; table conversion never uses that field.
    raw=read_source(args.audit);edits=read_edits(args.edits)
    if args.edit_request:
        if args.edits is None: raise ValueError('Fichier de corrections obligatoire.')
        edits=update_edits(raw,edits,json.loads(args.edit_request.read_text(encoding='utf-8-sig')))
        write_edits(args.edits,edits);print('Corrections enregistrées.');return
    rows=prepared_rows(raw,args.iso,edits)
    packs=[]
    if args.audit.suffix.lower()!='.csv':
        _,packs=rendered_evidence(json.loads(args.audit.read_text(encoding='utf-8-sig')),args.audit)
    public_packs=[{k:v for k,v in pack.items() if k!='texts'} for pack in packs]
    out=args.out or args.audit.parent/'Controle-cotes-TEST';out.mkdir(parents=True,exist_ok=False)
    (out/'Controle-cotes.json').write_text(json.dumps({'schema':'tsm-inspection-table-preview/1','review_required':True,'source':args.audit.name,'iso_class':args.iso,'rows':rows,'rendered_chamfer_candidates':public_packs},ensure_ascii=False,indent=2,allow_nan=False),encoding='utf-8')
    keys=['marker','label','nominal','unit','lower','upper','minimum','maximum','source_column_5','source_column_6','operation','status','tolerance_origin','iso_class','native_nominal_mm','fit_code','inspection_comment','chamfer_angle','shorter_side_mm']
    with (out/'Controle-cotes.csv').open('w',encoding='utf-8-sig',newline='') as fp:
        w=csv.writer(fp,delimiter=';');w.writerow(['Repère','Cote','Nominal','Unité','Tol-','Tol+','Min','Max','Page','Zone','Opération','Statut','Origine tolérance','Classe ISO','Nominal API mm (à vérifier)','Ajustement','Commentaire contrôle','Angle chanfrein (°)','Côté court (mm)'])
        for x in rows:w.writerow([csv_safe(x.get(k)).replace('.',',') if k in ('nominal','lower','upper','minimum','maximum','native_nominal_mm') else csv_safe(x.get(k)) for k in keys])
    (out/'Controle-cotes.html').write_text(make_report_html(rows,packs),encoding='utf-8')
    print(f'{len(rows)} rows; {sum(x["minimum"] is not None for x in rows)} intervals (including ISO proposals); {sum(x["nominal"] is None for x in rows)} missing nominals. Review required. {out}')
if __name__=='__main__':main()
