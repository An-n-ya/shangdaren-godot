"""Compare Rust policy outputs to the checkpoint on independent decisions."""

import argparse
import subprocess
from pathlib import Path

import numpy as np
import torch

from collect import HERE, profiles
from net import SDRNet, mask
from validate import expert

root = HERE.parent
parser = argparse.ArgumentParser()
parser.add_argument("checkpoint", type=Path, nargs="?", default=HERE / "checkpoints/v2/bc.pt")
parser.add_argument("model", type=Path, nargs="?", default=root / "godot/models/family.sdr")
args = parser.parse_args()
subprocess.run(
    [
        "cargo",
        "build",
        "--manifest-path",
        root / "engine/Cargo.toml",
        "--release",
        "--example",
        "mobile_logits",
    ],
    check=True,
)
x = expert(profiles(HERE / "profiles.json")["current"], 72_500_000, 256)
model = SDRNet().eval()
model.load_state_dict(
    torch.load(args.checkpoint, weights_only=True, map_location="cpu")[
        "model"
    ]
)
with torch.no_grad():
    expected = model(x)[0]
output = subprocess.check_output(
    [
        root / "engine/target/release/examples/mobile_logits",
        args.model,
    ],
    input=x.numpy().tobytes(),
)
logits = torch.from_numpy(np.frombuffer(output, dtype="<f4").reshape(-1, 53).copy())
logits.masked_fill_(~mask(x), -1e9)
print(
    "rows",
    len(x),
    "max error",
    (expected - logits).abs().max().item(),
    "different moves",
    (expected.argmax(1) != logits.argmax(1)).sum().item(),
)
torch.testing.assert_close(expected, logits, rtol=1e-4, atol=1e-4)
assert torch.equal(expected.argmax(1), logits.argmax(1))
