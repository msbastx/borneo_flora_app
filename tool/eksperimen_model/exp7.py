from common import *
import copy, io
m=build_v4(); h=copy.deepcopy(m).half()
buf=io.BytesIO(); torch.save(h.state_dict(),buf); print('fp16 state_dict MB',len(buf.getvalue())/1e6)
buf=io.BytesIO(); torch.save(m.state_dict(),buf); print('fp32 state_dict MB',len(buf.getvalue())/1e6)
ag=0; dm=0; acc=0
with torch.no_grad():
    for p in IMGS:
        x=load(p); a=F.softmax(m(x),1); b=F.softmax(h(x.half()).float(),1)
        ag+=int(a.argmax()==b.argmax()); dm=max(dm,(a.max()-b.max()).abs().item())
print('fp16 agree',ag,len(IMGS),'dmax',dm)
