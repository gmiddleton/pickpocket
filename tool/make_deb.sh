#!/usr/bin/env bash
# Packs the Linux build into a .deb for Debian and Ubuntu.
#   flutter build linux --release && bash tool/make_deb.sh [output-dir]
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:-build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
version="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)"
case "$(uname -m)" in
  x86_64) arch=amd64; flutter_arch=x64 ;;
  aarch64) arch=arm64; flutter_arch=arm64 ;;
  *) echo "unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac
bundle="build/linux/$flutter_arch/release/bundle"
[ -x "$bundle/pickpocket" ] || { echo "Run 'flutter build linux --release' first." >&2; exit 1; }

root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/DEBIAN" "$root/opt" "$root/usr/bin" "$root/usr/share/applications"
cp -r "$bundle" "$root/opt/pickpocket"
ln -s /opt/pickpocket/pickpocket "$root/usr/bin/pickpocket"

cat > "$root/usr/share/applications/org.pickpocket.pickpocket.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=pickpocket
Comment=Download and transcribe recordings from a Pocket recorder
Exec=/opt/pickpocket/pickpocket
Icon=audio-input-microphone
Categories=AudioVideo;Audio;Utility;
Terminal=false
DESKTOP

cat > "$root/DEBIAN/control" <<CONTROL
Package: pickpocket
Version: $version
Section: sound
Priority: optional
Architecture: $arch
Depends: libgtk-3-0, bluez, libstdc++6
Installed-Size: $(du -sk "$root/opt" | cut -f1)
Maintainer: pickpocket contributors
Description: Download and transcribe recordings from a Pocket recorder
 Downloads recordings over Bluetooth, transcribes them on this computer with
 speaker labels, and exports audio and HTML transcripts. Nothing is uploaded.
CONTROL

dpkg-deb --build --root-owner-group "$root" "$out/pickpocket_${version}_${arch}.deb"
