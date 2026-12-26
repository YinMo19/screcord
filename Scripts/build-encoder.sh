#!/bin/bash
# Build the standalone macOS FFmpeg helper. Requires Xcode, pkg-config and NASM.
# Place the two source archives next to this script for an offline rebuild.
set -euo pipefail

sources="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d /tmp/screcord-encoder.XXXXXX)"
trap 'rm -rf "$work"' EXIT
out="${1:-build/encoder}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
revision=b35605ace3ddf7c1a5d67a2eb553f034aef41d55
export MACOSX_DEPLOYMENT_TARGET=15.0
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

fetch() {
    if [[ -f "$sources/$1" ]]; then
        cp "$sources/$1" "$1"
    else
        curl --fail --location --retry 3 "$2" -o "$1"
    fi
    echo "$3  $1" | shasum -a 256 -c -
}

cd "$work"
fetch ffmpeg-8.1.4.tar.xz https://ffmpeg.org/releases/ffmpeg-8.1.4.tar.xz \
    8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac
fetch x264.tar.gz "https://code.videolan.org/videolan/x264/-/archive/$revision/x264-$revision.tar.gz" \
    cd71a7515b0e9a012e1ac9b1f8415bebcaf6fc97d4db32286642ac4c0fbe24f9
tar -xf ffmpeg-8.1.4.tar.xz
tar -xf x264.tar.gz
cp ffmpeg-8.1.4/COPYING.GPLv2 "$out/FFmpeg-COPYING.txt"
cp "x264-$revision/COPYING" "$out/x264-COPYING.txt"

for arch in arm64 x86_64; do
    cpu="${arch/arm64/aarch64}"
    prefix="$work/$arch"
    mkdir -p "$prefix/x264" "$prefix/ffmpeg"
    cd "$prefix/x264"
    CC="clang -arch $arch" "$work/x264-$revision/configure" \
        --host="$cpu-apple-darwin" --prefix="$prefix" \
        --enable-static --enable-pic --disable-cli --bit-depth=8
    make -j8
    make install-lib-static

    cd "$prefix/ffmpeg"
    PKG_CONFIG_PATH= PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" \
        "$work/ffmpeg-8.1.4/configure" --enable-cross-compile --target-os=darwin \
        --arch="$cpu" --cc="clang -arch $arch" --pkg-config=pkg-config \
        --disable-autodetect --disable-network --disable-doc --disable-debug \
        --disable-ffplay --disable-ffprobe --disable-avdevice --disable-everything \
        --enable-gpl --enable-libx264 --enable-protocol=file,pipe \
        --enable-demuxer=matroska --enable-muxer=matroska,mp4 \
        --enable-parser=h264,aac --enable-decoder=rawvideo,pcm_f32le,h264,aac \
        --enable-encoder=libx264,aac --enable-filter=amix,aresample,aformat,format,scale \
        --enable-bsf=aac_adtstoasc,extract_extradata,h264_mp4toannexb
    make -j8 ffmpeg
done

lipo -create "$work"/{arm64,x86_64}/ffmpeg/ffmpeg -output "$out/ffmpeg"
lipo -verify_arch arm64 "$out/ffmpeg"
lipo -verify_arch x86_64 "$out/ffmpeg"
