"""Unit tests for DangerNet parity, structural zero-danger invariants, and exact V4 limit."""

import json
import subprocess
import tempfile
import unittest
from pathlib import Path

import numpy as np
import sdr_env
import torch

from collect import HERE, profiles
from danger_model import LABEL_DIM, OBS_DIM, DangerNet, danger_loss


class DangerPipelineTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rule = profiles(HERE / "profiles.json")["current"]
        v4 = json.loads((HERE / "models/v4/report.json").read_text())
        cls.v4_w = v4["weights"]

    def test_pytorch_rust_parity_and_invariants(self):
        obs_b, lbl_b = sdr_env.sample_danger(
            self.rule["scores"], self.v4_w, 910000, 64, 4
        )
        obs = np.frombuffer(obs_b, dtype="<f4").reshape(-1, OBS_DIM).copy()
        lbl = np.frombuffer(lbl_b, dtype="<f4").reshape(-1, LABEL_DIM).copy()
        self.assertGreater(len(obs), 1000)

        # Invariant 1: Whenever all 3 tiles of a row have unseen==0, ground-truth deal-in MUST be 0.
        tiles = obs[:, : 24 * 28].reshape(-1, 24, 28)
        u_zero = tiles[:, :, 2] > 0.5
        row_zero = np.repeat(u_zero.reshape(-1, 8, 3).all(axis=2), 3, axis=1)
        self.assertEqual(lbl[:, 0:24][row_zero].sum(), 0.0)
        self.assertEqual(lbl[:, 24:48][row_zero].sum(), 0.0)
        self.assertEqual(lbl[:, 48:72][row_zero].sum(), 0.0)

        # Invariant 2: Whenever unseen < 2, ground-truth opponent pair count MUST be 0.
        u_lt2 = (tiles[:, :, 1] * 4.0).round() < 2
        self.assertEqual(lbl[:, 120:144][u_lt2].sum(), 0.0)
        self.assertEqual(lbl[:, 144:168][u_lt2].sum(), 0.0)

        # Invariant 3: Exact float parity (< 1e-5) between PyTorch and Rust DangerNet inference.
        torch.manual_seed(7)
        net = DangerNet().eval()
        w_bytes = net.export_bytes()

        with torch.no_grad():
            pt_out = net.predict_flat(torch.from_numpy(obs[:256])).numpy()
        rs_bytes = sdr_env.danger_predict(w_bytes, obs[:256].astype("<f4").tobytes())
        rs_out = np.frombuffer(rs_bytes, dtype="<f4").reshape(256, LABEL_DIM)
        np.testing.assert_allclose(pt_out, rs_out, rtol=1e-4, atol=1e-5)

        # Loss gradient check
        net.train()
        loss, stats = danger_loss(
            net, torch.from_numpy(obs[:128]), torch.from_numpy(lbl[:128])
        )
        loss.backward()
        self.assertTrue(np.isfinite(stats["total"]))

    def test_v4_exact_equivalence_in_danger_arena(self):
        torch.manual_seed(11)
        net = DangerNet().eval()
        arena_bin = HERE.parent / "engine/target/release/danger_arena"
        v4_csv = ",".join(map(str, self.v4_w))
        v4_exact_theta = "500,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0"

        with tempfile.NamedTemporaryFile(suffix=".bin") as f:
            f.write(net.export_bytes())
            f.flush()
            out = subprocess.check_output(
                [
                    str(arena_bin),
                    "bench",
                    f.name,
                    v4_csv,
                    "v2",
                    "920000",
                    "120",
                    "4",
                    v4_exact_theta,
                ]
            ).decode()
        rows = np.loadtxt(out.splitlines())
        # Col 1 is V4 (indices 8..16), Col 2 is V6 with V4_EXACT_DANGER_WEIGHTS (indices 16..24)
        np.testing.assert_allclose(rows[:, 8:16], rows[:, 16:24], atol=1e-3)


if __name__ == "__main__":
    unittest.main()
