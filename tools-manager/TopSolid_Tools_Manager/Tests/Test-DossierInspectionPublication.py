"""Chromium DOM/OOXML integration, independent of 3D startup. Requires Playwright + Chromium."""
import base64, importlib.util, io, json, os, pathlib, re, tempfile, zipfile
from xml.etree import ElementTree as ET
from playwright.sync_api import sync_playwright
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('dossier_inspection',ROOT/'Build-DossierInspection.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
with tempfile.TemporaryDirectory() as tmp:
    src=pathlib.Path(tmp)/'plan.csv'
    src.write_text('Repère;Valeur;Tolérance;Commentaire;Page;Zone\n1;3;;;1;A\n2;R2;;;1;C\n',encoding='utf-8-sig')
    rows=m.export._control.prepared_rows(m.export._control.read_source(src),'m')
    req=dict(cam_document_id='cam',pn='FICTIF',iso_class='m',review_confirmed=True,iso_confirmed=True,indices=[0,1],evidence_keys=[r['evidence_key'] for r in rows],effective_keys=[r['effective_key'] for r in rows],cap_keys=[rows[0]['effective_key']])
    snapshot=m.snapshot(src,req)
with zipfile.ZipFile(ROOT/'Templates/TopSolid_Modele_Atelier_Pro_v5_3.xlsx') as z:
    bundle={'schema':'tsm-workshop-xlsx/1','run_id':'fixture','parts':[{'name':f,'b64':base64.b64encode(z.read(f)).decode()} for f in z.namelist() if not f.endswith('/')],'images':[]}
data=dict(version='9.19.100',geometry_pipeline='step_only',cam_document_id='cam',run_id='fixture',cam='Fixture',project='Test',machine='Test',entries=[],tools=[],operations=[],warnings=[],inspection=snapshot,excel_bundle=bundle)
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH','/usr/bin/chromium'),args=['--no-sandbox'])
    page=browser.new_page();page.set_content('<!doctype html><html><body></body></html>')
    for name in ['Dossier','Gamme-Config']:
        h=(ROOT/'Documentation'/f'{name}.template.html').read_text(encoding='utf-8-sig')
        def segment(a,b):return h[h.index(a):h.index(b,h.index(a)+len(a))]
        code='\n'.join([segment('function appendCorrectorSheet(','\nfunction '),segment('function appendWorkshopMontages(','\nfunction workbookBytes('),segment('function workbookBytes(','\nfunction exportWorkbook('),segment('function dossierInspection(',"let cfgTab='assets'"),segment('function publicationOptions(','\nfunction publicationPanel('),segment('async function publicationDocument(','\nasync function publishWorkshop('),segment('function configSave(','\nfunction '),next(l for l in h.splitlines() if l.startswith('const pubEscape=')),next(l for l in h.splitlines() if l.startswith('function button(')),next(l for l in h.splitlines() if l.startswith('function validPNG('))])
        # Execute actual functions with a real DOM and real XLSX template. Stub only geometry-dependent contributors.
        prefix="""async data=>{const el=(tag,value,cl)=>{const a=document.createElement(tag);if(value!=null)a.textContent=String(value);if(cl)a.className=cl;return a};const cfg={pages:{},publication:{selected:{'inspection-plan':true}}},entries=new Map(),downloads={},setupCameraStates={},excelViews={},miniStates={},savedViews={},mmConfirmed=false,rawPage='<script type="application/json" id="dossier-data">{}</script>';const configDownload=(n,b)=>{downloads[n]=b};const cfgOperationViews=()=>[],operationCorrectorRows=()=>[],correctorPreparationRows=()=>[],compareToolRows=()=>0;const publicationPages=()=>[{key:'inspection-plan',title:'Gamme de contrôle',category:'Contrôle',defaults:[],lines:inspectionSummary(dossierInspection()),preferred:true,inspection:true}];"""
        suffix="""const root=document.createElement('div');document.body.replaceChildren(root);renderInspectionPage(root);const input=root.querySelector('input[aria-label="Mesure 1 repère 1"]');input.value='3,01';input.dispatchEvent(new Event('input'));for(const b of root.querySelectorAll('button'))b.click();configSave();const publication=await publicationDocument(),xlsx=workbookBytes(data.excel_bundle,{run_id:data.run_id,images:[],views:[]});const bytes=async b=>Array.from(new Uint8Array(await b.arrayBuffer()));return {rows:root.querySelectorAll('tbody tr').length,cap:await bytes(downloads['Controle-SPC.cap']),csv:await bytes(downloads['Controle-cotes.csv']),saved:await downloads['Gamme-Config-prepare.html'].text(),publication,xlsx:await bytes(xlsx)}}"""
        r=page.evaluate(prefix+'\n'+code+'\n'+suffix,data)
        assert r['rows']==2
        assert bytes(r['cap'])==base64.b64decode(snapshot['cap_b64']) and bytes(r['csv'])==base64.b64decode(snapshot['csv_b64'])
        saved=json.loads(re.search('id="dossier-data">(.*?)</script>',r['saved'],re.S)[1]);assert saved['inspection']['measurements'][rows[0]['effective_key']][0]=='3,01'
        assert 'inspection-table' in r['publication'] and '3,01' in r['publication'] and 'Hors CAP' in r['publication']
        with zipfile.ZipFile(io.BytesIO(bytes(r['xlsx']))) as z:
            assert z.testzip() is None
            ns={'m':'http://schemas.openxmlformats.org/spreadsheetml/2006/main','r':'http://schemas.openxmlformats.org/officeDocument/2006/relationships','p':'http://schemas.openxmlformats.org/package/2006/relationships'}
            wb=ET.fromstring(z.read('xl/workbook.xml'));sh=next(x for x in wb.findall('.//m:sheet',ns) if x.attrib['name']=='Contrôle cotes');rid=sh.attrib['{'+ns['r']+'}id'];rels=ET.fromstring(z.read('xl/_rels/workbook.xml.rels'));target=next(x.attrib['Target'] for x in rels if x.attrib['Id']==rid);path='xl/'+target
            sheet=ET.fromstring(z.read(path));values=[t.text for t in sheet.findall('.//m:t',ns)];assert '3,01' in values and 'Hors CAP' in values and 'FICTIF' in values
            assert len(sheet.findall('.//m:row',ns))==3
            # Verify workbook relationships and all XML parts parse, and no formulas are generated from text.
            assert not sheet.findall('.//m:f',ns)
            for f in z.namelist():
                if f.endswith(('.xml','.rels')): ET.fromstring(z.read(f))
        print('PASS',name,'actual DOM, exact CAP/CSV, saved measurements, HTML publication, valid XLSX worksheet')
    browser.close()
