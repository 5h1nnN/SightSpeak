"""Local macOS speech recognition for the iPhone simulator."""
from array import array
import asyncio
from pathlib import Path
import re
import tempfile
import wave

from app.config import ROOT
from app.errors import ErrorCode, ServiceError

MAX_AUDIO_BYTES = 8 * 1024 * 1024
MAX_AUDIO_SECONDS = 60
ASR_ROOT = ROOT / ".asr"
WHISPER_CLI = ASR_ROOT / "whisper.cpp" / "build" / "bin" / "whisper-cli"
WHISPER_MODEL = ASR_ROOT / "ggml-base.en-q5_1.bin"


async def _run(*command: str, capture: bool = False) -> bytes:
    process = await asyncio.create_subprocess_exec(
        *command,
        stdout=asyncio.subprocess.PIPE if capture else asyncio.subprocess.DEVNULL,
        stderr=asyncio.subprocess.DEVNULL,
    )
    try:
        output, _ = await process.communicate()
    except asyncio.CancelledError:
        if process.returncode is None:
            try:
                process.kill()
            except ProcessLookupError:
                pass
            await process.wait()
        raise
    if process.returncode != 0:
        raise ValueError("Audio conversion or recognition failed")
    return output or b""


def _validate_wave(path: Path) -> None:
    with wave.open(str(path), "rb") as wav:
        if wav.getframerate() != 16000 or wav.getnchannels() != 1 or wav.getsampwidth() != 2:
            raise ServiceError(ErrorCode.INVALID_AUDIO)
        frames = wav.getnframes()
        if frames == 0 or frames > 16000 * MAX_AUDIO_SECONDS:
            raise ServiceError(ErrorCode.INVALID_AUDIO)
        samples = array("h", wav.readframes(frames))
        if not samples or max(abs(sample) for sample in samples) < 64:
            raise ServiceError(ErrorCode.NO_SPEECH)


async def transcribe_audio(data: bytes) -> dict[str, str]:
    if not data or len(data) > MAX_AUDIO_BYTES:
        raise ServiceError(ErrorCode.INVALID_AUDIO)
    if not WHISPER_CLI.is_file() or not WHISPER_MODEL.is_file():
        raise ServiceError(ErrorCode.ASR_UNAVAILABLE, "本机语音转写模型尚未准备好。请启动或配置本机转写服务。")

    # Private, request-scoped files. They are removed on success, error or cancellation.
    with tempfile.TemporaryDirectory(prefix="sightspeak-asr-") as folder:
        root = Path(folder)
        original = root / "recording.audio"
        converted = root / "input.wav"
        output = root / "result"
        original.write_bytes(data)
        try:
            metadata = await _run("/usr/bin/afinfo", str(original), capture=True)
            duration = re.search(rb"estimated duration:\s*([\d.]+)\s*sec", metadata)
            if duration is None or not 0 < float(duration.group(1)) <= MAX_AUDIO_SECONDS:
                raise ServiceError(ErrorCode.INVALID_AUDIO)
            await _run("/usr/bin/afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1",
                       str(original), str(converted))
            await asyncio.to_thread(_validate_wave, converted)
        except (ValueError, OSError, wave.Error, EOFError) as exc:
            raise ServiceError(ErrorCode.INVALID_AUDIO) from exc
        try:
            await _run(str(WHISPER_CLI), "-m", str(WHISPER_MODEL), "-f", str(converted),
                       "-l", "en", "-otxt", "-of", str(output), "-nt", "-sns", "-np")
            text = " ".join(output.with_suffix(".txt").read_text(encoding="utf-8").split())
        except (ValueError, OSError, UnicodeError) as exc:
            raise ServiceError(ErrorCode.ASR_UNAVAILABLE) from exc
        if not text or text in {"[BLANK_AUDIO]", "[ Silence ]", "[silence]"}:
            raise ServiceError(ErrorCode.NO_SPEECH)
        if len(text) > 4000:
            raise ServiceError(ErrorCode.INVALID_AUDIO, "转写文本超过 4000 个字符，请缩短录音。")
        return {"text": text, "source": "local_whisper"}
