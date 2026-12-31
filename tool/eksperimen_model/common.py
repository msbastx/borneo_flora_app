import os, json, glob, re
os.environ["TIMM_FUSED_ATTN"]="0"
import torch, timm, torch.nn as nn, torch.nn.functional as F
from PIL import Image
from torchvision import transforms
# Path setup: U is the folder that holds both repos side by side
# (borneo_flora_app and biodiversitas_borneo-refactor-apps). Override with
# FLORA_WORKSPACE. The MobileNetV4 checkpoint path comes from FLORA_CKPT.
U=os.environ.get('FLORA_WORKSPACE', os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..','..')))
CKPT=os.environ.get('FLORA_CKPT','MobileNetV4_FixedScale_0.2_TripletLoss.pth')
APP=[l.strip() for l in open(f'{U}/borneo_flora_app/assets/class_names.txt',encoding='utf-8') if l.strip()]
TF=transforms.Compose([transforms.Resize((224,224)),transforms.ToTensor(),transforms.Normalize([0.485,0.456,0.406],[0.229,0.224,0.225])])
class FixedLogitScaleModel(nn.Module):
    def __init__(s,m,scale): super().__init__(); s.model=m; s.scale=scale
    def forward(s,x): return s.model(x)*s.scale
def _key(n):
    w=re.findall(r"[a-z]+",n.lower()); return (w[0],w[1]) if len(w)>1 else (w[0],"")
def _same(a,b):
    ga,ea=_key(a); gb,eb=_key(b); return ga==gb and (ea==eb or ea.startswith(eb) or eb.startswith(ea))
def build_v4(reorder=True):
    ck=torch.load(CKPT,map_location='cpu',weights_only=False)
    base=timm.create_model(ck['model_name'],pretrained=False,num_classes=75)
    st={ (k[9:] if k.startswith('backbone.') else k):v for k,v in ck['model_state'].items()}
    if reorder:
        cn=list(ck['class_names']); order=[[i for i,n in enumerate(cn) if _same(n,a)][0] for a in APP]
        st['classifier.weight']=st['classifier.weight'][order]; st['classifier.bias']=st['classifier.bias'][order]
    base.load_state_dict(st,strict=True)
    m=FixedLogitScaleModel(base,float(ck['config']['logit_scale'])).eval()
    return m
IMGS=sorted(glob.glob(f'{U}/borneo_flora_app/blackbox_results/demo_foto/[1-4]_*/*.jpg'))
def load(p): return TF(Image.open(p).convert('RGB')).unsqueeze(0)
