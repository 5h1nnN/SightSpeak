#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
mkdir -p .asr
if [ ! -d .asr/whisper.cpp ]; then
    git clone --depth 1 --branch v1.8.3 https://github.com/ggml-org/whisper.cpp.git .asr/whisper.cpp
fi
cmake -S .asr/whisper.cpp -B .asr/whisper.cpp/build \
    -DCMAKE_BUILD_TYPE=Release -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF -DGGML_METAL=OFF
cmake --build .asr/whisper.cpp/build --target whisper-cli -j 8

model=.asr/ggml-base.en-q5_1.bin
checksum=4baf70dd0d7c4247ba2b81fafd9c01005ac77c2f9ef064e00dcf195d0e2fdd2f
if ! printf '%s  %s\n' "$checksum" "$model" | shasum -a 256 -c >/dev/null 2>&1; then
    curl -fL --retry 2 --connect-timeout 15 --max-time 240 \
        https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en-q5_1.bin \
        -o "$model.part"
    printf '%s  %s\n' "$checksum" "$model.part" | shasum -a 256 -c
    mv "$model.part" "$model"
fi
printf '%s\n' 'Local English transcription is ready.'
