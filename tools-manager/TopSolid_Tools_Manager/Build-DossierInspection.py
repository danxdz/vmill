"""Freeze a reviewed inspection plan for a single CAM dossier, using the existing CAP engine."""
import argparse
import base64
import hashlib
import importlib.util
import json
from pathlib import Path

spec = importlib.util.spec_from_file_location('dossier_selection', Path(__file__).with_name('Export-DraftingSelection.py'))
export = importlib.util.module_from_spec(spec)
spec.loader.exec_module(export)


def snapshot(audit, req):
    if req.get('review_confirmed') is not True or not str(req.get('cam_document_id','')).strip():
        raise ValueError('Association plan / CAM a confirmer.')
    pn = req.get('pn')
    if not isinstance(pn, str) or not pn.strip():
        raise ValueError('PN obligatoire.')
    raw = audit.read_bytes()
    rows = export._control.prepared_rows(export._control.read_source(audit), req.get('iso_class','off'), export._control.read_edits(Path(req['edits_path']) if req.get('edits_path') else None))
    rows = export.selected_rows(rows, req['indices'])
    if [r['evidence_key'] for r in rows] != req['evidence_keys'] or [r['effective_key'] for r in rows] != req['effective_keys']:
        raise ValueError('Source ou corrections modifiees : relire le plan.')
    if len({(r['document'],r['revision']) for r in rows}) != 1:
        raise ValueError('Un seul plan et une seule revision par dossier de controle.')
    eligible = [r for r in rows if r['status'] in {'limits-from-table-review','limits-from-native-review','limits-from-iso-proposal','limits-from-fit-review','limits-from-manual-review'} and r['unit']=='mm' and r['type'] in {'linear','diameter','radius','chamfer'} and r.get('chamfer_angle') is None]
    keys = [r['effective_key'] for r in eligible]
    if keys != req['cap_keys']:
        raise ValueError('Selection CAP modifiee : relire le plan.')
    if hashlib.sha256(audit.read_bytes()).digest() != hashlib.sha256(raw).digest():
        raise ValueError('Source modifiee pendant la lecture.')
    cap = export.cap_payload(eligible,pn,req.get('iso_confirmed') is True) if eligible else None
    return {'schema':'tsm-dossier-inspection/1','cam_document_id':req['cam_document_id'],'pn':pn,'document':rows[0]['document'],'revision':rows[0]['revision'],'source_sha256':hashlib.sha256(raw).hexdigest(),'review_confirmed':True,'iso_confirmed':req.get('iso_confirmed') is True,'rows':rows,'cap_keys':keys,'csv_b64':base64.b64encode(export.csv_payload(rows)).decode('ascii'),'cap_b64':base64.b64encode(cap).decode('ascii') if cap else None,'measurements':{}}

if __name__ == '__main__':
    p=argparse.ArgumentParser();p.add_argument('audit',type=Path);p.add_argument('request',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
    try:
        payload=snapshot(a.audit,json.loads(a.request.read_text(encoding='utf-8-sig')))
        export.atomic_write(a.output,json.dumps(payload,ensure_ascii=False).encode('utf-8'))
        print('Inspection : %d lignes, %d CAP' % (len(payload['rows']),len(payload['cap_keys'])))
    except (ValueError,OSError,KeyError,TypeError) as e:
        p.exit(1,str(e)+'\n')
