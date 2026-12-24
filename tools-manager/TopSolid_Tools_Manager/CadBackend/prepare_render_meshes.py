"""Prepare portable, content-addressed PartVeo CAD render packs. No TopSolid calls."""
import array
import base64
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

VERSION = 'partveo-brep-normals-edges-1'


def prepare(payload_path, cache_dir):
    payload_path, cache_dir = Path(payload_path), Path(cache_dir)
    data = json.loads(payload_path.read_text(encoding='utf-8-sig'))
    cache_dir.mkdir(parents=True, exist_ok=True)
    entries = {e['id']: e for e in data['entries']}
    pack = dict(schema='tsm-cad-render/1', assets={})
    errors = []
    hits = 0
    for e in data['entries']:
        if not e.get('step'):
            continue
        source = e if e.get('step_data') else entries.get(e.get('step_source_asset'), {})
        if not source.get('step_data') or source.get('step') != e['step']:
            continue
        raw = base64.b64decode(source['step_data'], validate=True)
        digest = hashlib.sha256(raw).hexdigest()
        split = e.get('group') in ('Environment', 'References')
        target = cache_dir / (digest+'-'+VERSION+('-split' if split else '-single')+'.json')
        try:
            if not target.is_file():
                # Avoid loading multiple XCAF documents in the application process.
                with tempfile.TemporaryDirectory(prefix='render-', dir=cache_dir) as work:
                    step, result = Path(work)/'source.stp', Path(work)/'mesh.json'
                    step.write_bytes(raw)
                    subprocess.run([sys.executable, str(Path(__file__).with_name('step_render_mesh.py')),
                                    str(step), str(result), *(['--split'] if split else [])],
                                   check=True, timeout=120, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
                    result.replace(target)
            else:
                hits += 1
            asset = json.loads(target.read_text(encoding='utf-8'))
            if asset['sha256'] != digest or asset['backend'] != VERSION or asset['units'] != 'mm':
                raise ValueError('CAD render cache identity mismatch')
            def compact(mesh):
                changed = False
                if isinstance(mesh.get('edge_positions'), list):
                    mesh['edge_positions'] = base64.b64encode(array.array('f', mesh['edge_positions']).tobytes()).decode('ascii')
                    changed = True
                for component in mesh.get('components', []):
                    changed = compact(component['mesh']) or changed
                return changed
            if compact(asset['mesh']):
                target.write_text(json.dumps(asset, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
            pack['assets'][e['id']] = asset
            e['mesh'] = None  # The browser loads this hash-verified pack directly.

        except Exception as exc:
            errors.append(e['id']+': '+str(exc))
    verified_hashes = {a['sha256'] for a in pack['assets'].values()}
    data['step_cache'] = {k:v for k,v in data.get('step_cache', {}).items() if k.split(':')[0] not in verified_hashes}
    data['cad_render'] = pack
    data['cad_render_stats'] = dict(assets=len(pack['assets']), cache_hits=hits, errors=errors)
    payload_path.write_text(json.dumps(data, ensure_ascii=False, allow_nan=False, separators=(',', ':')), encoding='utf-8')
    print(json.dumps(data['cad_render_stats']))


if __name__ == '__main__':
    prepare(sys.argv[1], sys.argv[2])
