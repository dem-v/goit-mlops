"""
save_model.py
Downloads MobileNetV2 with pretrained ImageNet weights,
converts to TorchScript and saves as mobilenet_v2.pt.
Also writes imagenet_classes.txt used by inference.py.
"""

import json
import torch
import torchvision.models as models
from torchvision.models import MobileNet_V2_Weights

# ── 1. Load pretrained model ──────────────────────────────────────────────────
print("Loading MobileNetV2 (pretrained=ImageNet)...")
weights = MobileNet_V2_Weights.DEFAULT
model = models.mobilenet_v2(weights=weights)
model.eval()

# ── 2. Convert to TorchScript ─────────────────────────────────────────────────
print("Converting to TorchScript...")
example_input = torch.rand(1, 3, 224, 224)
scripted_model = torch.jit.trace(model, example_input)

# ── 3. Save model ─────────────────────────────────────────────────────────────
model_path = "mobilenet_v2.pt"
scripted_model.save(model_path)
print(f"Model saved: {model_path}")

# ── 4. Save class labels ──────────────────────────────────────────────────────
categories = weights.meta["categories"]          # list[str], 1000 ImageNet classes
classes_path = "imagenet_classes.txt"
with open(classes_path, "w", encoding="utf-8") as f:
    f.write("\n".join(categories))
print(f"Class labels saved: {classes_path}  ({len(categories)} classes)")

# ── 5. Quick sanity check ─────────────────────────────────────────────────────
with torch.no_grad():
    out = scripted_model(example_input)
assert out.shape == (1, 1000), f"Unexpected output shape: {out.shape}"
print("Sanity check passed — output shape:", tuple(out.shape))
print("\nDone. You can now build the Docker images.")
