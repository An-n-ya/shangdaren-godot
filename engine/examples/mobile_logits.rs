//! Compare the mobile forward pass to PyTorch using training/check_mobile.py.
use sdr::policy::Policy;
use std::io::{self, Read, Write};
fn main() -> io::Result<()> {
    let data = std::fs::read(std::env::args().nth(1).unwrap())?;
    let policy = Policy::parse(&data).expect("invalid SDR1 weights");
    let mut bytes = vec![];
    io::stdin().read_to_end(&mut bytes)?;
    assert_eq!(bytes.len() % 128, 0);
    let mut out = io::BufWriter::new(io::stdout().lock());
    for row in bytes.chunks_exact(128) {
        for x in policy
            .logits(row.try_into().unwrap())
            .expect("incompatible state")
        {
            out.write_all(&x.to_le_bytes())?;
        }
    }
    out.flush()
}
