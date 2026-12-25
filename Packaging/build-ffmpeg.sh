#!/bin/bash
# LGPL-only FFmpeg for local muxing, probing and audio conversion.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export MACOSX_DEPLOYMENT_TARGET=14.0
cd "$(dirname "$0")/../.build/vendor"
version=9.1
archive="ffmpeg-$version.tar.xz"
echo "1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433  $archive" | shasum -a 256 -c -
if [[ ! -d "ffmpeg-$version" ]]; then tar -xf "$archive"; fi
cd "ffmpeg-$version"
./configure --prefix=/usr/local --install-name-dir=@loader_path --cc=clang \
    --disable-autodetect --enable-shared --disable-static --disable-doc --disable-debug \
    --disable-ffplay --disable-avdevice --disable-network --disable-hwaccels \
    --disable-encoders --enable-encoder=pcm_f32le,pcm_s16le,pcm_s24le,pcm_s32le,aac,flac,wrapped_avframe \
    --disable-filters --enable-filter=abuffer,abuffersink,anull,aformat,aresample,atrim,asetpts,volume,pan,buffer,buffersink,null,format,trim,setpts,scale \
    --enable-zlib --extra-cflags=-mmacosx-version-min=14.0 --extra-ldflags=-mmacosx-version-min=14.0
make -j5
make DESTDIR="$PWD/stage" install-progs install-libs
