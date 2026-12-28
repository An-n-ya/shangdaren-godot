import json
import unittest

import numpy as np
import sdr_env
import torch

from collect import HERE, profiles
from residual import ActorCritic, rollout, update


class ResidualTest(unittest.TestCase):
    def setUp(self):
        self.rule = profiles(HERE / "profiles.json")["current"]
        prior = json.loads((HERE / "models/v4/report.json").read_text())
        self.weights = prior["weights"]
        self.assertEqual(prior["signature"], self.rule["signature"])

    def test_prior_and_seats(self):
        scores = self.rule["scores"]

        def choose(buf, ids):
            a = (
                np.frombuffer(buf, "<f4")
                .reshape(len(ids), 960)[:, 320:]
                .reshape(-1, 20, 32)
            )
            self.assertTrue((a[:, :, 2].sum(1) == 1).all())
            self.assertTrue((a[:, :, 0].sum(1) >= 2).all())
            return a[:, :, 2].argmax(1).tolist()

        winners = np.array(
            sdr_env.arena(scores, self.weights, 883333333, 48, 3, choose)
        )
        expected = np.frombuffer(
            sdr_env.controls(scores, self.weights, 883333333, 48, 4), np.uint8
        )
        np.testing.assert_array_equal(winners == np.arange(len(winners)) % 3, expected)
        np.testing.assert_array_equal(
            winners, sdr_env.arena(scores, self.weights, 883333333, 48, 1, choose)
        )
        with self.assertRaises(ValueError):
            sdr_env.arena(scores, self.weights, 1, 3, 1, lambda _, ids: [99] * len(ids))

    def test_ppo(self):
        torch.manual_seed(1)
        model = ActorCritic("paired")
        opt = torch.optim.AdamW(model.parameters())
        batch, _ = rollout(model, self.rule, self.weights, 800000000, 8, 2, True)
        x, a, _, _, y = batch
        self.assertTrue(torch.all((y == 1) | (y == 0)))
        valid = x[:, 320:].reshape(-1, 20, 32)[:, :, 0]
        self.assertTrue(valid.gather(1, a).all())
        self.assertTrue(np.isfinite(update(model, opt, batch)))
        self.assertGreater(model.actor[-1].weight.abs().sum().item(), 0)
        self.assertTrue((model(x)[0][valid == 0] == -1e9).all())


if __name__ == "__main__":
    unittest.main()
