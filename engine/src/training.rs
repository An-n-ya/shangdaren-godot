use super::*;
pub struct Rng(pub u64);
impl Rng {
    pub fn pick(&mut self, n: usize) -> usize {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        ((z ^ (z >> 31)) % n as u64) as usize
    }
}
pub fn deck(rng: &mut Rng) -> Vec<usize> {
    let mut d: Vec<_> = (0..96).map(|i| i / 4).collect();
    for j in (1..96).rev() {
        d.swap(j, rng.pick(j + 1));
    }
    d
}
pub type Row = [u8; 128];
pub fn action_id(a: Action) -> u8 {
    use Kind::*;
    match a.kind {
        Discard => a.tile as u8,
        Added | Concealed => 24 + a.tile as u8,
        Pass => 48,
        Chi => 49,
        Peng => 50,
        Open => 51,
        Hu | SelfDraw => 52,
    }
}
// The same encoder feeds offline imitation and live inference.
// [0,120) is observable. [120,128) is reserved for labels and game id.
pub fn encode(g: &Game, v: &View, signature: &[i32]) -> Row {
    let mut row = [0; 128];
    row[..24].copy_from_slice(&v.hand.counts);
    row[24..48].copy_from_slice(&v.unseen);
    for m in &v.hand.melds {
        let i = 48 + m.tile;
        match m.kind {
            Kind::Chi => {
                let b = i / 3 * 3;
                for x in &mut row[b..b + 3] {
                    *x += 1;
                }
            }
            Kind::Peng => row[i] += 8,
            Kind::Concealed => row[i] += 16,
            _ => row[i] += 24,
        }
    }
    for &a in &v.actions {
        match action_id(a) as usize {
            i @ 0..=23 => row[72 + i] |= 1,
            i @ 24..=47 => row[48 + i] |= 2,
            i => row[117] |= 1 << (i - 48),
        }
    }
    // Bit 2 identifies the public flipped tile independently of the action mask.
    if let Some(t) = v.jing_tile {
        row[72 + t] |= 4;
    }
    for (dst, &s) in row[96..114].iter_mut().zip(signature) {
        *dst = u8::try_from(s).unwrap();
    }
    row[114] = v.actions[0].seat as u8;
    row[115] = g.wall().len() as u8;
    if g.phase() == Phase::Claim {
        row[116] = g.river().last().unwrap().1 as u8 + 1;
        row[118] = g.seat() as u8 + 1;
    }
    row[119] = v.hand.melds.len() as u8;
    row
}
