from common import *
m=build_v4()
md=build_v4().double()
for k in ['06_abu_polos','03_gradasi','02_lingkaran_biru','04_papan_catur','07_garis_merah','01_Aloe']:
    p=[p for p in IMGS if k in p][0]; x=load(p)
    with torch.no_grad():
        a=m(x); b=md(x.double())
        # feature norm before classifier
        f=m.model.forward_head(m.model.forward_features(x),pre_logits=True)
    print(f"{k:20s} max32 {a.max().item():.6g} max64 {b.max().item():.6g} reldiff {((a.double()-b).abs().max()/b.abs().max()).item():.2e} featnorm {f.norm().item():.4g} top32 {APP[a.argmax()][:22]} top64 {APP[b.argmax()][:22]}")
# classifier weight norm & feature norm for flora
print('classifier W norm per row mean', m.model.classifier.weight.norm(dim=1).mean().item())
