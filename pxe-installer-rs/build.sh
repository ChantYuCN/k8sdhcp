#!/bin/sh
# Builds both binaries and one self-extracting bundle. Run on Linux (or WSL).
#   CLI: static musl binary, no dependencies   -> target/x86_64-unknown-linux-musl/release/pxe-installer
#   GUI: GTK 4 app (dynamic)                   -> target/release/pxe-installer-gui
#   Bundle: GUI + CLI + boot/ archives in one file (makeself) -> target/pxe-installer-<version>.run
# GUI build deps (Ubuntu): sudo apt install libgtk-4-dev build-essential pkg-config
# Bundle (skipped if missing): sudo apt install makeself
#   --cli-only   static CLI only (no GUI, no bundle)
#   --no-bundle  binaries only
set -e
cargo test
rustup target add x86_64-unknown-linux-musl
cargo build --release --target x86_64-unknown-linux-musl
if [ "$1" != "--cli-only" ]; then
  cargo build --release --features gui
  # keep the GUI next to the CLI so it can find it
  cp target/x86_64-unknown-linux-musl/release/pxe-installer target/release/pxe-installer
fi
ls -l target/release/pxe-installer* target/x86_64-unknown-linux-musl/release/pxe-installer
cp -r boot/* target/release/

[ "$1" = "--cli-only" ] || [ "$1" = "--no-bundle" ] && exit 0
if ! command -v makeself >/dev/null; then
  echo "makeself not found: no bundle (sudo apt install makeself)" >&2
  exit 0
fi

# Bundle layout = the release folder layout the programs expect: GUI and CLI side by side, netboot/ and
# livesystem/ next to them (config::resolve_dir). It extracts to a folder that stays (default ./pxe-installer,
# or --target DIR), because `start` records the absolute boot folder paths for a later `pxe-ctl import`.
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -n 1)
stage=target/bundle/pxe-installer
rm -rf target/bundle
mkdir -p "$stage"
cp target/release/pxe-installer target/release/pxe-installer-gui pxe-installer-gui.desktop README.md "$stage/"
cp -r boot/* "$stage/"
cat > "$stage/run.sh" <<'RUN'
#!/bin/sh
# Bundle entry point: no arguments = GUI, arguments = CLI (./pxe-installer-<version>.run -- install --dry-run).
cd "$(dirname "$0")"
here=$(pwd)
echo "pxe-installer extracted to $here"
if [ $# -gt 0 ]; then
  exec ./pxe-installer "$@"
fi
if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
  echo "No graphical session: start the GUI later with $here/pxe-installer-gui, or use $here/pxe-installer (CLI)."
  exit 0
fi
if ldd ./pxe-installer-gui | grep -q 'not found'; then
  echo "GTK 4 is missing (sudo apt install libgtk-4-1); the CLI works without it: $here/pxe-installer" >&2
  exit 1
fi
exec ./pxe-installer-gui
RUN
chmod 755 "$stage/run.sh"
# the archives are already compressed: --nocomp keeps building and extracting fast
makeself --nocomp --sha256 --tar-quietly --target ./pxe-installer \
  "$stage" "target/pxe-installer-$version.run" "PXE Server Installer $version" ./run.sh
rm -rf target/bundle
ls -l "target/pxe-installer-$version.run"
echo "run: ./pxe-installer-$version.run [--target /opt/pxe-installer] [-- CLI args]   (--noexec: extract only)"
