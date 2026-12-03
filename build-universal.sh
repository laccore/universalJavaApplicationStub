#!/usr/bin/env bash
# Builds universalJavaApplicationStub as redistributable thin (arm64, x86_64)
# and universal (lipo'd) Mach-O binaries, using shc.
#
# Usage: ./build-universal.sh [output-dir]
#   output-dir defaults to ./build
#
# Requires: shc (brew install shc), clang (Xcode command line tools)
#
# IMPORTANT: shc must be invoked with -r ("relax security, make a
# redistributable binary"). Without -r, shc mixes the stat() metadata of
# the script's interpreter (/bin/bash: inode, device, uid/gid, size,
# mtime, ctime) into the decryption key. The resulting binary only runs
# on the machine that built it, and only until /bin/bash changes (e.g. a
# macOS update). Anywhere else the script decrypts to garbage and fails
# with a cryptic, garbled error rather than a clean message. This is a
# known shc footgun, not a bug in universalJavaApplicationStub itself.
#
# Per-architecture minimum macOS versions are set explicitly below rather
# than left to the compiler's default (which targets whatever macOS
# version is running on the build machine): arm64 Macs never run anything
# older than macOS 11 (Big Sur) in the first place, and x86_64 is kept at
# 10.10 (Yosemite) for broad compatibility with older Intel Macs.

set -euo pipefail

SRC_SCRIPT="src/universalJavaApplicationStub"
ARM64_MIN="11.0"
X86_64_MIN="10.10"
OUT_DIR="${1:-build}"

if [ ! -f "$SRC_SCRIPT" ]; then
	echo "Error: $SRC_SCRIPT not found. Run this script from the repo root." >&2
	exit 1
fi

if ! command -v shc >/dev/null 2>&1; then
	echo "Error: shc not found. Install with: brew install shc" >&2
	exit 1
fi

mkdir -p "$OUT_DIR"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

cp "$SRC_SCRIPT" "$WORK_DIR/universalJavaApplicationStub"
pushd "$WORK_DIR" >/dev/null

echo "Building arm64 slice (minos $ARM64_MIN)..."
CFLAGS="-arch arm64 -mmacosx-version-min=$ARM64_MIN" shc -r -f universalJavaApplicationStub
mv universalJavaApplicationStub.x stub_arm64
rm -f universalJavaApplicationStub.x.c

echo "Building x86_64 slice (minos $X86_64_MIN)..."
CFLAGS="-arch x86_64 -mmacosx-version-min=$X86_64_MIN" shc -r -f universalJavaApplicationStub
mv universalJavaApplicationStub.x stub_x86_64
rm -f universalJavaApplicationStub.x.c

echo "Combining into universal binary..."
lipo -create -output stub_universal stub_arm64 stub_x86_64

popd >/dev/null

cp "$WORK_DIR/stub_arm64" "$OUT_DIR/universalJavaApplicationStub_arm64"
cp "$WORK_DIR/stub_x86_64" "$OUT_DIR/universalJavaApplicationStub_x86_64"
cp "$WORK_DIR/stub_universal" "$OUT_DIR/universalJavaApplicationStub_universal"
chmod ugo+rx "$OUT_DIR"/universalJavaApplicationStub_*

echo
echo "Built:"
for f in "$OUT_DIR"/universalJavaApplicationStub_arm64 "$OUT_DIR"/universalJavaApplicationStub_x86_64 "$OUT_DIR"/universalJavaApplicationStub_universal; do
	echo "  $f"
	file "$f" | sed 's/^/    /'
done

echo
echo "Verifying each slice runs (expect a sensible '... No such file or directory'"
echo "error about Contents/Java, NOT garbled output, since this isn't run from inside"
echo "a real app bundle):"
echo
echo "--- arm64 (native) ---"
"$OUT_DIR/universalJavaApplicationStub_arm64" || true
echo
echo "--- x86_64 (via Rosetta if on Apple Silicon) ---"
arch -x86_64 "$OUT_DIR/universalJavaApplicationStub_x86_64" || true
