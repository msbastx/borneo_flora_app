"""Ekspor model MobileNetV4 portal ke format PyTorch Lite (.ptl) untuk Flutter.

Checkpoint portal (`MobileNetV4_FixedScale_0.2_TripletLoss.pth`) menyimpan:
- `model_name`   : nama arsitektur timm,
- `config`       : berisi `logit_scale` (0.2),
- `model_state`  : bobot dengan prefix `backbone.`.

Sama seperti `identifier/services.py` di portal, logit dikalikan `logit_scale`
di dalam graph lewat `FixedLogitScaleModel`. Tanpa pembungkus ini, ambang
0.7 dari portal tidak berlaku di aplikasi.

Urutan kelas di checkpoint (`class_names`) bisa berbeda dengan
`assets/class_names.txt` aplikasi (ai_key 0-74). Skrip ini menyusun ulang baris
lapisan klasifikasi supaya indeks output model sama dengan urutan aplikasi.

Attention bawaan PyTorch (`scaled_dot_product_attention`) dimatikan sebelum
model dibuat, supaya graph hanya berisi operasi dasar (matmul, softmax) yang
tersedia di runtime PyTorch Lite pada `pytorch_lite`.

Pemakaian:
    python assets/export_model_mnv4.py \
        --checkpoint path/ke/MobileNetV4_FixedScale_0.2_TripletLoss.pth \
        --class-names assets/class_names.txt \
        --output assets/model_flora.ptl
"""
import argparse

import os
import re

# Harus sebelum timm membuat model.
os.environ["TIMM_FUSED_ATTN"] = "0"

import timm  # noqa: E402
import torch  # noqa: E402
import torch.nn as nn
from torch.utils.mobile_optimizer import optimize_for_mobile


class FixedLogitScaleModel(nn.Module):
    """Salinan dari `apps/identifier/services.py` pada portal Django."""

    def __init__(self, model, scale):
        super().__init__()
        self.model = model
        self.scale = scale

    def forward(self, x):
        return self.model(x) * self.scale


def _species_key(name: str) -> tuple[str, str]:
    words = re.findall(r"[a-z]+", name.lower())
    return (words[0], words[1]) if len(words) > 1 else (words[0], "")


def _same_species(a: str, b: str) -> bool:
    ga, ea = _species_key(a)
    gb, eb = _species_key(b)
    return ga == gb and (ea == eb or ea.startswith(eb) or eb.startswith(ea))


def class_order(checkpoint_names: list[str], app_names: list[str]) -> list[int]:
    """Untuk setiap kelas aplikasi, indeks kelas yang sama di checkpoint."""
    order = []
    for app_name in app_names:
        hits = [i for i, n in enumerate(checkpoint_names) if _same_species(n, app_name)]
        if len(hits) != 1:
            raise SystemExit(f"[gagal] kelas '{app_name}' cocok dengan {len(hits)} kelas checkpoint")
        order.append(hits[0])
    if sorted(order) != list(range(len(checkpoint_names))):
        raise SystemExit("[gagal] pemetaan kelas checkpoint ke aplikasi tidak satu-satu")
    return order


def build_model(checkpoint_path: str, app_names: list[str]):
    checkpoint = torch.load(checkpoint_path, map_location="cpu", weights_only=False)
    model_name = checkpoint["model_name"]
    scale = float(checkpoint["config"]["logit_scale"])
    num_classes = len(app_names)

    base = timm.create_model(model_name, pretrained=False, num_classes=num_classes)
    state = checkpoint.get("model_state", checkpoint)
    inner = {
        (key[len("backbone."):] if key.startswith("backbone.") else key): value
        for key, value in state.items()
    }

    moved = []
    ckpt_names = checkpoint.get("class_names")
    if ckpt_names:
        order = class_order(list(ckpt_names), app_names)
        inner["classifier.weight"] = inner["classifier.weight"][order]
        inner["classifier.bias"] = inner["classifier.bias"][order]
        moved = [(i, ckpt_names[o], app_names[i]) for i, o in enumerate(order) if i != o]

    base.load_state_dict(inner, strict=True)

    model = FixedLogitScaleModel(base, scale)
    model.eval()
    return model, model_name, scale, moved


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--checkpoint", required=True)
    parser.add_argument("--class-names", default="assets/class_names.txt")
    parser.add_argument("--output", default="assets/model_flora.ptl")
    parser.add_argument("--input-size", type=int, default=224)
    args = parser.parse_args()

    with open(args.class_names, encoding="utf-8") as f:
        app_names = [line.strip() for line in f if line.strip()]
    num_classes = len(app_names)

    model, model_name, scale, moved = build_model(args.checkpoint, app_names)
    for index, ckpt_name, app_name in moved:
        print(f"[urutan] ai_key {index}: '{ckpt_name}' -> '{app_name}'")
    dummy = torch.rand(1, 3, args.input_size, args.input_size)

    with torch.no_grad():
        traced = torch.jit.trace(model, dummy)
    try:
        traced = optimize_for_mobile(traced)
    except RuntimeError as error:
        print(f"[warn] optimize_for_mobile dilewati: {error}")

    traced._save_for_lite_interpreter(args.output)

    # Cek: hasil .ptl harus sama dengan model asli.
    from torch.jit.mobile import _load_for_lite_interpreter

    lite = _load_for_lite_interpreter(args.output)
    with torch.no_grad():
        for _ in range(3):
            x = torch.rand(1, 3, args.input_size, args.input_size)
            diff = (model(x) - lite(x)).abs().max().item()
            if diff > 1e-3:
                raise SystemExit(f"[gagal] output .ptl berbeda dari model asli (selisih {diff})")
    ops = sorted(torch.jit.export_opnames(traced))
    print(f"[info] operasi di graph: {', '.join(ops)}")
    print(
        f"[ok] {args.output} ditulis: {model_name}, scale={scale}, "
        f"kelas={num_classes}, output identik dengan model asli"
    )


if __name__ == "__main__":
    main()
