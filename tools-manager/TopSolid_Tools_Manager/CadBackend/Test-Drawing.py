import base64
import http.client
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile
import time
sys.path.insert(0, str(Path(__file__).parent))
from draft_views import draft
from OCP.BRepAlgoAPI import BRepAlgoAPI_Cut
from OCP.BRepPrimAPI import BRepPrimAPI_MakeCylinder
from OCP.STEPControl import STEPControl_AsIs, STEPControl_Writer


def write_ring(path):
    """Ring 24/12 mm x 10 mm (bore retained), written with plain OCP."""
    ring = BRepAlgoAPI_Cut(BRepPrimAPI_MakeCylinder(12, 10).Shape(), BRepPrimAPI_MakeCylinder(6, 10).Shape()).Shape()
    writer = STEPControl_Writer(); writer.Transfer(ring, STEPControl_AsIs)
    if int(writer.Write(str(path))) != 1:
        raise AssertionError('STEP write failed')

work=Path(__file__).resolve().parent/'work'
work.mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir=work) as tmp:
    source = Path(tmp)/'ring.step'
    write_ring(source)
    before = source.read_bytes()
    for positive in (True, False):
        result = draft(source, 'Z', 'section', 4.25, positive)
        view = result['view']
        assert view['inner_loops'] == 1
        assert abs(view['area_mm2']-math.pi*(144-36)) < 1e-5
        assert view['position_mm'] == 4.25
        circles = [e for e in view['drawing']['edges'] if 'radius' in e]
        assert {round(e['radius'], 4) for e in circles} == {6, 12}
    assert source.read_bytes() == before
    projection = draft(source, 'Z')['view']
    assert projection['kind'] == 'projection'
    assert {round(e['radius'], 4) for e in projection['drawing']['edges'] if 'radius' in e} == {6, 12}
    for axis in 'XYZ':
        assert draft(source, axis)['view']['drawing']['edges']
    try:
        draft(source, 'Z', 'section', 20)
        raise AssertionError('outside section accepted')
    except ValueError:
        pass
    worker = subprocess.Popen([sys.executable, str(Path(__file__).with_name('drawing_server.py')), '--port', '18766'], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        for _ in range(50):
            try:
                c = http.client.HTTPConnection('127.0.0.1', 18766, timeout=1)
                c.request('GET', '/health')
                r = c.getresponse();assert r.status == 200;r.read();break
            except OSError:
                time.sleep(.1)
        else:
            raise AssertionError('drawing worker did not start')
        def request(body, origin='null', host='127.0.0.1:18766'):
            conn = http.client.HTTPConnection('127.0.0.1', 18766, timeout=60)
            conn.request('POST', '/view', json.dumps(body), {'Content-Type':'application/json','X-TSM-Drawing':'1','Origin':origin,'Host':host})
            reply=conn.getresponse();return reply.status, json.loads(reply.read())
        payload={'step':base64.b64encode(before).decode(),'axis':'Z','kind':'section','position_mm':4.25}
        status, response=request(payload);assert status==200, response
        assert response['view']['inner_loops']==1
        assert request(payload, origin='https://example.com')[0]==403
        assert request(payload, host='example.com:18766')[0]==403
        assert request({**payload,'path':'C:/Users/user/private.step'})[0]==422
        assert request({'step':'aW52YWxpZA=='})[0]==422
    finally:
        worker.terminate();worker.wait(timeout=10)
print('PASS true B-Rep sections in both directions, retained hole, analytic circles, XYZ projections, source unchanged, loopback worker and request boundaries')
