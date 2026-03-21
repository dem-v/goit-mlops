"""
inference.py
Runs MobileNetV2 (TorchScript) inference on a single image
and prints the top-3 predicted ImageNet classes.

Usage:
    python inference.py <image_path> [--model mobilenet_v2.pt] [--classes imagenet_classes.txt]

Example:
    python inference.py cat.jpg
    docker run --rm -v $(pwd):/data ml-slim python inference.py /data/cat.jpg
"""

import argparse
import sys
from pathlib import Path

import torch
from PIL import Image
from torchvision import transforms


# ── CLI ───────────────────────────────────────────────────────────────────────
def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Top-3 ImageNet classification with MobileNetV2 (TorchScript)"
    )
    parser.add_argument("image", type=str, help="Path to the input image")
    parser.add_argument(
        "--model",
        type=str,
        default="mobilenet_v2.pt",
        help="Path to TorchScript model (default: mobilenet_v2.pt)",
    )
    parser.add_argument(
        "--classes",
        type=str,
        default="imagenet_classes.txt",
        help="Path to ImageNet class-names file (default: imagenet_classes.txt)",
    )
    parser.add_argument(
        "--top",
        type=int,
        default=3,
        help="Number of top predictions to show (default: 3)",
    )
    return parser.parse_args()


# ── Preprocessing ─────────────────────────────────────────────────────────────
PREPROCESS = transforms.Compose(
    [
        transforms.Resize(256),
        transforms.CenterCrop(224),
        transforms.ToTensor(),
        transforms.Normalize(
            mean=[0.485, 0.456, 0.406],   # ImageNet statistics
            std=[0.229, 0.224, 0.225],
        ),
    ]
)


def load_image(path: str) -> torch.Tensor:
    """Load an image file and return a (1, 3, 224, 224) tensor."""
    img_path = Path(path)
    if not img_path.exists():
        print(f"[ERROR] Image not found: {img_path}", file=sys.stderr)
        sys.exit(1)

    img = Image.open(img_path).convert("RGB")
    tensor = PREPROCESS(img)          # (3, 224, 224)
    return tensor.unsqueeze(0)        # (1, 3, 224, 224)


def load_classes(path: str) -> list[str]:
    """Load ImageNet class names, one per line."""
    classes_path = Path(path)
    if not classes_path.exists():
        print(f"[ERROR] Class-names file not found: {classes_path}", file=sys.stderr)
        sys.exit(1)

    with open(classes_path, encoding="utf-8") as f:
        return [line.strip() for line in f if line.strip()]


def load_model(path: str) -> torch.jit.ScriptModule:
    """Load a TorchScript model from disk."""
    model_path = Path(path)
    if not model_path.exists():
        print(f"[ERROR] Model not found: {model_path}", file=sys.stderr)
        sys.exit(1)

    model = torch.jit.load(str(model_path), map_location="cpu")
    model.eval()
    return model


# ── Inference ─────────────────────────────────────────────────────────────────
def predict(model: torch.jit.ScriptModule, tensor: torch.Tensor, classes: list[str], top_k: int):
    """Return list of (rank, class_name, confidence_pct) tuples."""
    with torch.no_grad():
        logits = model(tensor)                        # (1, 1000)
        probs  = torch.softmax(logits, dim=1)[0]      # (1000,)

    top_probs, top_indices = torch.topk(probs, top_k)

    results = []
    for rank, (prob, idx) in enumerate(zip(top_probs.tolist(), top_indices.tolist()), start=1):
        label = classes[idx] if idx < len(classes) else f"class_{idx}"
        results.append((rank, label, prob * 100))
    return results


# ── Main ──────────────────────────────────────────────────────────────────────
def main() -> None:
    args = parse_args()

    print(f"[INFO] Loading model:   {args.model}")
    model = load_model(args.model)

    print(f"[INFO] Loading classes: {args.classes}")
    classes = load_classes(args.classes)

    print(f"[INFO] Processing image: {args.image}")
    tensor = load_image(args.image)

    print(f"\n[INFO] Running inference (top-{args.top} predictions)...\n")
    results = predict(model, tensor, classes, args.top)

    # ── Print results ─────────────────────────────────────────────────────────
    print(f"{'Rank':<6} {'Class':<40} {'Confidence':>12}")
    print("-" * 60)
    for rank, label, confidence in results:
        print(f"#{rank:<5} {label:<40} {confidence:>10.2f}%")
    print()


if __name__ == "__main__":
    main()
