"""Bind a scene snapshot to its session without storing the user's image or answers."""
import hashlib
import hmac
import json
import re
from uuid import UUID, uuid4

from app.schemas import SceneTask


def signature(task: SceneTask, session_id: UUID, nonce: str, secret: str) -> str:
    signing_key = hmac.new(secret.encode(), b"SightSpeak scene task v1", hashlib.sha256).digest()
    payload = json.dumps({
        "sessionId": str(session_id), "nonce": nonce,
        "task": task.model_dump(mode="json", exclude={"id"}),
    }, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hmac.new(signing_key, payload.encode(), hashlib.sha256).hexdigest()


def bind_task(task: SceneTask, session_id: UUID, secret: str) -> SceneTask:
    nonce = uuid4().hex
    return task.model_copy(update={"id": f"scene-{nonce}.{signature(task, session_id, nonce, secret)}"})


def is_bound_task(task: SceneTask, session_id: UUID, secret: str) -> bool:
    if not secret or not task.id.startswith("scene-"):
        return False
    nonce, separator, claimed = task.id[6:].partition(".")
    if not separator or not re.fullmatch(r"[0-9a-f]{32}", nonce) or not re.fullmatch(r"[0-9a-f]{64}", claimed):
        return False
    return hmac.compare_digest(claimed, signature(task, session_id, nonce, secret))
