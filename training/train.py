import argparse
import json
import time
from pathlib import Path

import numpy as np
import torch

from net import SDRNet, losses


def batches(dataset, device, batch, rng):
    # Shuffle groups of complete games in RAM, then shuffle rows on the GPU.
    for path in rng.permutation(dataset):
        data = np.memmap(path, dtype=np.uint8, mode="c").reshape(-1, 128)
        x = torch.from_numpy(data).to(device)
        order = torch.randperm(len(x), device=device)
        for ids in order.split(batch):
            yield x.index_select(0, ids)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("dataset", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("--epochs", type=int, default=1)
    p.add_argument("--batch", type=int, default=8192)
    p.add_argument("--init", type=Path)
    p.add_argument("--device", default="cuda")
    a = p.parse_args()
    meta = json.loads((a.dataset / "manifest.json").read_text())
    if meta["schema"] != "SDR1":
        raise ValueError("schema")
    paths = [a.dataset / f for f in meta["shards"]]
    for path in paths:
        if path.stat().st_size != meta["shards"][path.name]:
            raise ValueError(path)
    a.output.mkdir(parents=True, exist_ok=False)
    torch.manual_seed(42)
    rng = np.random.default_rng(42)
    model = SDRNet().to(a.device)
    if a.init:
        ck = torch.load(a.init, map_location=a.device, weights_only=True)
        if ck["schema"] != meta["schema"]:
            raise ValueError("schema")
        model.load_state_dict(ck["model"])
    lr = 0.0003 if a.init else 0.003
    opt = torch.optim.AdamW(model.parameters(), lr=lr)
    amp = a.device == "cuda"
    scaler = torch.amp.GradScaler("cuda", enabled=amp)
    steps = (
        sum((n // 128 + a.batch - 1) // a.batch for n in meta["shards"].values())
        * a.epochs
    )
    schedule = torch.optim.lr_scheduler.CosineAnnealingLR(opt, steps, eta_min=lr / 10)
    start = time.monotonic()
    count = 0
    for epoch in range(a.epochs):
        acc = torch.zeros(4, device=a.device)
        n = 0
        for i, x in enumerate(batches(paths, a.device, a.batch, rng)):
            opt.zero_grad(set_to_none=True)
            with torch.autocast("cuda", enabled=amp):
                metrics = losses(model, x)
                loss = metrics[0] + 0.25 * (metrics[1] + metrics[2])
            scaler.scale(loss).backward()
            scaler.unscale_(opt)
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            scaler.step(opt)
            scaler.update()
            schedule.step()
            count += len(x)
            n += len(x)
            acc += torch.stack(metrics).detach() * len(x)
            if i % 250 == 0 or count % meta["rows"] == 0:
                stats = (acc / n).tolist()
                print(
                    epoch,
                    i,
                    count,
                    round(time.monotonic() - start, 1),
                    stats,
                    flush=True,
                )
                if not np.isfinite(stats).all():
                    raise ValueError("nonfinite loss")
                n = 0
                acc.zero_()
                state = {
                    "schema": meta["schema"],
                    "dataset": meta,
                    "model": model.state_dict(),
                    "samples": count,
                    "stage": "bc",
                    "parent": str(a.init),
                }
                tmp = a.output / "latest.tmp"
                torch.save(state, tmp)
                tmp.replace(a.output / "bc.pt")


if __name__ == "__main__":
    main()
