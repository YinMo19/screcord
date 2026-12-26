# Media helper

The Screcord macOS release includes a separate FFmpeg command-line executable.
Screcord starts it as a subprocess and sends audio and video through a pipe.
This build has no network protocols enabled.

- [FFmpeg 8.1.4](https://ffmpeg.org/) is copyright the FFmpeg developers.
- [x264](https://www.videolan.org/developers/x264.html) at commit
  `b35605ace3ddf7c1a5d67a2eb553f034aef41d55` is copyright the x264 project.

The FFmpeg executable with libx264 is distributed under the GNU General Public
License, version 2 or later, without any warranty. Both license texts are
included in the app under `Contents/Resources/Licenses`. See the
[FFmpeg licensing information](https://ffmpeg.org/legal.html).

Each [release](https://github.com/YinMo19/screcord/releases) provides the
matching unmodified sources and build script in the encoder source archive.
Extract that archive and run `./build-encoder.sh` in the extracted directory
on macOS with Xcode, NASM and pkg-config installed. The script builds both
architectures and writes the helper to `build/encoder/ffmpeg`. The unsigned
helper can also be built from the repository with `./Scripts/build-encoder.sh`.
