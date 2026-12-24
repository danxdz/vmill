"""Standalone inspection workflow. CAP editor preserves the original V10 engine."""
import importlib.util, sys, os, csv, io, json, hashlib, subprocess, threading, queue, tempfile
from pathlib import Path
from decimal import Decimal
import tkinter as tk
from tkinter import ttk, filedialog, messagebox, simpledialog
ROOT=Path(__file__).resolve().parent

def load(name,file):
    spec=importlib.util.spec_from_file_location(name,ROOT/file);m=importlib.util.module_from_spec(spec);sys.modules[name]=m;spec.loader.exec_module(m);return m
export=load('standalone_export','Export-DraftingSelection.py');control=export._control
EDITS=Path(os.environ.get('LOCALAPPDATA',str(Path.home()))) / 'SPC-Standalone' / 'Corrections.json'
COLS=[('marker','Repère',76),('source_column_5','Page',55),('source_column_6','Zone',65),('label','Cote source',165),('type','Type',85),('nominal','Nominal',85),('unit','Unité',50),('lower','Tol −',75),('upper','Tol +',75),('minimum','Min',90),('maximum','Max',90),('fit_code','ISO 286',75),('compound_part','Composante',92),('native_angle_deg','Angle API °*',95),('tolerance_origin','Origine',240),('inspection_comment','Commentaire',160),('status','Statut',160)]

def eligible(r, experimental=False, attributes=False):
    if attributes and export.attribute_eligible(r):return True
    return r.get('status') in {'limits-from-table-review','limits-from-native-review','limits-from-iso-proposal','limits-from-fit-review','limits-from-manual-review'} and (r.get('unit'),r.get('type')) in export.CAP_KINDS and r.get('chamfer_angle') is None and (experimental or (r.get('unit'),r.get('type')) not in export.EXPERIMENTAL_KINDS)

def import_reviewed(headers, records, path):
    columns=next((c for c in (export.COLUMNS,export.LEGACY_COLUMNS) if headers==[label for _,label in c]),None)
    if columns is None: raise ValueError('En-tête de contrôle non reconnu.')
    expected=[label for _,label in columns]
    rev='IMPORT SHA256:'+hashlib.sha256(path.read_bytes()).hexdigest()
    result=[];seen=set()
    def val(v):return None if v=='' else v
    for i,values in enumerate(records):
        if len(values)!=len(expected):raise ValueError('Nombre de colonnes invalide.')
        r={key:None for key,_ in export.COLUMNS};r.update({key:val(v) for (key,_),v in zip(columns,values)})
        if not r['marker']:raise ValueError('Repère requis.')
        r['label']=r['label'] or ''
        key=(r['document'],r['revision'],r['table_id'],r['marker'],r['element_key'])
        if key in seen:raise ValueError('Identité dupliquée.')
        seen.add(key)
        status=r['status'];origin=r['tolerance_origin']
        for k in ('nominal','lower','upper','minimum','maximum','native_nominal_mm','native_angle_deg','chamfer_angle','compound_angle_deg','shorter_side_mm'):
            if r.get(k) is not None:r[k]=control.f(control.strict_decimal(r[k]))
        r.update(document=r['document'] or path.stem,revision=r['revision'] or rev,source='reviewed-import',row=i,import_source=rev,imported_tolerance_origin=origin,imported_status=status,tolerance_origin=('Import contrôle - plan à vérifier | '+(origin or '')).strip(' |'),iso_class=None)
        if status in {'limits-from-table-review','limits-from-native-review','limits-from-iso-proposal','limits-from-fit-review','limits-from-manual-review'}:
            if any(r[k] is None for k in ('nominal','lower','upper','minimum','maximum')):raise ValueError('Limites incomplètes : '+str(r['marker']))
            n,lo,hi,mi,ma=(Decimal(r[k]) for k in ('nominal','lower','upper','minimum','maximum'))
            # Excel decimal roundoff may require tolerance-free comparison after a fixed
            # precision normalization; use strict equality rather than silently accepting mismatch.
            if lo>=hi or n+lo!=mi or n+hi!=ma or mi<0:raise ValueError('Limites incohérentes : '+str(r['marker']))
            if (r['unit'],r['type']) not in export.CAP_KINDS:raise ValueError('Type ou unité non pris en charge.')
            r['status']='limits-from-manual-review'
        else:
            r.update(lower=None,upper=None,minimum=None,maximum=None,status=status if status in ('basic-reference','possible-basic-reference','datum-reference','visual-review','gps-table-review','gps-table-conflict','surface-review','placeholder-review') else 'tolerance-unresolved' if r['nominal'] is not None else 'nominal-missing')
        result.append(r)
    if not result:raise ValueError('Tableau vide.')
    return result

def import_csv(path):
    text=path.read_text(encoding='utf-8-sig');records=list(csv.reader(io.StringIO(text,newline=''),delimiter=';',strict=True))
    if not records:raise ValueError('CSV vide.')
    if records[0] in ([label for _,label in export.COLUMNS],[label for _,label in export.LEGACY_COLUMNS]):return import_reviewed(records[0],[r for r in records[1:] if any(r)],path)
    return control.read_topsolid_csv(path)

def import_excel(path):
    """Strict data-only literal table; no formula evaluation or guessed mappings."""
    try: from openpyxl import load_workbook
    except ImportError: raise ValueError('Excel XLSX : installez openpyxl avec Installer-Excel.cmd. CSV disponible sans dépendance.')
    wb=load_workbook(path,read_only=True,data_only=False)
    try:
        ws=wb.active; data=[]; width=None
        for row in ws.iter_rows():
            if any(cell.data_type=='f' for cell in row): raise ValueError('Formule Excel non prise en charge : coller les valeurs uniquement.')
            values=[str(cell.value) if cell.value is not None else '' for cell in row]
            if not any(values): continue
            if width is None: width=len(values)
            if len(values)>width and any(values[width:]): raise ValueError('Colonnes supplémentaires non reconnues.')
            data.append((values+['']*width)[:width])
    finally: wb.close()
    if data and data[0] in ([label for _,label in export.COLUMNS],[label for _,label in export.LEGACY_COLUMNS]):return import_reviewed(data[0],data[1:],path)
    if not data or data[0] not in (['Repère','Valeur','Tolérance','Commentaire','Page','Zone'],['Repère','Valeur','Tolérance','Commentaire']): raise ValueError('En-tête attendu : Repère | Valeur | Tolérance | Commentaire | Page | Zone.')
    rev='XLSX SHA256:'+hashlib.sha256(path.read_bytes()).hexdigest();seen=set();rows=[]
    for i,raw in enumerate(data[1:]):
        if not raw[0].isdigit() or int(raw[0])<1 or int(raw[0]) in seen: raise ValueError('Repère invalide ou dupliqué : '+raw[0])
        seen.add(int(raw[0]));rows.append(control.table_row(raw+['']*(6-len(raw)),path.stem,rev,None,i,'topsolid-csv'))
    if not rows: raise ValueError('Tableau vide.')
    control.flag_csv_basic_candidates(rows)
    return control.expand_compound_rows(rows)

def xlsx_export(rows,path):
    try: from openpyxl import Workbook
    except ImportError: raise ValueError('Excel XLSX : installez openpyxl avec Installer-Excel.cmd.')
    from openpyxl.styles import Font, PatternFill, Alignment
    from openpyxl.utils import get_column_letter
    wb=Workbook();ws=wb.active;ws.title='Contrôle cotes';ws.append([v for _,v in export.COLUMNS])
    for current,row in enumerate(rows,2):
        for j,(key,_) in enumerate(export.COLUMNS,1):
            val=row.get(key);cell=ws.cell(current,j)
            if isinstance(val,(list,tuple)):val=' / '.join(map(str,val)) or None
            if val is None: continue
            if key in export.NUMERIC:
                d=Decimal(str(val));number=float(d)
                if Decimal(str(number))==d:cell.value=number;cell.number_format='0.0000########'
                else:cell.value=str(val);cell.data_type='s'
            else: cell.value=str(val);cell.data_type='s'
    for c in ws[1]: c.fill=PatternFill('solid',fgColor='183744');c.font=Font(color='FFFFFF',bold=True);c.alignment=Alignment(wrap_text=True)
    ws.freeze_panes='A2';ws.auto_filter.ref=ws.dimensions
    for j,(key,title) in enumerate(export.COLUMNS,1): ws.column_dimensions[get_column_letter(j)].width=min(44,max(13,len(title)+3))
    buf=io.BytesIO();wb.save(buf);wb.close();export.atomic_write(path,buf.getvalue())

class InspectionApp:
    def __init__(self,root):
        self.root=root;root.title('SPC Atelier — Contrôle cotes');root.geometry('1280x760');root.minsize(850,480)
        self.pdf_path=None;self.base_raw=[];self.raw=[];self.rows=[];self.path=None;self.filters={};self.order=None;self.busy=False;self.messages=queue.Queue()
        self.grade=tk.StringVar(value='m');self.scope=tk.StringVar(value='Toutes');self.pn=tk.StringVar();self.status=tk.StringVar(value='Ouvrir un CSV, XLSX ou audit TopSolid.');self.search=tk.StringVar()
        try:self.edits=control.read_edits(EDITS)
        except Exception as e:self.edits={};messagebox.showwarning('Corrections',str(e),parent=root)
        self.source_edits_path=EDITS.with_name('SourceCorrections.json')
        try:self.source_edits=control.read_edits(self.source_edits_path)
        except Exception as e:self.source_edits={};messagebox.showwarning('Transcriptions',str(e),parent=root)
        outer=ttk.Frame(root,padding=12);outer.pack(fill='both',expand=True)
        top=ttk.Frame(outer);top.pack(fill='x',pady=(0,8));ttk.Label(top,text='SPC Atelier',font=('Segoe UI',18,'bold')).pack(side='left');ttk.Label(top,text='Inspection et préparation CAP',foreground='#607080').pack(side='left',padx=14)
        bar=ttk.Frame(outer);bar.pack(fill='x',pady=(0,8));self.read_btn=ttk.Button(bar,text='Lire TopSolid',command=self.read_ts);self.read_btn.pack(side='left');ttk.Button(bar,text='Importer',command=self.open).pack(side='left',padx=4)
        ttk.Label(bar,text='PN').pack(side='left',padx=(8,3));ttk.Entry(bar,textvariable=self.pn,width=16).pack(side='left');ttk.Label(bar,text='ISO 2768').pack(side='left',padx=(9,3));combo=ttk.Combobox(bar,textvariable=self.grade,values=('m','f','off'),width=5,state='readonly');combo.pack(side='left');combo.bind('<<ComboboxSelected>>',lambda e:self.refresh())
        ttk.Combobox(bar,textvariable=self.scope,values=('Toutes','Sélection'),width=12,state='readonly').pack(side='left',padx=6)
        ttk.Button(bar,text='CSV Excel',command=lambda:self.save('csv')).pack(side='left',padx=3);ttk.Button(bar,text='CAP SPC',command=lambda:self.save('cap')).pack(side='left',padx=3)
        more=ttk.Menubutton(bar,text='Plus…');menu=tk.Menu(more,tearoff=False);more['menu']=menu
        for label,cmd in [('Aperçu SPC',lambda:self.save('preview')),('Rapport HTML',lambda:self.save('html')),('CAP angles/GPS (essai)',lambda:self.save('cap-test')),('Excel XLSX',lambda:self.save('xlsx')),('Ouvrir / éditer CAP',self.legacy),('Corriger sélection',self.edit),('Restaurer texte du plan',self.restore_source),('Ouvrir PDF original',self.open_pdf),('Compléter depuis PDF du plan',self.supplement_pdf),('Annuler transcription',self.reset_source),('Enregistrer la lecture…',self.save_audit),('Annuler correction',self.reset),('Effacer filtres',self.clear_filters)]:menu.add_command(label=label,command=cmd)
        more.pack(side='left',padx=4)
        controls=ttk.Frame(outer);controls.pack(fill='x',pady=(0,6));ttk.Button(controls,text='Tout sélectionner',command=self.select_all).pack(side='left');ttk.Button(controls,text='Désélectionner',command=lambda:self.grid.selection_remove(*self.grid.selection())).pack(side='left',padx=4);ttk.Label(controls,text='Rechercher').pack(side='left',padx=(8,3));ttk.Entry(controls,textvariable=self.search,width=25).pack(side='left');ttk.Label(controls,text='Double-clic : corriger · clic droit : filtrer').pack(side='right')
        frame=ttk.Frame(outer);frame.pack(fill='both',expand=True);frame.rowconfigure(0,weight=1);frame.columnconfigure(0,weight=1)
        self.grid=ttk.Treeview(frame,columns=[k for k,_,_ in COLS],show='headings',selectmode='extended');self.grid.grid(row=0,column=0,sticky='nsew')
        for k,title,width in COLS:self.grid.heading(k,text=title,command=lambda k=k:self.sort(k));self.grid.column(k,width=width,minwidth=45,stretch=False)
        sy=ttk.Scrollbar(frame,orient='vertical',command=self.grid.yview);sx=ttk.Scrollbar(frame,orient='horizontal',command=self.grid.xview);self.grid.configure(yscrollcommand=sy.set,xscrollcommand=sx.set);sy.grid(row=0,column=1,sticky='ns');sx.grid(row=1,column=0,sticky='ew')
        self.grid.tag_configure('review',foreground='#9c650f');self.grid.bind('<Double-1>',lambda e:self.edit());self.grid.bind('<Control-a>',lambda e:(self.select_all(),'break')[1]);self.grid.bind('<Button-3>',self.filter_header)
        self.search.trace_add('write',lambda *_:self.render());ttk.Label(outer,textvariable=self.status,wraplength=1050).pack(fill='x',pady=(8,0));root.after(100,self.poll)
    def report(self,e):messagebox.showerror('SPC Atelier',str(e),parent=self.root)
    def select_all(self):self.grid.selection_set(*self.grid.get_children())
    def clear_filters(self):self.filters={};self.search.set('');self.render()
    def open(self):
        if self.busy:return
        path=filedialog.askopenfilename(parent=self.root,filetypes=[('Plans / Excel / audit','*.csv *.xlsx *.json'),('CAP SPC','*.cap *.txt'),('Tous','*.*')]);
        if not path:return
        if Path(path).suffix.lower() in ('.cap','.txt'):self.legacy(path);return
        self.load(Path(path))
    def load(self,path):
        try:
            raw=import_excel(path) if path.suffix.lower()=='.xlsx' else import_csv(path) if path.suffix.lower()=='.csv' else control.read_source(path)
            if any(r.get('source')=='reviewed-import' for r in raw) and not messagebox.askyesno('Contrôle importé','Les limites importées ne sont pas des tolérances natives. Vérifier leur origine, notamment ISO, sur le plan avant CAP. Continuer ?',parent=self.root):return
            self.pdf_path=None
            # PDF evidence must be verified against the current drawing, never silently reused.
            self.source_edits={k:v for k,v in self.source_edits.items() if not v.get('pdf_sha256')}
            derived=control.recover_source_rows(raw,self.source_edits);rows=control.prepared_rows(derived,self.grade.get(),self.edits)
            self.base_raw=raw;self.raw=derived;self.rows=rows;self.grid.selection_remove(*self.grid.selection());self.path=path;self.filters={};self.search.set('');self.pn.set('');self.render()
        except Exception as e:self.report(e)
    def refresh(self):
        try:self.raw=control.recover_source_rows(self.base_raw,self.source_edits);self.rows=control.prepared_rows(self.raw,self.grade.get(),self.edits);self.render()
        except Exception as e:self.report(e)
    def render(self):
        old=set(self.grid.selection());self.grid.delete(*self.grid.get_children());q=self.search.get().casefold();ids=[i for i,r in enumerate(self.rows) if all(str(r.get(k) or '')==v for k,v in self.filters.items()) and (not q or q in ' '.join(str(v) for v in r.values()).casefold())]
        if self.order:
            k,reverse=self.order
            def key(i):
                v=self.rows[i].get(k)
                if v is None:return (1,'')
                if k in ('nominal','lower','upper','minimum','maximum','marker'):
                    try:return (0,0,Decimal(str(v)))
                    except Exception:pass
                return (0,1,str(v).casefold())
            ids.sort(key=key,reverse=reverse)
        for i in ids:
            r=self.rows[i];self.grid.insert('', 'end',iid=str(i),values=[('Valeur non lue' if k=='label' and not r.get(k) else r.get(k) if r.get(k) is not None else '') for k,_,_ in COLS],tags=('review',) if not eligible(r) or r.get('iso_class') else ())
        self.grid.selection_set(*[str(i) for i in ids if str(i) in old]);self.status.set(f'{len(self.rows)} cotes • {len(ids)} visibles • {sum(map(eligible,self.rows))} CAP standard • {sum(eligible(r,True) and not eligible(r) for r in self.rows)} angles/GPS test • {sum(map(export.attribute_eligible,self.rows))} attributs possibles • ISO proposé : vérifier le plan. Angles/GPS : CAP TEST uniquement (non validé).')
        if any(r.get('source')=='native-dimension' and r.get('status')=='tolerance-unresolved' for r in self.rows):
            self.status.set(self.status.get()+' | Tolérances API incomplètes : importer le tableau CSV TopSolid ou vérifier chaque cote.')
    def sort(self,k):self.order=(k,not self.order[1] if self.order and self.order[0]==k else False);self.render()
    def filter_header(self,e):
        if self.grid.identify_region(e.x,e.y)!='heading':return
        k=COLS[int(self.grid.identify_column(e.x)[1:])-1][0];menu=tk.Menu(self.root,tearoff=False)
        def setfilter(v):
            if v is None:self.filters.pop(k,None)
            else:self.filters[k]=v
            self.render()
        menu.add_command(label='Toutes les valeurs',command=lambda:setfilter(None))
        for v in sorted({str(r.get(k) or '') for r in self.rows})[:200]:menu.add_command(label=v or '(vide)',command=lambda v=v:setfilter(v))
        menu.tk_popup(e.x_root,e.y_root)
    def edit(self):
        if self.busy:return
        ids=self.grid.selection()
        if len(ids)!=1:messagebox.showinfo('Correction','Sélectionnez une cote.',parent=self.root);return
        i=int(ids[0]);r=self.rows[i];raw=self.raw[i]
        if raw.get('type') in ('basic','datum','qualitative','geometric','surface'):
            self.report('Caractéristique spéciale : conserver sa nature. Consulter le plan complet.');return
        if raw.get('status')=='possible-basic-reference' and not messagebox.askyesno('Cote théorique possible','Confirmer sur le plan que cette cote N’EST PAS une cote théorique encadrée et possède des limites propres ?',parent=self.root):return
        if r.get('nominal') is None and not raw.get('source_recovery'):self.restore_source();return
        dlg=tk.Toplevel(self.root);dlg.title('Correction locale — '+str(r['marker']));dlg.transient(self.root);dlg.grab_set();f=ttk.Frame(dlg,padding=15);f.pack(fill='both',expand=True)
        fields={}
        defs=[('type','Type',r.get('type') or 'linear',('linear','diameter','radius','chamfer','angle')),('nominal','Nominal',r.get('nominal') or r.get('native_angle_deg') or '',None),('lower','Tolérance basse',r.get('lower') or '',None),('upper','Tolérance haute',r.get('upper') or '',None),('fit_code','Ajustement',r.get('fit_code') or '',('', 'H7','h6','g6','u8','U8')),('mode','Méthode','fit' if r.get('status')=='limits-from-fit-review' else 'angle-iso' if r.get('type')=='angle' and self.grade.get()!='off' else 'edge-iso' if r.get('type')=='chamfer' and self.grade.get()!='off' else 'manual',('manual','general-verified','fit','edge-iso','radius-iso','angle-iso')),('shorter_side','Côté court (mm)',r.get('shorter_side_mm') or '',None),('comment','Commentaire',r.get('inspection_comment') or '',None)]
        for n,(k,title,value,opts) in enumerate(defs):
            ttk.Label(f,text=title).grid(row=n,column=0,sticky='w',pady=4);v=tk.StringVar(value=value);fields[k]=v;w=ttk.Combobox(f,textvariable=v,values=opts,state='readonly',width=32) if opts else ttk.Entry(f,textvariable=v,width=35);w.grid(row=n,column=1,sticky='ew',pady=4)
        ttk.Label(f,text='Source : '+str(r.get('label'))+'\nedge-iso : arête / chanfrein ; radius-iso : rayon ordinaire ; angle-iso : côté court vérifié (mm). Angles en degrés.',wraplength=460).grid(row=8,column=0,columnspan=2,sticky='w',pady=8)
        def submit():
            e={k:v.get() for k,v in fields.items()};e.update(confirmed=True,unit='°' if e['type']=='angle' else 'mm',iso_class=self.grade.get());
            if e['mode']=='general-verified':
                if not messagebox.askyesno('Tolérance individuelle','Confirmer sur cette cote du plan nominal : aucune tolérance individuelle, cote non théorique, classe ISO applicable ?',parent=dlg):return
                e['individual_tolerance_checked']=True
            if not messagebox.askyesno('Vérification','Confirmer les valeurs et la méthode sur le plan original ?',parent=dlg):return
            try:
                new=control.update_edits(self.raw,self.edits,{'changes':[{'key':control.row_key(raw),'edit':e}]});control.write_edits(EDITS,new);self.edits=new;dlg.destroy();self.refresh()
            except Exception as ex:messagebox.showerror('Correction',str(ex),parent=dlg)
        ttk.Button(f,text='Enregistrer',command=submit).grid(row=9,column=1,sticky='e');ttk.Button(f,text='Annuler',command=dlg.destroy).grid(row=9,column=0,sticky='w')
    def _selected_source(self):
        ids=self.grid.selection()
        if len(ids)!=1:raise ValueError('Sélectionnez une seule cote.')
        raw=self.raw[int(ids[0])];key=raw.get('source_parent_key') or control.row_key(raw)
        base=next((x for x in self.base_raw if control.row_key(x)==key),None)
        if base is None:raise ValueError('Source introuvable. Relire le plan.')
        return key,base
    def restore_source(self):
        if self.busy:return
        try:key,base=self._selected_source()
        except Exception as e:self.report(e);return
        current=self.source_edits.get(key,{})
        text=simpledialog.askstring('Transcription du plan','Repère '+str(base['marker'])+' — Page '+str(base.get('source_column_5') or '—')+' · Zone '+str(base.get('source_column_6') or '—')+'\nSaisir exactement la cote du plan (ex. 1,3 × 45° ou Ø25 u8).',initialvalue=current.get('text',base.get('native_display') or ((str(base['native_angle_deg'])+'°') if base.get('native_angle_deg') else (base.get('label') or ''))),parent=self.root)
        if text is None:return
        tol=simpledialog.askstring('Tolérance du plan','Tolérance individuelle lue sur le plan (vide seulement si aucune).',initialvalue=current.get('tolerance',base.get('tolerance_raw') or ''),parent=self.root)
        if tol is None:return
        try:
            control.recover_source_row(base,text,tol)
            if not messagebox.askyesno('Vérification','Confirmer la transcription exacte du plan ? Le fichier source reste inchangé.',parent=self.root):return
            new=dict(self.source_edits);new[key]={'text':text,'tolerance':tol,'confirmed':True}
            derived=control.recover_source_rows(self.base_raw,new);control.prepared_rows(derived,self.grade.get(),self.edits)
            control.write_edits(self.source_edits_path,new);self.source_edits=new;self.grid.selection_remove(*self.grid.selection());self.refresh()
        except Exception as e:self.report(e)
    def open_pdf(self):
        if not self.pdf_path or not self.pdf_path.is_file():self.report('Aucun PDF original associé.');return
        if os.name=='nt':os.startfile(str(self.pdf_path))
        else:self.report(str(self.pdf_path))
    def supplement_pdf(self,path=None):
        if self.busy:return
        if not self.base_raw:self.report('Lire le plan ou importer son CSV en premier.');return
        if path is None:path=filedialog.askopenfilename(parent=self.root,filetypes=[('PDF du plan','*.pdf')])
        if not path:return
        try:
            from PDF_Recovery import propose_pdf
            path=Path(path);proposals=propose_pdf(path,self.base_raw,control)
            proposals=[p for p in proposals if p['key'] not in self.source_edits]
            if not proposals:messagebox.showinfo('PDF','Aucune cote manquante récupérable automatiquement.',parent=self.root);return
            summary='\n'.join(str(p['marker'])+' : '+p['text'] for p in proposals)
            if not messagebox.askyesno('Vérifier le plan PDF','Confirmer le PN, la révision, les valeurs et l’absence de tolérance individuelle :\n\n'+summary,parent=self.root):return
            new=dict(self.source_edits)
            for p in proposals:new[p['key']]=dict(text=p['text'],tolerance=p['tolerance'],confirmed=True,pdf_sha256=p['pdf_sha256'],pdf_page=p['pdf_page'])
            derived=control.recover_source_rows(self.base_raw,new);control.prepared_rows(derived,self.grade.get(),self.edits)
            data=path.read_bytes();sha=hashlib.sha256(data).hexdigest()
            if any(p['pdf_sha256']!=sha for p in proposals):raise ValueError('PDF modifié pendant la lecture.')
            if self.pdf_path!=path:
                folder=EDITS.parent/'Audits'/('PDF-'+next(tempfile._get_candidate_names()));folder.mkdir(parents=True,exist_ok=False)
                self.pdf_path=folder/'Plan-original.pdf';export.atomic_write(self.pdf_path,data)
            # Keep source corrections with the saved original, not as stale automatic global overrides.
            evidence={p['key']:new[p['key']] for p in proposals}
            export.atomic_write(self.pdf_path.with_name('PDF-Recovery.json'),json.dumps(evidence,ensure_ascii=False,indent=2).encode('utf-8'))
            self.source_edits=new;self.grid.selection_remove(*self.grid.selection());self.refresh()
            self.status.set(self.status.get()+f' | PDF : {len(proposals)} valeurs complétées')
        except Exception as e:self.report(e)
    def save_audit(self):
        if self.busy:return
        try:
            if not self.path or self.path.suffix.lower()!='.json':raise ValueError('Lire TopSolid ou importer un audit brut en premier.')
            data=self.path.read_bytes();obj=json.loads(data.decode('utf-8-sig'))
            if obj.get('schema')!='tsm-drafting-dimensions-audit/1':raise ValueError('Audit natif non disponible.')
            path=filedialog.asksaveasfilename(parent=self.root,initialfile='Drafting-dimensions.json',defaultextension='.json',filetypes=[('Audit JSON','*.json')]);
            if path:
                control.copy_audit_companion(self.path,Path(path))
                export.atomic_write(Path(path),data);self.status.set('Audit enregistré : '+path)
        except Exception as e:self.report(e)
    def reset_source(self):
        if self.busy:return
        try:
            key,_=self._selected_source()
            if key not in self.source_edits:return
            if not messagebox.askyesno('Transcription','Annuler la transcription et retrouver la cote brute ?',parent=self.root):return
            new=dict(self.source_edits);del new[key];control.write_edits(self.source_edits_path,new);self.source_edits=new;self.grid.selection_remove(*self.grid.selection());self.refresh()
        except Exception as e:self.report(e)
    def reset(self):
        if self.busy:return
        ids=self.grid.selection()
        if not ids:return
        try:
            new=control.update_edits(self.raw,self.edits,{'changes':[{'key':control.row_key(self.raw[int(i)]),'edit':None} for i in ids]});control.write_edits(EDITS,new);self.edits=new;self.refresh()
        except Exception as e:self.report(e)
    def save(self,mode):
        if self.busy:return
        try:
            indices=range(len(self.rows)) if self.scope.get()=='Toutes' else sorted(map(int,self.grid.selection()));rows=[self.rows[i] for i in indices]
            if not rows:raise ValueError('Aucune cote sélectionnée.')
            experimental=mode=='cap-test'
            if experimental:
                if not messagebox.askyesno('CAP EXPÉRIMENTAL','Export angles/GPS non validé dans SPC Vision. Utiliser uniquement une base de test isolée. Continuer ?',parent=self.root):return
                mode='cap'
            if mode in ('cap','preview'):
                pn=self.pn.get().strip()
                if not pn:raise ValueError('PN obligatoire.')
                attrs=[r for r in rows if export.attribute_eligible(r)]
                include_attrs=bool(attrs) and messagebox.askyesno('Contrôles par attribut','Inclure ces exigences comme contrôles conformité/non-conformité (type A, sans cote numérique) ? Vérifier le critère et la méthode sur le plan :\n\n'+'\n'.join(str(r['marker'])+' : '+r['label'] for r in attrs),parent=self.root)
                ready=[r for r in rows if eligible(r,experimental,include_attrs)];blocked=[str(r['marker'])+' '+str(r['label'])+' — '+str(r.get('status')) for r in rows if not eligible(r,experimental,include_attrs)]
                if not ready:raise ValueError('Aucune cote CAP admissible.')
                if blocked and self.scope.get()=='Sélection':raise ValueError('Corrigez ou désélectionnez : '+', '.join(blocked))
                msg=f'{len(ready)} caractéristiques, {len(blocked)} exclusions.\nVérifier que le plan est en cotation nominale (pas médiane).\nConfirmer PN, révision, tolérances explicites et ISO sur le plan ?'
                if blocked:msg+='\nExclus : '+', '.join(blocked)
                if not messagebox.askyesno('Validation du plan',msg,parent=self.root):return
                payload=export.cap_payload(ready,pn,True,experimental,include_attrs)
                if mode=='preview':
                    doc=export.spc.parse_cap_text(payload.decode('utf-16'));win=tk.Toplevel(self.root);win.title('Aperçu CAP');t=tk.Text(win,wrap='none',width=115,height=22);t.pack(fill='both',expand=True);t.insert('1.0','Label | LIT | LST | Cible | LIC | LSC | LIA | LSA\n'+'\n'.join((' | '.join([r.fields[0],*r.fields[20:27]]) if r.fields[export.spc.IDX_TYPE]!='A' else r.fields[0]+' | Attribut : conformité / non-conformité') for r in doc.records)+'\n\nHORS CAP / À CONTRÔLER :\n'+'\n'.join(blocked));t.configure(state='disabled');return
            elif mode=='csv':payload=export.csv_payload(rows)
            elif mode=='html':payload=control.make_html(rows).encode('utf-8')
            path=filedialog.asksaveasfilename(parent=self.root,defaultextension='.'+mode,filetypes=[(mode.upper(),'*.'+mode)])
            if not path:return
            if Path(path).suffix.lower()!='.'+mode:raise ValueError('Extension invalide.')
            if mode=='xlsx':xlsx_export(rows,Path(path))
            else:export.atomic_write(Path(path),payload)
            self.status.set('Export terminé : '+path)
        except Exception as e:self.report(e)
    def legacy(self,path=None):
        try:subprocess.Popen([sys.executable,str(ROOT/'SPC_Vision_V10.py'),*([str(path)] if path else [])],cwd=str(ROOT))
        except Exception as e:self.report(e)
    def read_ts(self):
        if self.busy:return
        if os.name!='nt':self.report('Lecture TopSolid disponible sur Windows. Import audit/CSV disponible.');return
        self.busy=True;self.read_btn.configure(state='disabled');self.status.set('Lecture TopSolid en cours… sélectionner le plan si demandé.')
        out=EDITS.parent/'Audits'/('Audit-'+next(tempfile._get_candidate_names()));out.parent.mkdir(parents=True,exist_ok=True)
        def worker():
            try:
                p=subprocess.run(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-STA','-File',str(ROOT/'Read-DraftingDimensions.ps1'),'-OutputDirectory',str(out),'-SelectDrawing'],capture_output=True,timeout=300)
                self.messages.put((p.returncode,out/'Drafting-dimensions.json',(p.stdout+p.stderr).decode(errors='replace')))
            except Exception as e:self.messages.put((1,out/'Drafting-dimensions.json',str(e)))
        threading.Thread(target=worker,daemon=True).start()
    def poll(self):
        try:
            code,path,log=self.messages.get_nowait();self.busy=False;self.read_btn.configure(state='normal')
            if code==0:
                self.load(path)
                if self.path==path:
                    try:
                        audit=json.loads(path.read_text(encoding='utf-8-sig'));ms=sum(d.get('read_elapsed_ms',0) for d in audit.get('documents',[]))
                        if ms:self.status.set(self.status.get()+f' | Lecture plan : {ms/1000:.1f} s')
                        docs=audit.get('documents',[]);pdf=docs[0].get('pdf_export',{}) if len(docs)==1 else {}
                        original=path.parent/'Plan-original.pdf'
                        if pdf.get('status')=='saved' and original.is_file() and hashlib.sha256(original.read_bytes()).hexdigest()==pdf.get('sha256'):
                            self.pdf_path=original
                            if any(r.get('source')=='native-table' and r.get('status')=='nominal-missing' for r in self.base_raw):self.supplement_pdf(original)
                            self.status.set(self.status.get()+' | PDF original enregistré')
                        else:
                            dx=sum(bool(r.get('rendered_evidence')) for r in self.base_raw)
                            if dx:self.status.set(self.status.get()+f' | DXF : {dx} composantes à vérifier dans la grille')
                    except (OSError,ValueError,TypeError):pass
            elif code==2:self.status.set('Lecture annulée.')
            else:self.report(log[-1800:]+'\nAudit : '+str(path));self.status.set('Lecture bloquée.')
        except queue.Empty:pass
        self.root.after(100,self.poll)

if __name__=='__main__':
    root=tk.Tk();InspectionApp(root);root.mainloop()
