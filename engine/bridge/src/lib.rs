use godot::prelude::*;
use sdr::{Game, Rules, Strategy};
use std::sync::LazyLock;

struct Extension;
#[gdextension]
unsafe impl ExtensionLibrary for Extension {}

static PRESETS: LazyLock<[Rules; 3]> =
    LazyLock::new(|| [Rules::enshi(), Rules::classic(), Rules::legacy()]);

#[derive(GodotClass)]
#[class(init,base=RefCounted)]
struct SdrNative {
    tracker: sdr::danger::Tracker,
    policy: Option<sdr::policy::Policy>,
    signature: Vec<i32>,
    game: Option<Game<'static>>,
    ai: Option<Strategy<'static>>,
}

#[godot_api]
impl SdrNative {
    #[func]
    fn begin(&mut self, signature: PackedInt32Array, deck: PackedInt32Array) -> bool {
        let Some(r) = PRESETS
            .iter()
            .find(|r| r.signature() == signature.as_slice())
        else {
            return false;
        };
        let Some(g) = Game::new(r, deck.as_slice().iter().map(|&t| t as usize).collect()) else {
            return false;
        };
        self.signature = r.signature();
        self.tracker = Default::default();
        self.game = Some(g);
        self.ai = Some(Strategy::new(r));
        true
    }
    #[func]
    fn set_policy(&mut self, data: PackedByteArray) -> i32 {
        let Some(p) = sdr::policy::Policy::parse(data.as_slice()) else {
            return 0;
        };
        let version = p.version;
        self.policy = Some(p);
        version as i32
    }
    #[func]
    fn predict(&self, seat: i32, allowed: PackedInt32Array) -> i32 {
        let Some(g) = self.game.as_ref() else {
            return -1;
        };
        let Some(v) = g.view(seat as usize) else {
            return -1;
        };
        let row = sdr::training::encode(g, &v, &self.signature);
        self.policy
            .as_ref()
            .and_then(|p| p.select(&row, &v, allowed.as_slice()))
            .map_or(-1, |i| i as i32)
    }
    #[func]
    fn options(&self, seat: i32) -> PackedInt32Array {
        let Some(view) = self.game.as_ref().and_then(|g| g.view(seat as usize)) else {
            return PackedInt32Array::new();
        };
        view.actions.iter().map(|a| a.code() as i32).collect()
    }
    #[func]
    fn decide(&mut self, seat: i32, v2: bool) -> i32 {
        let Some(view) = self.game.as_ref().and_then(|g| g.view(seat as usize)) else {
            return -1;
        };
        self.ai.as_mut().unwrap().decide(&view, v2) as i32
    }
    #[func]
    fn supports_guests(&self, signature: PackedInt32Array) -> bool {
        signature.as_slice() == sdr::bots::SIGNATURE
    }
    #[func]
    fn guest_move(&mut self, seat: i32, id: i32) -> i32 {
        if self.signature != sdr::bots::SIGNATURE || !(3..=5).contains(&id) {
            return -1;
        }
        let Some(g) = &self.game else {
            return -1;
        };
        let Some(v) = g.view(seat as usize) else {
            return -1;
        };
        sdr::bots::choose(id as u8, g, &v, &self.tracker, self.ai.as_mut().unwrap()) as i32
    }
    #[func]
    fn advance(&mut self, indices: PackedInt32Array) -> PackedInt32Array {
        let Some(g) = self.game.as_mut() else {
            return PackedInt32Array::new();
        };
        let mut actions = vec![];
        for pair in indices.as_slice().chunks(2) {
            if pair.len() != 2 {
                return PackedInt32Array::new();
            }
            let Some(a) = g
                .view(pair[0] as usize)
                .and_then(|v| v.actions.get(pair[1] as usize).copied())
            else {
                return PackedInt32Array::new();
            };
            actions.push(a);
        }
        if !self.tracker.step_game(g, &actions) {
            return PackedInt32Array::new();
        }
        let winner = g.result().and_then(|r| r.winner).map_or(-1, |w| w as i32);
        let hu = g.result().map_or(0, |r| r.hu as i32);
        PackedInt32Array::from(&[
            g.phase() as i32 + 1,
            g.seat() as i32,
            sdr::winning_index(&actions).map_or(-1, |i| i as i32),
            winner,
            hu,
        ])
    }
}
