#!/bin/sh
set -eu
cd "$(dirname "$0")"
export PYO3_PYTHON="$(command -v python)"
cargo build --release --locked --manifest-path ../engine/Cargo.toml --bin collect --bin arena --bin danger_arena
case "$(uname)" in
 Darwin) ext=dylib; export RUSTFLAGS="${RUSTFLAGS:-} -C link-arg=-undefined -C link-arg=dynamic_lookup" ;;
 Linux) ext=so ;;
 *) echo "Use Linux or macOS" >&2; exit 1 ;;
esac
cargo build --locked --release --manifest-path native/Cargo.toml
cp "native/target/release/libsdr_env.$ext" sdr_env.tmp
mv sdr_env.tmp sdr_env.so
