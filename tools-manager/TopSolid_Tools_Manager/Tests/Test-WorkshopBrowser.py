import json,struct,base64,os
from pathlib import Path
from playwright.sync_api import sync_playwright
enc=lambda fmt,v:base64.b64encode(struct.pack('<'+fmt*len(v),*v)).decode()
mesh=dict(v=enc('f',[0,0,0,10,0,0,0,10,0]),f=enc('I',[0,1,2]),vertices=3,triangles=1,bounds=[[0,0,0],[10,10,0]])
def entry(id,group,label,src='',native=''):
 return dict(id=id,group=group,label=label,source_document_id=src,native_element_id=native,mesh=mesh,status='OK',scope='Fixture')
a=entry('a','Tools','T6 | Test','src6','6');a['mesh']={**mesh,'native_parts':[dict(start=0,length=3,label='Native insert',color='#ffbc00',opacity=.5)]};a['native_cutting']={'functions':[{'native_key':'src6#20','occurrence':'ToolOffset_1','publications':[{'name':'PointCompensation','native_key':'src6#21','target_key':'src6#22','point_scope':'source_document_mm','published_point_mm':[1,2,0]},{'name':'OffsetDescription','text_value':'Left'}]},{'native_key':'src6#30','occurrence':'ToolOffset_2','publications':[{'name':'PointCompensation','native_key':'src6#31','target_key':'foreign#1','point_scope':'foreign_document','published_point_mm':[2,3,0]},{'name':'OffsetDescription','text_value':'Right'}]}]}
a['native_cutting'].update(source_document_id='src6',units='mm');a['native_cutting']['functions'].append(dict(native_key='src6#40',occurrence='ToolOffset_3',publications=[dict(name='PointCompensation',native_key='src6#41',status='basic_geometry_read',point_scope='publication_returned_geometry_unverified',reference_path='direct',published_point_mm=[3,4,0]),dict(name='OffsetDescription',text_value='Basic')]))
b=entry('b','Tools','T8 | Test','src8','8');c=entry('c','Tools','T1 | Test','src1','1');m=entry('machine','Machine','Machine','machine','9')
tools=[dict(native_key='cam#'+n,element_id=n,source_document_id='src'+n,logical_position='T'+n,role='turret',carrier='Turret',pockets=[dict(name='P'+n)]) for n in ['6','8','1']]
d=dict(cam='Fixture – NOT B500',cam_document_id='cam',machine='Fixture',version='9.19.72',mesh_units='mm',entries=[a,b,c,m],tools=[dict(asset='a',t='T6',name='Test',count=1)],operations=[],warnings=[],mounting=dict(schema='tsm-mounting-evidence/1',units='mm',cam_document_id='cam',tools=tools,occurrences=[dict(native_key='cam#101',definition_key='src1#32',definition_transform=[1,0,0,20,0,1,0,0,0,0,1,0,0,0,0,1])]))
root=Path(__file__).resolve().parents[1]/'Documentation'
html=(root/'Dossier.template.html').read_text(encoding='utf-8-sig')
for tag,file in [('MOUNT_ENGINE','MountingEngine.js'),('CUTTING_ROLES','CuttingRoles.js')]:html=html.replace('__TSM_'+tag+'__',(root/file).read_text(encoding='utf-8-sig'))
html=html.replace('__TSM_DOSSIER_DATA__',json.dumps(d).replace('<','\\u003c'))
with sync_playwright() as p:
 browser=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),args=['--no-sandbox','--enable-unsafe-swiftshader']);page=browser.new_page(accept_downloads=True,viewport={'width':1400,'height':1000});errors=[];page.on('pageerror',lambda e:errors.append(str(e)));page.set_content(html,wait_until='load');page.wait_for_timeout(500)
 assert not errors,errors
 assert page.locator('#toolCount').inner_text().startswith('3 / 3')
 page.locator('#toolScope').select_option('unresolved');assert page.locator('#tools .tool-card').count()==2
 page.locator('#toolScope').select_option('all');card=page.locator('#tools .tool-card').filter(has_text='T6');card.locator('.mini-controls button').nth(1).click();assert card.locator('output').inner_text()=='125%';card.locator('select').first.select_option('src6#21');assert card.locator('option[value="src6#31"]').is_disabled();card.locator('.mini-controls button').nth(2).click();assert card.locator('output').inner_text()=='100%'
 page.get_by_text('Diagnostic montage & points de coupe',exact=True).click();assert page.get_by_text('Aucune transformation valide exportée',exact=True).count()==2
 with page.expect_download() as dl:page.get_by_role('button',name='Exporter diagnostic JSON').click()
 result=json.loads(Path(dl.value.path()).read_text());assert len(result['rows'])==3;assert result['collision_ready'] is False;assert sum(r['reason']=='no_valid_transform' for r in result['rows'])==2
 page.evaluate("openAsset('a')")
 assert page.evaluate('sceneRanges[0].o.color')=='#ffbc00'
 page.evaluate("partColors.a={0:'#808080'};rebuildScene(false)");assert page.evaluate('sceneRanges[0].o.color')=='#808080'
 page.locator('#nativeColors').click();assert page.evaluate('sceneRanges[0].o.color')=='#ffbc00'
 page.evaluate("""()=>{const x=document.querySelector('input[aria-label="Opacité T6 | Test"]');x.value=60;x.oninput()}""" );assert abs(page.evaluate('sceneRanges[0].o.opacity')-.3)<1e-8
 page.locator('#resetAppearance').click();assert page.evaluate('sceneRanges[0].o.opacity')==.5
 page.locator('#grayMachine').click();assert page.evaluate('sceneRanges[0].o.color')=='#ffbc00'
 page.locator('#cutPointsToggle').click();pts=page.evaluate('sceneCutPoints()');assert len(pts)==3 and pts[0]['display']==[1,2,0] and pts[1]['display'] is None and pts[2]['display']==[3,4,0] and pts[2]['preview']
 page.locator('#cutPointChoice').select_option(pts[2]['key']);assert 'alignement non vérifié' in page.locator('#cutPointInfo').inner_text();assert page.evaluate('pointColor(sceneCutPoints()[2])')=='#b45309';page.locator('#cutPointChoice').select_option(pts[0]['key']);assert 'X 1.000' in page.locator('#cutPointInfo').inner_text();assert page.locator('#cutPointChoice option').nth(2).is_disabled()
 page.evaluate("composition.find(o=>o.id==='a').offset=[3,4,5];rebuildScene(false)");assert page.evaluate('sceneCutPoints()[0].display')==[4,6,5]
 page.evaluate("composition.find(o=>o.id==='a').offset=[0,0,0];rebuildScene(false)");page.evaluate('captureExcelView()');assert page.evaluate("excelViews.a.png.startsWith('data:image/png;base64,')")
 # Reuse the exact candidate transformation for a synthetic mounted geometry.
 assert page.evaluate("""()=>{const e=entries.get('a'),m=[0,-1,0,10,1,0,0,20,0,0,1,30,0,0,0,1],p=nativeCutPoints(e)[0],a={...e,native_candidate:true,point_display_transform:m};return JSON.stringify(displayPoint(a,{offset:[0,0,0],rotation:[0,0,0]},p))===JSON.stringify([8,21,30])}""")
 page.locator('#cutPointsToggle').click();assert not page.locator('#cutPointsPanel').is_visible();assert not errors,errors
 print('PASS Chromium: inventory, zoom/reset, source and mounted cutting-point transforms, foreign rejection, coordinate selection, Excel capture, color recovery, diagnostic JSON; no JS exceptions')
 browser.close()
