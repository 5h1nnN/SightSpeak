"""The model connection is isolated from global macOS proxy settings."""
from collections.abc import Callable
import json
import logging
from typing import Protocol, TypeVar

import httpx
from pydantic import ValidationError

from app.config import Settings
from app.errors import ErrorCode, ServiceError

log = logging.getLogger("uvicorn.error")
T = TypeVar("T")


class InvalidModelOutput(ValueError):
    pass


class Model(Protocol):
    async def complete(self, messages: list[dict]) -> dict: ...


class ModelClient:
    def __init__(self, settings: Settings, client: httpx.AsyncClient):
        self.settings = settings
        self.client = client

    async def complete(self, messages: list[dict]) -> dict:
        if not self.settings.configured:
            raise ServiceError(ErrorCode.MODEL_UNAVAILABLE, "模型服务尚未配置。")
        try:
            response = await self.client.post(self.settings.base_url + "/chat/completions", headers={
                "Authorization": "Bearer " + self.settings.api_key,
            }, json={
                "model": self.settings.model,
                "messages": messages,
                "temperature": 0.1,
                "max_tokens": 3500,
                "response_format": {"type": "json_object"},
            })
        except httpx.TimeoutException as exc:
            raise ServiceError(ErrorCode.MODEL_TIMEOUT) from exc
        except httpx.RequestError as exc:
            log.warning("Model network error: %s", type(exc).__name__)
            raise ServiceError(ErrorCode.MODEL_UNAVAILABLE) from exc
        if not response.is_success:
            log.warning("Upstream model HTTP status: %s", response.status_code)
            raise ServiceError(ErrorCode.MODEL_UNAVAILABLE)
        try:
            content = response.json()["choices"][0]["message"]["content"]
            if not isinstance(content, str) or not content.strip():
                raise InvalidModelOutput("Missing completion content")
            payload = json.loads(content)
            if not isinstance(payload, dict):
                raise InvalidModelOutput("Expected a JSON object")
            return payload
        except (ValueError, KeyError, IndexError, TypeError) as exc:
            raise InvalidModelOutput("Invalid structured completion") from exc


async def validated_completion(model: Model, messages: list[dict], validate: Callable[[dict], T], stage: str) -> T:
    """Retry format/contract failures once; propagate transport failures immediately."""
    correction = None
    for attempt in range(2):
        try:
            prompt = messages if correction is None else [*messages, {"role": "user", "content": correction}]
            payload = await model.complete(prompt)
            return validate(payload)
        except (ValueError, TypeError, KeyError, IndexError) as exc:
            if isinstance(exc, ValidationError):
                # Field locations, not raw model/user content, guide correction.
                reason = "; ".join(".".join(map(str, issue["loc"])) + ": " + issue["type"] for issue in exc.errors(include_input=False)[:5])
            else:
                reason = str(exc)[:200]
            log.info("Model contract rejected: stage=%s attempt=%s", stage, attempt + 1)
            correction = "Previous output failed validation: " + reason + ". Return a fresh complete JSON object matching the original contract."
    raise ServiceError(ErrorCode.INVALID_MODEL_OUTPUT)
