#!/bin/bash
# Build libgstlibcamera.so from the Ubuntu libcamera 0.7.0-1ubuntu2 source with
# 0001-gstreamer-drop-requests-without-sensor-timestamp.patch applied.
# Needs no root and installs nothing: headers come from `apt download`.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
DL=$HERE/dl
SYSROOT=$DL/sysroot
OUT=$HERE/build
UBUNTU_VER=0.7.0-1ubuntu2
ORIG=libcamera_0.7.0.orig.tar.gz
ORIG_SHA256=ebd90a3aa2ca87a39323ffb7a4f5bbf72090b43a2431133759620b63e982db87

installed=$(dpkg-query -W -f '${Version}' libcamera0.7)
if [ "$installed" != "$UBUNTU_VER" ]; then
	echo "libcamera0.7 is $installed, patch build expects $UBUNTU_VER" >&2
	exit 1
fi

mkdir -p "$DL/debs" "$DL/src" "$SYSROOT" "$OUT"

# Development headers, extracted locally (apt verifies the archive hashes).
cd "$DL/debs"
if ! ls ./*.deb >/dev/null 2>&1; then
	apt download libcamera-dev libgstreamer1.0-dev \
		libgstreamer-plugins-base1.0-dev libgio-2.0-dev
fi
for deb in ./*.deb; do
	dpkg-deb -x "$deb" "$SYSROOT"
done

# Source, verified against the signed .dsc of $UBUNTU_VER.
cd "$DL/src"
[ -f "$ORIG" ] || curl -fsSLO \
	"https://launchpad.net/ubuntu/+archive/primary/+sourcefiles/libcamera/$UBUNTU_VER/$ORIG"
echo "$ORIG_SHA256  $ORIG" | sha256sum -c -
SRC=$DL/src/libcamera
rm -rf "$SRC"
mkdir "$SRC"
tar xzf "$ORIG" -C "$SRC" --strip-components=1
cd "$SRC"
patch -p1 < "$HERE/0001-gstreamer-drop-requests-without-sensor-timestamp.patch"

# Generated sources, same control YAML set as the installed library
# (core, debug, draft; see /usr/include/libcamera/libcamera/control_ids.h).
python3 utils/codegen/gen-gst-controls.py -o "$OUT/gstlibcamera-controls.cpp" \
	-t src/gstreamer/gstlibcamera-controls.cpp.in \
	src/libcamera/control_ids_core.yaml \
	src/libcamera/control_ids_debug.yaml \
	src/libcamera/control_ids_draft.yaml

g++ -std=c++17 -O2 -g -fPIC -shared -Wall -Wno-unused-parameter \
	-DVERSION='"0.7.0"' -DPACKAGE='"libcamera"' \
	-DGLIB_VERSION_MIN_REQUIRED=GLIB_VERSION_2_40 \
	-Isrc/gstreamer \
	-I"$SYSROOT/usr/include/libcamera" \
	-I"$SYSROOT/usr/include/gstreamer-1.0" \
	-I"$SYSROOT/usr/include/glib-2.0" \
	-I"$SYSROOT/usr/lib/x86_64-linux-gnu/glib-2.0/include" \
	-o "$OUT/libgstlibcamera.so" \
	src/gstreamer/*.cpp "$OUT/gstlibcamera-controls.cpp" \
	-Wl,--no-undefined \
	-l:libcamera.so.0.7 -l:libcamera-base.so.0.7 \
	-l:libgstreamer-1.0.so.0 -l:libgstbase-1.0.so.0 \
	-l:libgstvideo-1.0.so.0 -l:libgstallocators-1.0.so.0 \
	-l:libgobject-2.0.so.0 -l:libglib-2.0.so.0

sha256sum "$OUT/libgstlibcamera.so"
echo "Done: $OUT/libgstlibcamera.so"
