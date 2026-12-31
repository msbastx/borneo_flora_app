from common import *
import copy
m=build_v4(); h=copy.deepcopy(m).half()
with torch.no_grad():
    for p in IMGS:
        x=load(p); a=m(x); b=h(x.half()).float()
        if a.argmax()!=b.argmax() or not torch.isfinite(b).all(): print('fp16 differ', os.path.basename(p), 'finite', bool(torch.isfinite(b).all()), APP[b.argmax()][:20])
# phone vs python
ph={}
for l in open(f'{U}/borneo_flora_app/blackbox_results/tm03_foto_demo.txt',encoding='utf-8-sig').read().split('23:38 ===')[1].splitlines():
    if l.startswith('TM03|'): q=l.split('|'); ph[q[1]]=(int(q[2]),float(q[4]))
r=json.load(open('exp2.json')); md=0
for x in r:
    k=x['img']; s=x['pth_score']; i=APP.index(x['pth_top'])
    d=abs(ph[k][1]-s); md=max(md,d)
    if d>0.001 or ph[k][0]!=i: print('phone',k, ph[k], 'py', i, s)
print('max |phone-python|', md)
