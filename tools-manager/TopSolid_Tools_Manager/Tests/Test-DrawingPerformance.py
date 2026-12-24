import sys,io,json,base64,math,time,threading,urllib.request
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'CadBackend'))
from OCP.STEPControl import STEPControl_Writer,STEPControl_AsIs
from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox,BRepPrimAPI_MakeCylinder
from OCP.BRepAlgoAPI import BRepAlgoAPI_Cut
from OCP.gp import gp_Pnt,gp_Ax2,gp_Dir
import draft_views as dv
import drawing_server as server
# 20x16x8 block centred on the origin with a through hole Ø4 on Z (CadQuery-free since the OCP-only runtime).
block=BRepPrimAPI_MakeBox(gp_Pnt(-10,-8,-4),20,16,8).Shape()
hole=BRepPrimAPI_MakeCylinder(gp_Ax2(gp_Pnt(0,0,-5),gp_Dir(0,0,1)),2,10).Shape()
shape=BRepAlgoAPI_Cut(block,hole).Shape()
w=STEPControl_Writer();w.Transfer(shape,STEPControl_AsIs);buf=io.BytesIO();assert int(w.WriteStream(buf))==1;raw=buf.getvalue()
t=time.perf_counter();section=dv.draft(raw,kind='section');fast=time.perf_counter()-t
v=section['view'];assert v['face_count']==1 and v['inner_loops']==1;assert abs(v['area_mm2']-(320-math.pi*4))<1e-5;assert any(e['kind']=='CIRCLE' and abs(e['radius']-2)<1e-8 for e in v['drawing']['edges']);assert v['context'] is False
imports=dv._STATS['imports'];projection=dv.draft(raw,axis='X');assert dv._STATS['imports']==imports
full=dv.draft(raw,kind='section',context=True);assert abs(full['view']['area_mm2']-v['area_mm2'])<1e-8 and full['view']['context'] is True
http=server.ThreadingHTTPServer(('127.0.0.1',0),server.Handler);thread=threading.Thread(target=http.serve_forever,daemon=True);thread.start();url=f'http://127.0.0.1:{http.server_port}/view'
def request():
 payload=json.dumps({'step':base64.b64encode(raw).decode(),'kind':'section','axis':'Z','context':False}).encode();r=urllib.request.Request(url,data=payload,headers={'Content-Type':'application/json','Origin':'null','X-TSM-Drawing':'1'});return json.load(urllib.request.urlopen(r,timeout=30))
a=request();saved=dv.draft
def unexpected(*args,**kwargs):raise AssertionError('A cached view must not recalculate')
dv.draft=unexpected;t=time.perf_counter();b=request();repeat=time.perf_counter()-t;dv.draft=saved;http.shutdown();http.server_close();assert a==b
print(json.dumps({'exact_section_seconds':round(fast,4),'cached_HTTP_seconds':round(repeat,4),'shape_imports':dv._STATS['imports'],'inner_loops':v['inner_loops'],'area_mm2':round(v['area_mm2'],6),'checks':'exact section area/radius, full context, STEP reuse, HTTP cache bypass'}))
