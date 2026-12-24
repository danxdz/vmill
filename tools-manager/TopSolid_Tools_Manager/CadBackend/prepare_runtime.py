"""Assemble a relocatable runtime from an existing Python/CadQuery install.
Run with the source interpreter. No downloads, pip installs or registry changes.
"""
import importlib.metadata as md
import json
from pathlib import Path
import shutil
import sys
from packaging.requirements import Requirement


def build(target):
    target = target.resolve()
    if target.exists():
        raise ValueError('Runtime already exists; inspect it before replacing')
    base = Path(sys.base_prefix)
    target.mkdir(parents=True)
    for glob in ('*.exe', '*.dll', 'LICENSE.txt'):
        for p in base.glob(glob):
            shutil.copy2(p, target/p.name)
    shutil.copytree(base/'DLLs', target/'DLLs', ignore=shutil.ignore_patterns('__pycache__'))
    shutil.copytree(base/'Lib', target/'Lib', ignore=shutil.ignore_patterns('site-packages', 'test', 'idlelib', 'turtledemo', '__pycache__'))
    todo, done, receipt = ['cadquery-ocp', 'packaging'], set(), []  # OCP only: scripts no longer import CadQuery
    site = target/'Lib/site-packages'
    while todo:
        name = todo.pop()
        dist = md.distribution(name)
        key = dist.metadata['Name'].lower().replace('_', '-')
        if key in done:
            continue
        done.add(key)
        source_root = Path(dist.locate_file('')).resolve()
        receipt.append({'name': dist.metadata['Name'], 'version': dist.version})
        for requirement in dist.requires or []:
            req = Requirement(requirement)
            if req.marker is None or req.marker.evaluate({'extra': ''}):
                todo.append(req.name)
        for f in dist.files or []:
            src = Path(dist.locate_file(f)).resolve()
            if '__pycache__' in src.parts or not src.is_file() or not src.is_relative_to(source_root):
                continue
            dest = site/src.relative_to(source_root)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dest)
        print(dist.metadata['Name'], dist.version, flush=True)
    # Do not import site: user-site .pth files must never supply dependencies.
    (target/'python313._pth').write_text('.\n..\nLib\nDLLs\nLib/site-packages\n')
    (target/'runtime-manifest.json').write_text(json.dumps({'python': sys.version, 'packages': receipt}, indent=2))


if __name__ == '__main__':
    build(Path(sys.argv[1]))
