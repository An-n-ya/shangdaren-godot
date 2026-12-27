import unittest

import sdr_env
import torch

from collect import HERE, profiles
from net import SDRNet, mask, targets
from validate import expert


class Pipeline(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rules = profiles(HERE / "profiles.json")
        cls.rows = expert(cls.rules["current"], 12345, 8)

    def test_replay(self):
        # The offline expert deck and the online simulator must encode identical observations.
        order = {}
        results = {}
        for row in self.rows:
            i = int.from_bytes(bytes(row[124:].tolist()), "little") - 12345
            order.setdefault(i, []).append(row)
            w = int(row[121])
            results[i] = (-1 if w == 3 else w, int(row[122]) + 256 * int(row[123]))

        def choose(data, ids):
            batch = torch.frombuffer(bytearray(data), dtype=torch.uint8).view(-1, 128)
            actions = []
            for row, i in zip(batch, ids):
                expected = order[i].pop(0)
                self.assertTrue(torch.equal(row[:120], expected[:120]))
                self.assertFalse(row[120:].any())
                actions.append(int(expected[120]))
            return actions

        result = sdr_env.simulate(
            self.rules["current"]["scores"], 12345, 8, False, choose
        )
        self.assertEqual(result, [results[i] for i in range(8)])
        self.assertFalse(any(order.values()))

    def test_mask_and_labels(self):
        net = SDRNet()
        x = self.rows
        self.assertTrue(mask(x).gather(1, x[:, 120:121].long()).all())
        self.assertTrue(mask(x).sum(1).ge(2).all())
        y = x.clone()
        y[:, 120:] = 255
        for a, b in zip(net(x), net(y)):
            self.assertTrue(torch.equal(a, b))
        self.assertTrue((targets(x)[x[:, 121] == 3] == 0).all())

    def test_flipped_tile(self):
        markers = (self.rows[:, 72:96] & 4) != 0
        self.assertTrue(markers.sum(1).eq(1).all())
        self.assertFalse(mask(self.rows)[:, 49].any())
        self.assertTrue((self.rows[:, 104] == 2).all())
        for game in self.rows[:, 124:].unique(dim=0):
            hands = markers[(self.rows[:, 124:] == game).all(1)]
            self.assertTrue((hands == hands[0]).all())
        self.assertGreater(markers.any(0).sum().item(), 1)

    def test_changed_scores(self):
        alt = self.rules["holdout"]
        self.assertEqual(alt["weight"], 0)
        self.assertEqual(sdr_env.signature(alt["scores"]), alt["signature"])
        other = expert(alt, 12345, 8)
        self.assertFalse(torch.equal(other[0, 96:114], self.rows[0, 96:114]))
        self.assertFalse(torch.equal(other[:, 120:124], self.rows[:, 120:124]))


if __name__ == "__main__":
    unittest.main()
