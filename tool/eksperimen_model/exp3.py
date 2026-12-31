from common import *
m=build_v4()
names={mod:n for n,mod in m.named_modules()}
def trace(p):
    acts=[]
    hooks=[]
    for n,mod in m.named_modules():
        if len(list(mod.children()))==0:
            hooks.append(mod.register_forward_hook(lambda mod,i,o,n=n: acts.append((n,type(mod).__name__,float(o.detach().abs().max()), float(i[0].detach().abs().max()) if isinstance(i,tuple) and len(i) and torch.is_tensor(i[0]) else -1))))
    with torch.no_grad(): m(load(p))
    for h in hooks: h.remove()
    return acts
sel={k:[p for p in IMGS if k in p][0] for k in ['06_abu_polos','03_gradasi','02_lingkaran_biru','01_Aloe','03_Durio','01_derau']}
T={k:trace(p) for k,p in sel.items()}
names=[a[0] for a in T['06_abu_polos']]
print(f"{'layer':60s} {'type':18s} " + ' '.join(f'{k[:10]:>10s}' for k in sel))
prev=None
for i,n in enumerate(names):
    vals=[T[k][i][2] for k in sel]
    if i%6==0 or max(vals)>50:
        print(f"{n[:60]:60s} {T['06_abu_polos'][i][1][:18]:18s} " + ' '.join(f'{v:10.3g}' for v in vals))
