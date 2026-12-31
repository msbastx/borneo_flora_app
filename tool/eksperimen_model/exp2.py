from common import *
from torch.jit.mobile import _load_for_lite_interpreter
import time
m=build_v4()
n=sum(p.numel() for p in m.parameters()); print('params',n)
lite=_load_for_lite_interpreter(f'{U}/borneo_flora_app/assets/model_flora.ptl')
rows=[]
with torch.no_grad():
    for p in IMGS:
        x=load(p)
        a=m(x); b=lite(x)
        pa=F.softmax(a,1); pb=F.softmax(b,1)
        ca,ia=pa.max(1); cb,ib=pb.max(1)
        rows.append(dict(img=os.path.relpath(p,f'{U}/borneo_flora_app/blackbox_results/demo_foto'),
            pth_top=APP[ia.item()],pth_score=round(ca.item(),4),ptl_top=APP[ib.item()],ptl_score=round(cb.item(),4),
            maxlogit_pth=float(a.max()),maxlogit_ptl=float(b.max()),minlogit=float(a.min()),
            second=float(a.topk(2).values[0,1]), maxabsdiff=float((a-b).abs().max()), reldiff=float(((a-b).abs().max()/a.abs().max())) ))
json.dump(rows,open('exp2.json','w'),indent=1)
for r in rows: print(f"{r['img'][:45]:45s} pth {r['pth_score']:.4f} {r['pth_top'][:28]:28s} | ptl {r['ptl_score']:.4f} | maxlogit {r['maxlogit_pth']:.3g} 2nd {r['second']:.3g} min {r['minlogit']:.3g} | diff {r['maxabsdiff']:.2e} rel {r['reldiff']:.1e}")
