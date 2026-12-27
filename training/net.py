import torch
from torch import nn
from torch.nn import functional as F


# Only the first 120 bytes are observable. Labels and game IDs stay out of forward().
def mask(x):
    return torch.cat(
        [
            (x[:, 72:96] & 1) != 0,
            (x[:, 72:96] & 2) != 0,
            (x[:, 117:118] & x.new_tensor([1, 2, 4, 8, 16])) != 0,
        ],
        1,
    )


def targets(x):
    # Terminal Monte Carlo utility from the acting player's perspective.
    hu = x[:, 122].float() + 256 * x[:, 123].float()
    return torch.where(x[:, 114] == x[:, 121], hu, -hu) / 32


class SDRNet(nn.Module):
    """Score-conditioned, shared per-round encoder. Action order follows Rust action_id."""

    def __init__(self):
        super().__init__()
        self.register_buffer("bits", 2 ** torch.arange(8, dtype=torch.int32))
        self.register_buffer("tiles", torch.arange(1, 25, dtype=torch.uint8))
        self.local = nn.Sequential(
            nn.Linear(56, 96), nn.ReLU(), nn.Linear(96, 64), nn.ReLU()
        )
        self.context = nn.Sequential(
            nn.Linear(160, 128), nn.ReLU(), nn.Linear(128, 64), nn.ReLU()
        )
        self.moves = nn.Sequential(nn.Linear(128, 96), nn.ReLU(), nn.Linear(96, 12))
        self.special = nn.Linear(64, 10)
        self.value = nn.Linear(64, 1)

    def forward(self, obs):
        x = obs[:, :120]
        c, u, m, a = x[:, :96].split(24, 1)
        flip = x[:, 104:105] == 2
        flipped = (a & 4) != 0
        flags = torch.stack(
            (
                c,
                c == 0,
                c == 1,
                c == 2,
                c >= 3,
                u,
                u == 0,
                u == 1,
                u >= 3,
                m % 8,
                m >= 8,
                m >= 16,
                a % 2,
                (a & 2) != 0,
                x[:, 116:117] == self.tiles,
                torch.where(flip, flipped, c + u),
            ),
            2,
        )
        rounds = ((x[:, 101:103, None].int() & self.bits) != 0).float()
        context = torch.cat(
            (
                x[:, 96:101].float() / 16,
                x[:, 103:114].float() / 8,
                x[:, 114:116].float() / 8,
                x[:, 118:120].float() / 4,
                (x[:, 116:117] > 0).float(),
                rounds.flatten(1)[:, :8],
                (x[:, 114:115] == 0).float(),
                (x[:, 117:118] & 2 != 0).float(),
                (x[:, 117:118] & 4 != 0).float(),
            ),
            1,
        )
        # Explicitly mark jing and scoring rounds in the shared representation.
        score = rounds[:, 0, :, None] * x[:, None, 107:112].float() / 8
        jing = torch.where(flip, flipped.reshape(-1, 8, 3).any(2), rounds[:, 1])
        last = torch.where(flip, rounds[:, 0], jing)
        extras = torch.stack((jing, last), 2) * x[:, None, 112:114].float() / 8
        local = self.local(
            torch.cat(
                (flags.reshape(-1, 8, 48).float(), score, extras, jing[:, :, None]),
                2,
            )
        )
        z = self.context(torch.cat((context, local.mean(1), local.amax(1)), 1))
        moves = self.moves(torch.cat((local, z[:, None, :].expand(-1, 8, -1)), 2))
        pi, q = moves.chunk(2, 2)
        sp, sq = self.special(z).chunk(2, 1)

        def pack(t, s):
            return torch.cat(
                (t.reshape(-1, 8, 2, 3).transpose(1, 2).reshape(-1, 48), s), 1
            ).float()

        return (
            pack(pi, sp).masked_fill(~mask(x), -1e9),
            self.value(z).flatten().float(),
            pack(q, sq),
        )


def losses(model, x):
    logits, v, q = model(x[:, :120])
    chosen = x[:, 120].long()
    reward = targets(x)
    q_taken = q.gather(1, chosen[:, None]).flatten()
    return (
        F.cross_entropy(logits, chosen),
        F.mse_loss(v, reward),
        F.mse_loss(q_taken, reward),
        (logits.argmax(1) == chosen).float().mean(),
    )
