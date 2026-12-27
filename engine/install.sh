#!/bin/sh
set -eu
cd "$(dirname "$0")"
case "$(uname)" in
 Darwin) ext=dylib; platform=macos ;;
 Linux) ext=so; platform=linux ;;
 *) echo "Unsupported desktop platform" >&2; exit 1 ;;
esac
cargo build --manifest-path bridge/Cargo.toml --locked --release
dir=../godot/.sdr
mkdir -p "$dir"
cp "bridge/target/release/libsdr_bridge.$ext" "$dir/"
cat > "$dir/sdr.gdextension" <<END
[configuration]
entry_symbol = "gdext_rust_init"
compatibility_minimum = "4.6"
[libraries]
$platform.$(uname -m | sed s/aarch64/arm64/) = "res://.sdr/libsdr_bridge.$ext"
END
