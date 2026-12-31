from common import *
m=build_v4()
TF2=transforms.Compose([transforms.Resize(224),transforms.CenterCrop(224),transforms.ToTensor(),transforms.Normalize([0.485,0.456,0.406],[0.229,0.224,0.225])])
TF3=transforms.Compose([transforms.Resize(256),transforms.CenterCrop(224),transforms.ToTensor(),transforms.Normalize([0.485,0.456,0.406],[0.229,0.224,0.225])])
res=[]
for p in IMGS:
    im=Image.open(p); W,H=im.size; im=im.convert('RGB'); kb=os.path.getsize(p)//1024
    out=[]
    for tf in (TF,TF2,TF3):
        with torch.no_grad(): z=m(tf(im).unsqueeze(0))
        pr=F.softmax(z,1); c,i=pr.max(1); out.append((APP[i.item()],c.item(),z.max().item()))
    f=os.path.basename(p); grp=p.split('/')[-2][0]
    res.append(dict(f=f,grp=grp,W=W,H=H,kb=kb,squash=out[0],crop224=out[1],crop256=out[2]))
    print(f"{grp} {f[:32]:32s} {W}x{H} {kb:4d}KB | squash {out[0][1]:.4f} {out[0][0][:20]:20s} maxz {out[0][2]:.3g} | crop224 {out[1][1]:.4f} {out[1][0][:20]:20s} | crop256 {out[2][1]:.4f} {out[2][0][:20]:20s}")
json.dump(res,open('exp5.json','w'),indent=1)
