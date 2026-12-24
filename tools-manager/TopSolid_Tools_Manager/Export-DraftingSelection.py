"""Selected dimension exports; no native TopSolid or SPC writes."""
import argparse
import csv
import io
import json
from decimal import Decimal
from pathlib import Path
import importlib.util
import sys
import os
import tempfile

def load_spc():
    name='tsm_spc_cap_engine'
    if name not in sys.modules:
        path=Path(__file__).resolve().with_name('SPC_Cap_Engine.py')
        if not path.is_file(): raise ValueError('Moteur SPC absent : réinstaller le correctif (SPC_Cap_Engine.py).')
        spec=importlib.util.spec_from_file_location(name,path)
        module=importlib.util.module_from_spec(spec)
        sys.modules[name]=module
        try: spec.loader.exec_module(module)
        except Exception:
            sys.modules.pop(name,None)
            raise
    return sys.modules[name]

class _LazySPC:
    def __getattr__(self,name): return getattr(load_spc(),name)
spc=_LazySPC()

def atomic_write(path,data):
    temp=None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent,prefix='.tsm-',delete=False) as out:
            temp=Path(out.name);out.write(data);out.flush();os.fsync(out.fileno())
        os.replace(temp,path)
    finally:
        if temp is not None and temp.exists(): temp.unlink()


_spec = importlib.util.spec_from_file_location('drafting_control', Path(__file__).with_name('Build-DraftingControl.py'))
_control = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_control)

COLUMNS = [('document','Plan'),('revision','Révision'),('table_id','Table'),('marker','Repère'),('element_key','ID natif'),('label','Cote'),('type','Type'),('nominal','Nominal'),('unit','Unité'),('lower','Tol-'),('upper','Tol+'),('minimum','Min'),('maximum','Max'),('tolerance_raw','Tolérance source'),('other_raw','Autre source'),('source_column_5','Page'),('source_column_6','Zone'),('operation','Opération'),('status','Statut'),('tolerance_origin','Origine tolérance'),('iso_class','Classe ISO'),('native_nominal_mm','Nominal API mm (à vérifier)'),('native_angle_deg','Angle API ° (indicatif)'),('fit_code','Ajustement'),('inspection_comment','Commentaire contrôle'),('chamfer_angle','Angle chanfrein (°)'),('compound_part','Composante'),('compound_angle_deg','Angle composé (°)'),('shorter_side_mm','Côté court (mm)'),('gdt_symbol','Symbole GPS'),('gdt_zone','Zone GPS'),('gdt_datums','Références GPS')]
# Exports written before 11.3 have the first 29 columns only; they stay importable.
LEGACY_COLUMNS = COLUMNS[:29]
NUMERIC = {'nominal','lower','upper','minimum','maximum','native_nominal_mm','native_angle_deg','chamfer_angle','compound_angle_deg','shorter_side_mm'}

def selected_rows(rows, indices):
    if not isinstance(indices,list) or not indices or any(type(i) is not int or not 0 <= i < len(rows) for i in indices) or len(set(indices)) != len(indices):
        raise ValueError('Sélection vide, dupliquée ou invalide.')
    return [rows[i] for i in indices]

def csv_payload(rows):
    buf=io.StringIO(newline='')
    writer=csv.writer(buf,delimiter=';',lineterminator='\r\n')
    writer.writerow([label for _,label in COLUMNS])
    for r in rows:
        writer.writerow([_control.csv_safe(r.get(k)).replace('.',',') if k in NUMERIC else _control.csv_safe(r.get(k)) for k,_ in COLUMNS])
    return buf.getvalue().encode('utf-8-sig')

# (unit, type) pairs a CAP V record may carry. Angles: decimal degrees, unit '°'.
CAP_KINDS={('mm','linear'),('mm','diameter'),('mm','radius'),('mm','chamfer'),('°','angle'),('mm','geometric')}

EXPERIMENTAL_KINDS={('°','angle'),('mm','geometric')}

def attribute_eligible(r):
    return r.get('type')=='qualitative' and r.get('status')=='visual-review' and bool(str(r.get('label') or '').strip())

def cap_payload(rows,pn,iso_confirmed=False,experimental_confirmed=False,attributes_confirmed=False):
    if not isinstance(pn,str) or not spc.clean_cap_text(pn):
        raise ValueError('PN obligatoire.')
    if len({(r['document'],r['revision']) for r in rows}) != 1:
        raise ValueError('Un seul plan et une seule révision par CAP.')
    items=[]; errors=[]
    for r in rows:
        try:
            if attribute_eligible(r):
                if attributes_confirmed is not True:raise ValueError('confirmation des contrôles par attribut obligatoire')
                label=f"R{r['marker']} - {r['label']}"
                if sum(x['marker']==r['marker'] for x in rows)>1:label=f"T{r['table_id']} {label}"
                comment='Contrôle par attribut - critère vérifié sur plan'
                if r.get('source_column_6'):comment+=' | Zone '+str(r['source_column_6'])
                if r.get('inspection_comment'):comment+=' | '+r['inspection_comment']
                items.append(spc.AttributeCharacteristic(label,comment))
                continue
            if r['status']=='limits-from-iso-proposal' and iso_confirmed is not True:
                raise ValueError('confirmation ISO obligatoire')
            if r['status'] not in {'limits-from-table-review','limits-from-native-review','limits-from-iso-proposal','limits-from-fit-review','limits-from-manual-review'} or (r['unit'],r['type']) not in CAP_KINDS:
                raise ValueError('type/unité non exportable ou tolérance non résolue')
            if (r['unit'],r['type']) in EXPERIMENTAL_KINDS and experimental_confirmed is not True:
                raise ValueError('CAP angles/GPS expérimental : base de test uniquement')
            if r['type']=='geometric' and (spc.parse_number(r['nominal'],'nominal')!=0 or spc.parse_number(r['lower'],'lower')!=0):
                raise ValueError('tolérance géométrique : intervalle 0..t attendu')
            if r.get('chamfer_angle') is not None: raise ValueError('chanfrein composé à vérifier séparément')
            nominal,lo,hi,minimum,maximum=(spc.parse_number(r[k],k) for k in ('nominal','lower','upper','minimum','maximum'))
            if hi<=lo or nominal+lo!=minimum or nominal+hi!=maximum:
                raise ValueError('limites incohérentes')
            label=f"{'E' if r.get('element_key') else 'R'}{r['marker']} - {r['label']}"
            if r.get('element_key') or r.get('manual_confirmation'):
                if r['type']=='geometric':
                    label=f"{'E' if r.get('element_key') else 'R'}{r['marker']} - {r['label']}"
                else:
                    symbol={'linear':'','diameter':'Ø','radius':'R','chamfer':'C','angle':''}[r['type']]
                    deg='°' if r['type']=='angle' else ''
                    label=f"{'E' if r.get('element_key') else 'R'}{r['marker']} - {symbol}{spc.compact(nominal)}{deg} {spc.compact(lo)}{deg}/{spc.compact(hi)}{deg}"
            if sum(x['marker']==r['marker'] for x in rows)>1:
                label=f"T{r['table_id']} {label}"
            comment={'linear':'Contrôle dimensionnel','diameter':'Contrôle diamètre','radius':'Contrôle rayon','chamfer':'Contrôle hauteur chanfrein','angle':'Contrôle angulaire (degrés décimaux)','geometric':'Contrôle géométrique (écart 0..t)'}[r['type']]
            if r['status']=='limits-from-iso-proposal':
                t=(_control.iso_edge_tolerance if r['type']=='chamfer' else _control.iso_linear_tolerance)(nominal,r['iso_class'])
                if t is None or lo!=-t or hi!=t: raise ValueError('proposition ISO incohérente')
                comment+=' | ISO 2768-1:1989 '+r['iso_class']+' confirmé'
            if r['status']=='limits-from-fit-review':
                a,b=_control.fit_bounds(nominal,r['fit_code'])
                if r['type'] not in ('linear','diameter') or (lo,hi)!=(a,b): raise ValueError('ajustement incohérent')
                comment+=' | ISO 286-2 '+r['fit_code']
            if r.get('compound_part')=='height': comment+=' | Hauteur seule - angle séparé'
            if r.get('source_column_6'): comment+=' | Zone '+str(r['source_column_6'])
            if r.get('manual_confirmation'): comment+=' | Plan vérifié manuellement'
            if r.get('inspection_comment'): comment+=' | '+r['inspection_comment']
            if r.get('tolerance_origin'): comment+=' | '+r['tolerance_origin']
            item=spc.VariableCharacteristic(nominal,lo,hi,comment,label,unit=r['unit'])
            spc.calculate(item)
            items.append(item)
        except (ValueError,TypeError,KeyError) as exc:
            errors.append(f"Repère {r.get('marker')}: {exc}")
    if errors: raise ValueError('CAP bloqué. Aucune cote ignorée.\n'+'\n'.join(errors))
    payload=spc.export_payload(items,pn)
    text,enc=spc.decode_cap(payload)
    report,warnings,errors=spc.verify_cap_document(spc.parse_cap_text(text,enc))
    if errors or warnings: raise ValueError(report)
    return payload

def main():
    p=argparse.ArgumentParser(); p.add_argument('audit',type=Path);p.add_argument('request',type=Path);args=p.parse_args()
    req=json.loads(args.request.read_text(encoding='utf-8-sig'))
    rows=_control.prepared_rows(_control.read_source(args.audit),req.get('iso_class','off'),_control.read_edits(Path(req['edits_path']) if req.get('edits_path') else None))
    rows=selected_rows(rows,req['indices'])
    if req.get('evidence_keys') is not None and [r['evidence_key'] for r in rows]!=req['evidence_keys']: raise ValueError('Source modifiée : relire le plan.')
    if req.get('effective_keys') is not None and [r['effective_key'] for r in rows]!=req['effective_keys']: raise ValueError('Corrections modifiées : actualiser le plan.')
    dest=Path(req['output']); mode=req['mode']
    if mode=='csv' and dest.suffix.lower()=='.csv': payload=csv_payload(rows)
    elif (mode=='cap' and dest.suffix.lower()=='.cap') or (mode=='preview' and dest.suffix.lower()=='.txt'):
        if req.get('review_confirmed') is not True: raise ValueError('Vérification du plan obligatoire.')
        payload=cap_payload(rows,req['pn'],req.get('iso_confirmed') is True,req.get('experimental_confirmed') is True,req.get('attributes_confirmed') is True)
        if mode=='preview':
            doc=spc.parse_cap_text(payload.decode('utf-16'))
            lines=['Aperçu CAP (aucun CAP écrit) - '+req['pn'],'Label | LIT | LST | Cible | LIC | LSC | LIA | LSA']
            lines.extend(' | '.join([r.fields[0],*r.fields[20:27]]) for r in doc.records)
            payload=('\r\n'.join(lines)+'\r\n').encode('utf-8-sig')
    else: raise ValueError('Format de sortie invalide.')
    atomic_write(dest,payload)
    print(f'{len(rows)} caracteristique(s) exportee(s) : {dest}')

if __name__=='__main__':
    try: main()
    except (ValueError,OSError,KeyError,TypeError) as exc:
        import sys
        print(str(exc),file=sys.stderr);sys.exit(1)
