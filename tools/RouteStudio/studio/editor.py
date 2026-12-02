"""Tk graphical recipe editor. Uses local files, never edits addon source."""
import copy, json
from pathlib import Path
from .engine import point
from generate import validate,compile_recipes
from routeio import read_json,write_json

class RecipeEditor:
    def __init__(self,data):
        if data.get('schema')!=1 or not isinstance(data.get('files'),dict):raise ValueError('Expected schema-1 recipe')
        self.data=copy.deepcopy(data);self.check()
    def guides(self):return [(name,g) for name,gs in self.data['files'].items() for g in gs]
    def check(self):
        ids=set()
        for _,g in self.guides():
            validate(g)
            if g['id'] in ids:raise ValueError('Duplicate guide ID')
            ids.add(g['id'])
    def replace(self,g,i,s):
        old=g['steps'][i];g['steps'][i]=s
        try:validate(g)
        except Exception:g['steps'][i]=old;raise
    def insert(self,g,i,s):
        g['steps'].insert(i,s)
        try:validate(g)
        except Exception:g['steps'].pop(i);raise
    def delete(self,g,i):
        old=g['steps'].pop(i)
        try:validate(g)
        except Exception:g['steps'].insert(i,old);raise
    def move(self,g,i,j):
        if not 0<=j<len(g['steps']):return
        g['steps'].insert(j,g['steps'].pop(i))
    def save(self,path):
        self.check()
        with Path(path).open('x',encoding='utf-8') as f:json.dump(self.data,f,ensure_ascii=False,indent=2,allow_nan=False)
    def compile(self,path):self.check();return compile_recipes(self.data['files'],path)

def launch():
    import tkinter as tk
    from tkinter import ttk,filedialog,messagebox,simpledialog
    root=tk.Tk();root.title('AetherGuide Route Studio — offline route editor');root.geometry('1200x760');root.minsize(900,600)
    model=None;guide=None
    bar=ttk.Frame(root,padding=8);bar.pack(fill='x');status=tk.StringVar(value='Open a recipe to start. Edits are drafts until reviewed.');ttk.Label(root,textvariable=status,padding=8).pack(side='bottom',fill='x')
    pane=ttk.Panedwindow(root,orient='horizontal');pane.pack(fill='both',expand=True,padx=8,pady=4)
    left=ttk.Frame(pane);center=ttk.Frame(pane);right=ttk.Frame(pane);pane.add(left,weight=1);pane.add(center,weight=3);pane.add(right,weight=2)
    ttk.Label(left,text='Guides').pack(anchor='w');search=tk.StringVar();ttk.Entry(left,textvariable=search).pack(fill='x');gl=tk.Listbox(left,exportselection=False,width=30);gl.pack(fill='both',expand=True)
    ttk.Label(center,text='Steps — select a row to edit or preview').pack(anchor='w');table=ttk.Treeview(center,columns=('action','qid','map','note'),show='tree headings',selectmode='browse');table.heading('#0',text='#');table.column('#0',width=42,stretch=False)
    for k,w in [('action',82),('qid',70),('map',65),('note',300)]:table.heading(k,text=k.title());table.column(k,width=w,stretch=k=='note')
    sb=ttk.Scrollbar(center,orient='vertical',command=table.yview);table.configure(yscrollcommand=sb.set);sb.pack(side='right',fill='y');table.pack(fill='both',expand=True)
    ttk.Label(right,text='Step fields (JSON) — preserves advanced schema').pack(anchor='w');edit=tk.Text(right,height=16,wrap='none',undo=True);edit.pack(fill='both',expand=True);ttk.Label(right,text='Map preview (coordinate plot, not terrain)').pack(anchor='w');canvas=tk.Canvas(right,height=260,background='#152635');canvas.pack(fill='both',expand=True)
    visible=[]
    def guarded(fn):
        def run(*a):
            try:return fn(*a)
            except Exception as e:messagebox.showerror('Route Studio',str(e))
        return run
    def refresh_guides(*_):
        visible.clear();gl.delete(0,'end')
        if model:
            for _,g in model.guides():
                label=g['title']+' · '+g['id']
                if search.get().casefold() in label.casefold():visible.append(g);gl.insert('end',label)
    def refresh_steps(select=None):
        table.delete(*table.get_children());edit.delete('1.0','end');canvas.delete('all')
        if guide:
            for i,s in enumerate(guide['steps']):table.insert('', 'end',iid=str(i),text=str(i+1),values=(s['action'],s.get('questId',''),s.get('zoneMapId',''),s.get('note','')))
            if select is not None and 0<=select<len(guide['steps']):table.selection_set(str(select));table.see(str(select));show_step()
    def choose(*_):
        nonlocal guide
        if gl.curselection():guide=visible[gl.curselection()[0]];refresh_steps(0)
    def index():
        if not guide or not table.selection():raise ValueError('Select a step')
        return int(table.selection()[0])
    def draw():
        canvas.delete('all')
        if not guide or not table.selection():return
        i=index();p=point(guide['steps'][i]);w=max(100,canvas.winfo_width());h=max(100,canvas.winfo_height());pad=20
        if not p:canvas.create_text(w/2,h/2,text='Dynamic / missing waypoint',fill='white');return
        def xy(q):return (pad+q[1]/100*(w-2*pad),pad+q[2]/100*(h-2*pad))
        for a in range(0,101,20):
            x,y=xy((p[0],a,a));canvas.create_line(x,pad,x,h-pad,fill='#38505d');canvas.create_line(pad,y,w-pad,y,fill='#38505d')
        for j,s in enumerate(guide['steps']):
            q=point(s)
            if q and q[0]==p[0]:
                x,y=xy(q);r=5 if j==i else 2;canvas.create_oval(x-r,y-r,x+r,y+r,fill='#ffd16b' if j==i else '#78c5d7',outline='')
        canvas.create_text(pad,8,anchor='nw',text=f'Map {p[0]} · {p[1]:.2f}, {p[2]:.2f}',fill='white')
    def show_step(*_):
        if table.selection() and guide:
            edit.delete('1.0','end');edit.insert('1.0',json.dumps(guide['steps'][index()],indent=2,ensure_ascii=False));draw()
    @guarded
    def open_recipe():
        nonlocal model,guide
        f=filedialog.askopenfilename(filetypes=[('JSON recipes','*.json')]);
        if not f:return
        if model and not messagebox.askyesno('Open recipe','Discard current unsaved editor state?'):return
        model=RecipeEditor(read_json(f));guide=None;refresh_guides();refresh_steps();status.set(f'Loaded {len(model.guides())} guides from {Path(f).name}')
    @guarded
    def apply():
        i=index();model.replace(guide,i,json.loads(edit.get('1.0','end')));refresh_steps(i);status.set('Step changed in memory; save as new recipe to preserve changes.')
    @guarded
    def add():
        i=index();s=json.loads(edit.get('1.0','end'));model.insert(guide,i+1,s);refresh_steps(i+1)
    @guarded
    def remove():
        i=index()
        if messagebox.askyesno('Delete step','Remove selected step from draft?'):model.delete(guide,i);refresh_steps(min(i,len(guide['steps'])-1))
    @guarded
    def move(d):
        i=index();j=i+d;model.move(guide,i,j);refresh_steps(j if 0<=j<len(guide['steps']) else i)
    @guarded
    def save():
        if not model:raise ValueError('Open a recipe first')
        f=filedialog.asksaveasfilename(defaultextension='.json',filetypes=[('JSON recipe','*.json')]);
        if f:model.save(f);status.set('Saved new recipe: '+f)
    @guarded
    def compile_ui():
        if not model:raise ValueError('Open a recipe first')
        d=filedialog.askdirectory();
        if not d:return
        n=simpledialog.askstring('New build directory','Name a new directory (must not exist):',initialvalue='studio-build')
        if not n:return
        if Path(n).name!=n or n in ('.','..') or ':' in n or '\\' in n:raise ValueError('Use a simple folder name')
        report=model.compile(Path(d)/n);status.set(f'Compiled {report["guides"]} guides / {report["steps"]} steps; not live verified')
    @guarded
    def compare_ui():
        from .cli import build
        files=[]
        for title in ('Quest database','Simulation plan','Map crosswalk','Reviewed world graph'):
            f=filedialog.askopenfilename(title=title,filetypes=[('JSON','*.json')]);
            if not f:return
            files.append(f)
        d=filedialog.askdirectory(title='Parent output directory');
        if not d:return
        n=simpledialog.askstring('Comparison','New output folder name:',initialvalue='studio-comparison')
        if not n:return
        if Path(n).name!=n or n in ('.','..') or ':' in n or '\\' in n:raise ValueError('Use a simple folder name')
        root.config(cursor='watch');root.update_idletasks()
        try:r=build(*files,Path(d)/n)
        finally:root.config(cursor='')
        messagebox.showinfo('Route comparison','\n'.join(f'{x["strategy"]}: level {x["level"]}, {x["xpPerHour"]:,.0f} estimated XP/h, {x["remainingXP"]:,.0f} XP remaining' for x in r))
    for label,cmd in [('Open recipe',open_recipe),('Save as new',save),('Compile Lua',compile_ui),('Compare routes',compare_ui),('Apply edit',apply),('Insert after',add),('Delete',remove),('Move up',lambda:move(-1)),('Move down',lambda:move(1))]:ttk.Button(bar,text=label,command=cmd).pack(side='left',padx=2)
    search.trace_add('write',refresh_guides);gl.bind('<<ListboxSelect>>',choose);table.bind('<<TreeviewSelect>>',show_step);canvas.bind('<Configure>',lambda e:guarded(draw)());root.mainloop()
