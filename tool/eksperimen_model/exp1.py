import os, json, glob, time
os.environ["TIMM_FUSED_ATTN"]="0"
import torch, timm, torch.nn as nn, torch.nn.functional as F
from PIL import Image
from torchvision import transforms
# Path setup: U is the folder that holds both repos side by side
# (borneo_flora_app and biodiversitas_borneo-refactor-apps). Override with
# FLORA_WORKSPACE. The MobileNetV4 checkpoint path comes from FLORA_CKPT.
U=os.environ.get('FLORA_WORKSPACE', os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..','..')))
CKPT=os.environ.get('FLORA_CKPT','MobileNetV4_FixedScale_0.2_TripletLoss.pth')
app_names=[l.strip() for l in open(f'{U}/borneo_flora_app/assets/class_names.txt',encoding='utf-8') if l.strip()]
portal_names=[l.strip() for l in open(f'{U}/biodiversitas_borneo-refactor-apps/borneo_biodiversity_portal/apps/identifier/class_names.txt',encoding='utf-8') if l.strip()]
ck=torch.load(CKPT,map_location='cpu',weights_only=False)
print('keys',list(ck.keys())); print('model_name',ck['model_name'],'config',ck['config'])
for k in ck:
    if k not in ('model_state','class_names','optimizer_state','optimizer'): print(k, str(ck[k])[:300])
cn=list(ck.get('class_names') or [])
print('n ckpt names',len(cn),'app',len(app_names),'portal',len(portal_names))
diff_app=[(i,cn[i],app_names[i]) for i in range(75) if cn[i]!=app_names[i]]
diff_portal=[(i,cn[i],portal_names[i]) for i in range(75) if cn[i]!=portal_names[i]]
print('ckpt vs app differ',len(diff_app)); [print(' ',x) for x in diff_app]
print('ckpt vs portal differ',len(diff_portal)); [print(' ',x) for x in diff_portal[:20]]
print('app==portal', app_names==portal_names)
json.dump({'ckpt':cn,'app':app_names,'portal':portal_names},open('names.json','w'),indent=0)
