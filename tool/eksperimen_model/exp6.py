from common import *
import copy, time, sys
from torch.utils.mobile_optimizer import optimize_for_mobile
from torch.jit.mobile import _load_for_lite_interpreter
from torchvision import models
torch.backends.quantized.engine='qnnpack'
from torch.ao.quantization import get_default_qconfig_mapping, quantize_dynamic
from torch.ao.quantization.quantize_fx import prepare_fx, convert_fx
def build_v3():
    base=models.mobilenet_v3_large(weights=None); base.classifier[3]=nn.Linear(base.classifier[3].in_features,75)
    st=torch.load(f'{U}/biodiversitas_borneo-refactor-apps/borneo_biodiversity_portal/apps/identifier/MobileNetv3_FixedScale_0.3.pth',map_location='cpu',weights_only=False)
    inner={k[9:]:v for k,v in st.items() if k.startswith('backbone.')} or st
    base.load_state_dict(inner,strict=True); return FixedLogitScaleModel(base,0.3).eval()
X=[load(p) for p in IMGS]
def export(model,name,opt=True):
    ex=torch.rand(1,3,224,224)
    with torch.no_grad(): tr=torch.jit.trace(model,ex)
    try:
        if opt: tr=optimize_for_mobile(tr)
    except Exception as e: print('opt skip',str(e)[:100])
    tr._save_for_lite_interpreter(name); return os.path.getsize(name)/1e6
def evaluate(ref,lite):
    agree=0; dmax=0; rows=[]
    with torch.no_grad():
        for x in X:
            a=F.softmax(ref(x),1); b=F.softmax(lite(x),1)
            agree+=int(a.argmax()==b.argmax()); dmax=max(dmax,(a.max()-b.max()).abs().item()); rows.append((a.max().item(),b.max().item(),int(a.argmax()==b.argmax())))
    return agree,dmax,rows
def timeit(lite):
    with torch.no_grad():
        lite(X[0]); t=time.time()
        for x in X[:8]: lite(x)
    return (time.time()-t)/8*1000
out={}
which=sys.argv[1]
fp=build_v3() if which=='v3' else build_v4()
s=export(fp,f'{which}_fp32.ptl'); L=_load_for_lite_interpreter(f'{which}_fp32.ptl')
ag,dm,_=evaluate(fp,L); out['fp32']=dict(size=s,agree=ag,dmax=dm,ms=timeit(L)); print(which,'fp32',out['fp32'],flush=True)
# dynamic int8 (Linear)
dq=quantize_dynamic(copy.deepcopy(fp),{nn.Linear},dtype=torch.qint8)
s=export(dq,f'{which}_dyn.ptl',opt=False); L=_load_for_lite_interpreter(f'{which}_dyn.ptl'); ag,dm,_=evaluate(fp,L)
out['dyn_int8']=dict(size=s,agree=ag,dmax=dm,ms=timeit(L)); print(which,'dyn',out['dyn_int8'],flush=True)
# static int8 FX
try:
    qm=get_default_qconfig_mapping(os.environ.get('QC','qnnpack'))
    pm=prepare_fx(copy.deepcopy(fp).eval(),qm,example_inputs=(X[0],))
    with torch.no_grad():
        for x in X[:17]: pm(x)
    sq=convert_fx(pm)
    s=export(sq,f'{which}_static.ptl',opt=False); L=_load_for_lite_interpreter(f'{which}_static.ptl'); ag,dm,rows=evaluate(fp,L)
    out['static_int8']=dict(size=s,agree=ag,dmax=dm,ms=timeit(L)); print(which,'static',out['static_int8'],flush=True)
    json.dump(rows,open(f'{which}_static_rows.json','w'))
except Exception as e:
    out['static_int8']=dict(error=str(e)[:400]); print('static fail',str(e)[:400])
json.dump(out,open(f'quant_{which}_{os.environ.get("QC","qnnpack")}.json','w'),indent=1)
