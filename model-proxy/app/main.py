import asyncio
from collections.abc import Awaitable, Callable
import logging
from pathlib import Path
from typing import Annotated, TypeVar
from uuid import UUID

import httpx
from fastapi import Depends, FastAPI, File, Form, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, Response
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.config import Settings
from app.errors import ErrorCode, ServiceError
from app.images import MAX_IMAGE_BYTES, prepare_image
from app.model_client import Model, ModelClient
from app.practice import evaluate_answer, evaluate_interview, generate_scene
from app.schemas import Assessment, AssessmentRequest, InterviewFeedback, InterviewRequest, Level, SceneTask
from app.vocabulary import DATABASE, VocabularyUnavailable, VocabularyVersionMismatch
from app.transcription import MAX_AUDIO_BYTES, transcribe_audio

log = logging.getLogger("uvicorn.error")
SCENE_LIMIT = MAX_IMAGE_BYTES + 64 * 1024
ASSESSMENT_LIMIT = 128 * 1024
TRANSCRIPTION_LIMIT = MAX_AUDIO_BYTES + 64 * 1024


class BodyLimitMiddleware:
    """Bound both declared and chunked bodies before multipart/JSON parsing."""
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        limit = {"/v1/scenes": SCENE_LIMIT, "/v1/assessments": ASSESSMENT_LIMIT,
                 "/v1/interviews": ASSESSMENT_LIMIT, "/v1/transcriptions": TRANSCRIPTION_LIMIT}.get(scope.get("path"))
        if scope["type"] != "http" or scope.get("method") != "POST" or limit is None:
            return await self.app(scope, receive, send)
        headers = dict(scope.get("headers", []))
        try:
            declared = int(headers.get(b"content-length", b"0"))
        except ValueError:
            declared = limit + 1
        body = bytearray()
        if declared <= limit:
            while True:
                message = await receive()
                if message["type"] == "http.disconnect":
                    return
                chunk = message.get("body", b"")
                if len(body) + len(chunk) > limit:
                    break
                body.extend(chunk)
                if not message.get("more_body", False):
                    delivered = False

                    async def replay():
                        nonlocal delivered
                        if not delivered:
                            delivered = True
                            return {"type": "http.request", "body": bytes(body), "more_body": False}
                        return await receive()

                    return await self.app(scope, replay, send)
        message = "录音文件过大，请选择不超过 8 MiB 的音频。" if scope.get("path") == "/v1/transcriptions" else None
        error = ServiceError(ErrorCode.REQUEST_TOO_LARGE, message)
        await JSONResponse(error.payload(), status_code=error.status)(scope, receive, send)


app = FastAPI(title="SightSpeak model proxy", version="0.2.0")
app.add_middleware(BodyLimitMiddleware)
model_slots = asyncio.Semaphore(2)
asr_slots = asyncio.Semaphore(1)
T = TypeVar("T")


async def run_model_request(
    request: Request, operation: Callable[[], Awaitable[T]], timeout: float,
    *, slots: asyncio.Semaphore | None = None, timeout_code: ErrorCode = ErrorCode.MODEL_TIMEOUT,
) -> T | Response:
    """Cancel work promptly when the client leaves, including queued requests."""
    async def run() -> T:
        try:
            async with asyncio.timeout(timeout), (slots if slots is not None else model_slots):
                return await operation()
        except TimeoutError as exc:
            raise ServiceError(timeout_code) from exc

    async def wait_for_disconnect() -> None:
        while True:
            message = await request.receive()
            if message["type"] == "http.disconnect":
                return

    work = asyncio.create_task(run())
    disconnect = asyncio.create_task(wait_for_disconnect())
    try:
        done, _ = await asyncio.wait((work, disconnect), return_when=asyncio.FIRST_COMPLETED)
        if work in done:
            return await work
        await disconnect
        log.info("Client disconnected during %s", request.url.path)
        return Response(status_code=499)
    finally:
        for task in (work, disconnect):
            if not task.done():
                task.cancel()
        await asyncio.gather(work, disconnect, return_exceptions=True)



def get_settings() -> Settings:
    return Settings.load()


def get_database() -> Path:
    return DATABASE


async def get_model(settings: Annotated[Settings, Depends(get_settings)]):
    if not settings.configured:
        raise ServiceError(ErrorCode.MODEL_UNAVAILABLE, "模型服务尚未配置。")
    # Only model traffic bypasses the global/system proxy. The HTTPS certificate is verified.
    async with httpx.AsyncClient(timeout=httpx.Timeout(30.0, connect=10.0), trust_env=settings.trust_env) as client:
        yield ModelClient(settings, client)


@app.exception_handler(ServiceError)
async def service_error(_: Request, exc: ServiceError):
    return JSONResponse(exc.payload(), status_code=exc.status)


@app.exception_handler(VocabularyUnavailable)
async def vocabulary_error(_: Request, __: VocabularyUnavailable):
    error = ServiceError(ErrorCode.VOCABULARY_UNAVAILABLE)
    return JSONResponse(error.payload(), status_code=error.status)


@app.exception_handler(VocabularyVersionMismatch)
async def version_error(_: Request, __: VocabularyVersionMismatch):
    error = ServiceError(ErrorCode.VOCABULARY_VERSION_MISMATCH)
    return JSONResponse(error.payload(), status_code=error.status)


@app.exception_handler(RequestValidationError)
async def input_error(_: Request, __: RequestValidationError):
    error = ServiceError(ErrorCode.INVALID_INPUT)
    return JSONResponse(error.payload(), status_code=error.status)


@app.exception_handler(StarletteHTTPException)
async def http_error(_: Request, exc: StarletteHTTPException):
    error = ServiceError(ErrorCode.INVALID_INPUT)
    return JSONResponse(error.payload(), status_code=exc.status_code)


@app.get("/health")
def health():
    settings = Settings.load()
    return {"status": "ok", "modelConfigured": settings.configured, "mode": "development"}


@app.post("/v1/scenes", response_model=SceneTask)
async def scenes(
    http_request: Request, image: Annotated[UploadFile, File()], level: Annotated[Level, Form()],
    sessionId: Annotated[UUID, Form()], requestId: Annotated[UUID, Form()],
    settings: Annotated[Settings, Depends(get_settings)], model: Annotated[Model, Depends(get_model)],
    db_path: Annotated[Path, Depends(get_database)],
):
    try:
        data = await image.read(MAX_IMAGE_BYTES + 1)
        prepared = await asyncio.to_thread(prepare_image, data, image.content_type)
    finally:
        await image.close()
    return await run_model_request(
        http_request, lambda: generate_scene(model, settings, prepared, level, sessionId, requestId, db_path), 60
    )


@app.post("/v1/assessments", response_model=Assessment)
async def assessments(
    http_request: Request, request: AssessmentRequest, settings: Annotated[Settings, Depends(get_settings)],
    model: Annotated[Model, Depends(get_model)], db_path: Annotated[Path, Depends(get_database)],
):
    return await run_model_request(http_request, lambda: evaluate_answer(model, settings, request, db_path), 40)


@app.post("/v1/interviews", response_model=InterviewFeedback)
async def interviews(
    http_request: Request, request: InterviewRequest, settings: Annotated[Settings, Depends(get_settings)],
    model: Annotated[Model, Depends(get_model)], db_path: Annotated[Path, Depends(get_database)],
):
    return await run_model_request(http_request, lambda: evaluate_interview(model, settings, request, db_path), 50)


@app.post("/v1/transcriptions")
async def transcriptions(http_request: Request, audio: Annotated[UploadFile, File()]):
    try:
        data = await audio.read(MAX_AUDIO_BYTES + 1)
    finally:
        await audio.close()
    return await run_model_request(
        http_request, lambda: transcribe_audio(data), 45,
        slots=asr_slots, timeout_code=ErrorCode.ASR_TIMEOUT,
    )
