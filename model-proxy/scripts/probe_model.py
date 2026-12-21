"""M1 live capability checks for the configured model; never prints the API key."""
import argparse
import base64
import json
from pathlib import Path
import time

import httpx

from app.config import Settings, ROOT
from app.schemas import Level
from app.vocabulary import search_vocabulary

DEFAULT_IMAGE = ROOT.parent / "SightSpeak" / "Resources" / "park-walkway.jpg"


def request_json(client: httpx.Client, settings: Settings, label: str, content: str | list) -> dict:
    start = time.monotonic()
    response = client.post(settings.base_url + "/chat/completions", headers={
        "Authorization": "Bearer " + settings.api_key,
    }, json={
        "model": settings.model,
        "messages": [{"role": "user", "content": content}],
        "max_tokens": 2000,
        "temperature": 0.1,
        "response_format": {"type": "json_object"},
    })
    if not response.is_success:
        try:
            message = str(response.json().get("error", {}).get("message", ""))[:200]
        except (ValueError, AttributeError):
            message = "Non-JSON error response"
        raise RuntimeError(f"{label}: HTTP {response.status_code} {message.replace(settings.api_key, '[redacted]')}")
    result = json.loads(response.json()["choices"][0]["message"]["content"])
    if not isinstance(result, dict):
        raise ValueError(f"{label}: response is not a JSON object")
    print(f"{label}: {time.monotonic() - start:.1f}s, JSON keys {list(result)}")
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--image", type=Path, default=DEFAULT_IMAGE)
    args = parser.parse_args()
    settings = Settings.load()
    if not settings.configured:
        print("Model configuration or API key is missing")
        return 1
    try:
        with httpx.Client(timeout=90, trust_env=settings.trust_env) as client:
            text = request_json(client, settings, "text", 'Return only JSON {"result":"ready"}.')
            if text.get("result") != "ready":
                raise ValueError("Text probe did not return the expected value")
            data = base64.b64encode(args.image.read_bytes()).decode()
            vision = request_json(client, settings, "image", [
                {"type": "text", "text": "Describe only visible scene details. Return JSON with observations (three factual descriptions) and queryTerms (five English search terms)."},
                {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + data}},
            ])
            if not isinstance(vision.get("observations"), list) or not isinstance(vision.get("queryTerms"), list):
                raise ValueError("Image probe does not include observations and queryTerms lists")
            print("Image observations:", json.dumps(vision["observations"], ensure_ascii=False)[:800])
            # Use a controlled sample of real entries to verify that the model can
            # select from retrieved IDs rather than inventing vocabulary entries.
            words = search_vocabulary(["path", "pedestrian", "meadow", "landscape", "distance"], Level.CET6)
            if len(words) < 3:
                raise ValueError("Build the real vocabulary index before running the probe")
            candidates = [{"id": word.id, "lemma": word.lemma, "levels": word.levels, "meaning": word.meaningZh} for word in words]
            task = request_json(client, settings, "retrieval-grounded task", json.dumps({
                "instructions": "Generate a CET-6 picture-description exercise. Return JSON with title, prompt, exactly three observable goals (each has hint and reference), and selectedWordIds (3–5 candidate IDs). Choose only words from candidates that fit the visible facts.",
                "observations": vision["observations"],
                "candidates": candidates,
            }, ensure_ascii=False))
            selected = task.get("selectedWordIds")
            if (not isinstance(task.get("title"), str) or not isinstance(task.get("prompt"), str)
                    or not isinstance(task.get("goals"), list) or len(task["goals"]) != 3
                    or not all(isinstance(goal, dict) and goal.get("hint") and goal.get("reference") for goal in task["goals"])
                    or not isinstance(selected, list) or not 3 <= len(selected) <= 5
                    or len(set(selected)) != len(selected) or not set(selected) <= {word.id for word in words}):
                raise ValueError("Task probe did not return valid goals and actual vocabulary IDs")
            print("Task selected word IDs:", selected)
            result = request_json(client, settings, "assessment", """Return JSON with `statuses` mapping the four target words pedestrian, path, landscape, distance to one of used, equivalent, missing, misused, uncertain. Scene: people walking on a path across a grassy landscape, distant hills. Answer: Several people are walking on a path; the distance is a bicycle. Use only the confirmed response as evidence. Include `explanations` keyed by each target. Evaluate meaning as well as word spelling.""")
            print("Assessment statuses:", json.dumps(result.get("statuses", {}), ensure_ascii=False)[:500])
            expected = {"pedestrian": "equivalent", "path": "used", "landscape": "missing", "distance": "misused"}
            if result.get("statuses") != expected:
                raise ValueError("Assessment probe does not match the manually checked expected statuses")
    except (RuntimeError, ValueError, KeyError, IndexError, TypeError, httpx.HTTPError) as exc:
        print(str(exc).replace(settings.api_key, "[redacted]"))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
