"""Export only fixed-layout SDRNet V1 policy weights. No executable model format."""

import argparse
import hashlib
import struct
from pathlib import Path

import torch

from net import SDRNet


def export(checkpoint, version):
    model = SDRNet()
    if checkpoint["schema"] != "SDR1":
        raise ValueError("Expected SDR1")
    model.load_state_dict(checkpoint["model"])
    signature = checkpoint["dataset"]["profiles"]["current"]["signature"]
    header = struct.pack("<4sI18B", b"SDR1", version, *signature)
    layers = (model.local, model.context, model.moves, model.special)
    data = header + b"".join(
        p.detach().numpy().astype("<f4").tobytes()
        for layer in layers
        for p in layer.parameters()
    )
    return data + hashlib.sha256(data).digest()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--version", type=int, required=True)
    args = parser.parse_args()
    state = torch.load(args.checkpoint, weights_only=True, map_location="cpu")
    args.output.write_bytes(export(state, args.version))
