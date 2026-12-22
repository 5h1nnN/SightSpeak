import asyncio
import logging
from pathlib import Path
from typing import Annotated
from uuid import UUID

import httpx
from fastapi import Depends, FastAPI, File, Form, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.config import Settings
from app.errors import ErrorCode, ServiceError
from app.images import MAX_IMAGE_BYTES, prepare_image
from app.model_client import Model, ModelClient
from app.practice import evaluate_answer, generate_scene
from app.schemas import Assessment, AssessmentRequest, Level, SceneTask
from app.vocabulary import DATABASE, VocabularyUnavailable, VocabularyVersionMismatch

log = logging.getLogger(__name__)
SCENE_LIMIT = MAX_IMAGE_BYTES + 64 * 1024
ASSESSMENT_LIMIT = 128 * 1024


class BodyLimitMiddleware:
    """Bound both declared and chunked bodies before multipart/JSON parsing."""
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        limit = {"/v1/scenes": SCENE_LIMIT, "/v1/assessments": ASSESSMENT_LIMIT}.get(scope.get("path"))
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
        error = ServiceError(ErrorCode.REQUEST_TOO_LARGE)
        await JSONResponse(error.payload(), status_code=error.status)(scope, receive, send)


app = FastAPI(title="SightSpeak model proxy", version="0.2.0")
app.add_middleware(BodyLimitMiddleware)
model_slots = asyncio.Semaphore(2)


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
    image: Annotated[UploadFile, File()], level: Annotated[Level, Form()],
    sessionId: Annotated[UUID, Form()], requestId: Annotated[UUID, Form()],
    settings: Annotated[Settings, Depends(get_settings)], model: Annotated[Model, Depends(get_model)],
    db_path: Annotated[Path, Depends(get_database)],
):
    try:
        data = await image.read(MAX_IMAGE_BYTES + 1)
        prepared = await asyncio.to_thread(prepare_image, data, image.content_type)
    finally:
        await image.close()
    try:
        async with asyncio.timeout(60), model_slots:
            return await generate_scene(model, settings, prepared, level, sessionId, requestId, db_path)
    except TimeoutError as exc:
        raise ServiceError(ErrorCode.MODEL_TIMEOUT) from exc


@app.post("/v1/assessments", response_model=Assessment)
async def assessments(
    request: AssessmentRequest, settings: Annotated[Settings, Depends(get_settings)],
    model: Annotated[Model, Depends(get_model)], db_path: Annotated[Path, Depends(get_database)],
):
    try:
        async with asyncio.timeout(40), model_slots:
            return await evaluate_answer(model, settings, request, db_path)
    except TimeoutError as exc:
        raise ServiceError(ErrorCode.MODEL_TIMEOUT) from exc
