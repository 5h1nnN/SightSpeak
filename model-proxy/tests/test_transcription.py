import tempfile
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, patch
import wave

from fastapi.testclient import TestClient

from app.errors import ErrorCode, ServiceError
from app.main import app
from app.transcription import MAX_AUDIO_BYTES, _validate_wave, transcribe_audio


class TranscriptionTests(unittest.IsolatedAsyncioTestCase):
    async def test_missing_model_fails_explicitly(self):
        with patch("app.transcription.WHISPER_MODEL", Path("/missing-model")):
            with self.assertRaises(ServiceError) as result:
                await transcribe_audio(b"audio")
        self.assertEqual(result.exception.code, ErrorCode.ASR_UNAVAILABLE)

    async def test_empty_audio_and_silence_are_rejected(self):
        with self.assertRaises(ServiceError) as result:
            await transcribe_audio(b"")
        self.assertEqual(result.exception.code, ErrorCode.INVALID_AUDIO)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "silence.wav"
            with wave.open(str(path), "wb") as audio:
                audio.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                audio.writeframes(bytes(32000))
            with self.assertRaises(ServiceError) as silence:
                _validate_wave(path)
        self.assertEqual(silence.exception.code, ErrorCode.NO_SPEECH)


class TranscriptionAPITests(unittest.TestCase):
    def test_audio_multipart_uses_local_transcriber(self):
        transcriber = AsyncMock(return_value={"text": "A person is walking.", "source": "local_whisper"})
        with patch("app.main.transcribe_audio", transcriber), TestClient(app) as client:
            response = client.post("/v1/transcriptions", files={"audio": ("voice.m4a", b"audiobytes")})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"text": "A person is walking.", "source": "local_whisper"})
        transcriber.assert_awaited_once_with(b"audiobytes")

    def test_oversize_audio_is_rejected_before_transcription(self):
        transcriber = AsyncMock()
        with patch("app.main.transcribe_audio", transcriber), TestClient(app) as client:
            response = client.post("/v1/transcriptions", files={"audio": ("voice.m4a", bytes(MAX_AUDIO_BYTES + 65536))})
        self.assertEqual(response.status_code, 413)
        transcriber.assert_not_awaited()
