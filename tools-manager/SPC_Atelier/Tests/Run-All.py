"""Run each standalone test file in an independent interpreter."""
from pathlib import Path
import subprocess,sys
root=Path(__file__).resolve().parent
failed=[]
for p in sorted(root.glob('Test-*.py')):
    print('\n--- '+p.name,flush=True)
    code=subprocess.run([sys.executable,str(p)],cwd=root.parent).returncode
    if code:failed.append(p.name)
print('\nTests en échec : '+(', '.join(failed) if failed else 'aucun'),flush=True)
sys.exit(1 if failed else 0)
