use rand::seq::SliceRandom;
use sdr::{Action, Game, Phase, Rules, Strategy, winning_index};
use serde_json::{Value, json};
use std::time::{Duration, Instant};

pub struct Guest {
    pub key: String,
    pub name: String,
    pub connection: u64,
    pub away: Option<Instant>,
    pub ready: bool,
    pub delegated: bool,
}

static FAMILY: std::sync::LazyLock<sdr::policy::Policy> = std::sync::LazyLock::new(|| {
    sdr::policy::Policy::parse(include_bytes!("../../godot/models/family.sdr")).unwrap()
});

pub struct Room {
    bot: u8,
    tracker: sdr::danger::Tracker,
    pub seats: [Option<Guest>; 3],
    host: usize,
    pub revision: u64,
    round: u32,
    step: u64,
    game: Option<Game<'static>>,
    deck: Vec<usize>,
    decisions: Vec<Vec<usize>>,
    replies: [Option<Action>; 3],
    since: Instant,
    event: Option<Action>,
    draw: Option<(usize, usize)>,
    pub touched: Instant,
}

impl Room {
    pub fn new(now: Instant) -> Self {
        Self {
            seats: Default::default(),
            host: 0,
            bot: 5,
            tracker: Default::default(),
            revision: 1,
            round: 0,
            step: 0,
            game: None,
            deck: vec![],
            decisions: vec![],
            replies: [None; 3],
            since: now,
            event: None,
            draw: None,
            touched: now,
        }
    }
    fn playing(&self) -> bool {
        self.game.as_ref().is_some_and(|g| g.result().is_none())
    }
    pub fn locate(&self, key: &str) -> Option<usize> {
        self.seats
            .iter()
            .position(|p| p.as_ref().is_some_and(|p| p.key == key))
    }
    pub fn join(&mut self, guest: Guest) -> Result<usize, &'static str> {
        let i = if let Some(i) = self.locate(&guest.key) {
            let p = self.seats[i].as_mut().unwrap();
            p.connection = guest.connection;
            p.away = None;
            p.delegated = false;
            i
        } else {
            if self.game.is_some() {
                return Err("牌局已开始，请另开一桌");
            }
            let i = self
                .seats
                .iter()
                .position(Option::is_none)
                .ok_or("房间已满")?;
            self.seats[i] = Some(guest);
            i
        };
        self.revision += 1;
        Ok(i)
    }
    // Explicit handoff keeps the guest identity and skips the disconnect grace period.
    pub fn delegate(&mut self, i: usize, now: Instant) -> bool {
        if self.game.is_none() {
            return false;
        }
        let p = self.seats[i].as_mut().unwrap();
        p.away = Some(now);
        p.delegated = true;
        p.ready = false;
        self.revision += 1;
        true
    }
    pub fn leave(&mut self, i: usize) {
        self.seats[i] = None;
        if i == self.host {
            self.host = self.seats.iter().position(Option::is_some).unwrap_or(0);
        }
        self.revision += 1;
    }
    fn start(&mut self, rules: &'static Rules, now: Instant) {
        let mut deck: Vec<_> = (0..96).map(|i| i % 24).collect();
        deck.shuffle(&mut rand::rng());
        self.deck.clone_from(&deck);
        self.decisions.clear();
        self.tracker = Default::default();
        let mut game = Game::new(rules, deck).unwrap();
        while game.phase() == Phase::Deal {
            game.step(&[]);
        }
        self.game = Some(game);
        self.round += 1;
        self.step += 1;
        self.since = now;
        self.event = None;
        self.draw = None;
        self.replies = [None; 3];
        for p in self.seats.iter_mut().flatten() {
            p.ready = false;
        }
    }
    pub fn command(
        &mut self,
        i: usize,
        msg: &Value,
        rules: &'static Rules,
        now: Instant,
    ) -> Result<(), &'static str> {
        match msg["op"].as_str().unwrap_or("") {
            "bot" if self.game.is_none() && i == self.host => {
                self.bot = msg["bot"].as_u64().filter(|id| *id < 6).ok_or("未知牌友")? as u8;
            }
            "ready" if !self.playing() && msg["round"].as_u64() == Some(self.round as u64) => {
                let host = i == self.host;
                if host {
                    if self.seats.iter().flatten().count() < 2 {
                        return Err("请等一位好友入座");
                    }
                    if self.seats.iter().enumerate().any(|(j, p)| {
                        j != i && p.as_ref().is_some_and(|p| !p.ready || p.away.is_some())
                    }) {
                        return Err("请等好友上线并准备");
                    }
                    self.start(rules, now)
                } else {
                    self.seats[i].as_mut().unwrap().ready = msg["ready"].as_bool() == Some(true);
                }
            }
            "play"
                if self.playing()
                    && msg["step"].as_u64() == Some(self.step)
                    && self.replies[i].is_none() =>
            {
                let v = self
                    .game
                    .as_ref()
                    .unwrap()
                    .view(i)
                    .ok_or("请等待其他玩家")?;
                let a = v
                    .actions
                    .into_iter()
                    .find(|a| Some(a.code() as u64) == msg["code"].as_u64())
                    .ok_or("该操作不可用")?;
                self.replies[i] = Some(a)
            }
            _ => return Err("牌桌已更新，请重新选择"),
        }
        self.revision += 1;
        self.touched = now;
        Ok(())
    }
    fn timeout(&self, i: usize, now: Instant) -> f64 {
        let elapsed = (now - self.since).as_secs_f64();
        match &self.seats[i] {
            None => 0.85 - elapsed,
            Some(p) if p.delegated => 0.85 - elapsed,
            Some(p) if p.away.is_some() => {
                (60.0 - (now - p.away.unwrap()).as_secs_f64()).max(0.85 - elapsed)
            }
            _ => {
                if self.game.as_ref().unwrap().phase() == Phase::Claim {
                    30.0 - elapsed
                } else {
                    60.0 - elapsed
                }
            }
        }
    }
    pub fn tick(&mut self, now: Instant, ai: &mut Strategy) {
        if !self.playing() {
            for i in 0..3 {
                if self.seats[i]
                    .as_ref()
                    .and_then(|p| p.away)
                    .is_some_and(|t| now - t.max(self.since) > Duration::from_secs(120))
                {
                    self.leave(i)
                }
            }
            return;
        }
        let g = self.game.as_ref().unwrap();
        if now - self.since < Duration::from_millis(550) {
            return;
        }
        let actors = g.actors();
        for &i in actors {
            if self.replies[i].is_some() {
                continue;
            }
            let v = g.view(i).unwrap();
            let choice = if v.actions.len() == 1 && g.phase() == Phase::Claim {
                0
            } else if self.timeout(i, now) <= 0.0 {
                if self.seats[i].is_some() {
                    ai.decide(&v, true)
                } else if self.bot == 2 {
                    let row = sdr::training::encode(g, &v, &sdr::bots::SIGNATURE);
                    let allowed: Vec<_> = (0..v.actions.len() as i32).collect();
                    FAMILY
                        .select(&row, &v, &allowed)
                        .unwrap_or_else(|| ai.decide(&v, true))
                } else {
                    sdr::bots::choose(self.bot, g, &v, &self.tracker, ai)
                }
            } else {
                continue;
            };
            self.replies[i] = Some(v.actions[choice]);
        }
        let actions: Vec<_> = self.replies.iter().flatten().copied().collect();
        if actions.len() != actors.len() {
            return;
        }
        let g = self.game.as_mut().unwrap();
        self.event = winning_index(&actions).map(|j| actions[j]);
        self.draw = if g.phase() == Phase::Draw {
            g.wall().last().map(|t| (g.seat(), *t))
        } else {
            None
        };
        assert!(self.tracker.step_game(g, &actions));
        // Replies are in ascending server seat order, including passes and AI moves.
        if !actions.is_empty() {
            self.decisions
                .push(actions.iter().map(|a| a.code()).collect());
        }
        self.replies = [None; 3];
        self.step += 1;
        self.since = now;
        self.touched = now;
        self.revision += 1;
    }
    pub fn snapshot(&self, id: &str, i: usize, now: Instant) -> Value {
        // Rotate only at the wire boundary. Rule priority stays in server seat order.
        let local = |s: usize| (s + 3 - i) % 3;
        let order = [i, (i + 1) % 3, (i + 2) % 3];
        let players = order.map(|j| {
            self.seats[j].as_ref().map(|p| {
                json!({
                    "name":p.name,"ready":p.ready,"away":p.away.is_some(),
                    "auto":p.delegated || p.away.is_some_and(|t|(now-t).as_secs()>=60)
                })
            })
        });
        let mut out = json!({"room":id,"bot":self.bot,"players":players,"host":local(self.host),"round":self.round,"step":self.step,"dealer":local(0)});
        let Some(g) = &self.game else { return out };
        let hands = order.map(|j| {
            let h = &g.hands()[j];
            let tiles = if i == j || g.result().is_some() {
                h.counts
                    .iter()
                    .enumerate()
                    .flat_map(|(t, &n)| std::iter::repeat_n(t, n as usize))
                    .collect::<Vec<_>>()
            } else {
                vec![]
            };
            let melds = h
                .melds
                .iter()
                .map(|m| json!([m.kind as u8, m.tile]))
                .collect::<Vec<_>>();
            json!({"tiles":tiles,"count":h.counts.iter().sum::<u8>(),"melds":melds})
        });
        let event = if let Some((s, t)) = self.draw {
            json!(["draw", local(s), if s == i { t as i32 } else { -1 }])
        } else if let Some(a) = self.event {
            json!([a.kind as u8, local(a.seat), a.tile])
        } else {
            Value::Null
        };
        let actions = if self.replies[i].is_none() {
            g.view(i)
                .map(|v| {
                    v.actions
                        .iter()
                        .map(|a| json!([a.kind as u8, a.tile, a.code()]))
                        .collect::<Vec<_>>()
                })
                .unwrap_or_default()
        } else {
            vec![]
        };
        let river = g
            .river()
            .iter()
            .map(|&(s, t)| [local(s), t])
            .collect::<Vec<_>>();
        let result = g
            .result()
            .map(|r| json!({"winner":r.winner.map(local),"self":r.self_draw,"hu":r.hu}));
        out["game"] = json!({"phase":g.phase() as u8+1,"seat":local(g.seat()),"jing":g.jing_tile(),"wall":g.wall().len(),
            "hands":hands,"river":river,"event":event,"actions":actions,"result":result,
            "seconds":self.timeout(i,now).max(0.0)});
        if g.result().is_some() {
            out["replay"] = json!({"deck": self.deck, "decisions": self.decisions});
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn guest(n: u64) -> Guest {
        Guest {
            key: n.to_string(),
            name: "茶客".into(),
            connection: n,
            ready: false,
            delegated: false,
            away: None,
        }
    }
    fn start(n: u64) -> (Room, &'static Rules, Instant) {
        let rules = Box::leak(Box::new(Rules::enshi()));
        let now = Instant::now();
        let mut room = Room::new(now);
        for i in 0..n {
            room.join(guest(i)).unwrap();
        }
        let ready = json!({"op":"ready","ready":true,"round":0});
        assert!(room.command(0, &ready, rules, now).is_err());
        for i in 1..n {
            room.command(i as usize, &ready, rules, now).unwrap();
        }
        room.command(0, &ready, rules, now).unwrap();
        (room, rules, now)
    }
    #[test]
    fn isolation_and_replay_protection() {
        let (mut room, rules, now) = start(3);
        let v = room.snapshot("123456", 1, now);
        assert_eq!(v["dealer"], 2);
        assert_eq!(v["game"]["hands"][0]["tiles"].as_array().unwrap().len(), 19);
        assert_eq!(v["game"]["hands"][2]["tiles"], json!([]));
        assert!(room.join(guest(9)).is_err());
        let a = room.game.as_ref().unwrap().view(0).unwrap().actions[0];
        let m = json!({"op":"play","step":room.step,"code":a.code()});
        assert!(room.command(1, &m, rules, now).is_err());
        assert!(
            room.command(
                0,
                &json!({"op":"play","step":room.step,"code":999}),
                rules,
                now
            )
            .is_err()
        );
        room.command(0, &m, rules, now).unwrap();
        assert!(room.command(0, &m, rules, now).is_err());
        room.tick(now + Duration::from_secs(1), &mut Strategy::new(rules));
        assert!(room.command(0, &m, rules, now).is_err());
    }
    #[test]
    fn disconnected_seat_is_preserved_and_can_be_reclaimed() {
        let (mut room, rules, now) = start(2);
        let mut ai = Strategy::new(rules);
        room.seats[0].as_mut().unwrap().away = Some(now);
        let step = room.step;
        room.tick(now + Duration::from_secs(59), &mut ai);
        assert_eq!(step, room.step);
        room.tick(now + Duration::from_secs(61), &mut ai);
        assert_eq!(step + 1, room.step);
        let mut p = guest(0);
        p.connection = 99;
        assert_eq!(room.join(p), Ok(0));
        assert!(room.seats[0].as_ref().unwrap().away.is_none());
        room.leave(0);
        assert_eq!(room.host, 1);
    }
    #[test]
    fn delegation_is_immediate_and_keeps_the_original_seat() {
        let (mut room, rules, now) = start(2);
        let step = room.step;
        assert!(room.delegate(0, now));
        assert_eq!(room.snapshot("123456", 1, now)["players"][2]["auto"], true);
        room.tick(now + Duration::from_secs(1), &mut Strategy::new(rules));
        assert_eq!(room.step, step + 1);
        assert_eq!(room.join(guest(0)), Ok(0));
        assert_eq!(room.host, 0);
        assert_eq!(
            room.snapshot("123456", 1, now + Duration::from_secs(1))["players"][2]["auto"],
            false
        );
    }

    #[test]
    fn host_selects_before_start() {
        let rules = Box::leak(Box::new(Rules::enshi()));
        assert_eq!(rules.signature(), sdr::bots::SIGNATURE);
        let now = Instant::now();
        let mut room = Room::new(now);
        room.join(guest(0)).unwrap();
        room.join(guest(1)).unwrap();
        let m = json!({"op":"bot","bot":4});
        assert!(room.command(1, &m, rules, now).is_err());
        assert!(
            room.command(0, &json!({"op":"bot","bot":256}), rules, now)
                .is_err()
        );
        room.command(0, &m, rules, now).unwrap();
        assert_eq!(room.snapshot("123456", 1, now)["bot"], 4);
        room.start(rules, now);
        assert!(room.command(0, &m, rules, now).is_err());
    }
    #[test]
    fn unattended_rounds_finish() {
        for (n, id) in (0..6).map(|id| (2, id)).chain([(3, 5)]) {
            let (mut room, rules, now) = start(n);
            room.bot = id;
            let mut ai = Strategy::new(rules);
            for i in 1..=300 {
                assert!(
                    room.snapshot("123456", 0, room.since)
                        .get("replay")
                        .is_none()
                );
                room.tick(now + Duration::from_secs(i * 61), &mut ai);
                if !room.playing() {
                    break;
                }
            }
            assert!(!room.playing());
            let data = room.snapshot("123456", 1, room.since);
            assert_eq!(data["replay"]["deck"].as_array().unwrap().len(), 96);
            assert!(!data["replay"]["decisions"].as_array().unwrap().is_empty());
            room.start(rules, room.since);
            assert!(room.decisions.is_empty());
            assert!(
                room.snapshot("123456", 1, room.since)
                    .get("replay")
                    .is_none()
            );
        }
    }
}
