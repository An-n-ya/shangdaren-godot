#!/bin/bash
# Build the unified Android app with its native AI and offline assets.
set -eu
cd "$(dirname "$0")/.."
root=$PWD
mkdir -p build
if [[ $# -eq 0 ]]; then
  : "${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME or pass an existing ARM64 library}"
  case $(uname) in
    Darwin) host=darwin-x86_64 ;;
    Linux) host=linux-x86_64 ;;
  esac
  export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$host/bin/aarch64-linux-android24-clang"
  export CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384 -C strip=symbols"
  cargo build --manifest-path engine/bridge/Cargo.toml --target aarch64-linux-android --locked --release
  lib=engine/bridge/target/aarch64-linux-android/release/libsdr_bridge.so
else
  lib=$1
fi
# The original standalone bridge also exports SdrNative but lacks the trained roster.
for method in supports_guests guest_move; do
  if ! LC_ALL=C grep -aq "$method" "$lib"; then
    echo "Outdated Android bridge ($lib): missing $method. Rebuild engine/bridge." >&2
    exit 1
  fi
done
dir=$(mktemp -d "$root/build/android-export.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
cp -R godot/. "$dir/"
mkdir -p "$dir/native"
cp "$lib" "$dir/native/libsdr_bridge.so"
cat > "$dir/native/android.gdextension" <<END
[configuration]
entry_symbol = "gdext_rust_init"
compatibility_minimum = "4.6"
[libraries]
android.arm64 = "res://native/libsdr_bridge.so"
END
# A host library is needed for the editor when importing the staged project.
case $(uname) in
  Darwin) ext=dylib; platform=macos ;;
  Linux) ext=so; platform=linux ;;
esac
if [[ ! -f godot/.sdr/libsdr_bridge.$ext ]]; then engine/install.sh; fi
cp godot/.sdr/libsdr_bridge.$ext "$dir/native/"
echo "$platform.$(uname -m | sed s/aarch64/arm64/) = \"res://native/libsdr_bridge.$ext\"" >> "$dir/native/android.gdextension"
sed -e 's/package\/signed=true/package\/signed=false/' godot/export_presets.cfg > "$dir/export_presets.cfg"
apk="$root/build/shangdaren-update.apk"
godot --headless --editor --path "$dir" --import
godot --headless --path "$dir" --export-release Android "$dir/raw.apk"
tools="${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/${BUILD_TOOLS:-36.1.0}"
"$tools/zipalign" -f -P 16 4 "$dir/raw.apk" "$dir/aligned.apk"
"$tools/apksigner" sign --ks "${DEBUG_KEYSTORE:-$HOME/Library/Application Support/Godot/keystores/debug.keystore}" --ks-pass pass:android --ks-key-alias androiddebugkey --out "$apk" "$dir/aligned.apk"
"$tools/apksigner" verify "$apk"
"$tools/zipalign" -c -P 16 4 "$apk"
