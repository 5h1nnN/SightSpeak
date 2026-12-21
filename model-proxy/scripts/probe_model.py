"""M1 live capability checks for the configured model; never prints the API key."""
import argparse
import base64
import json
from pathlib import Path
import time

import httpx

from app.config import Settings, ROOT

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
        with httpx.Client(timeout=90) as client:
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
            result = request_json(client, settings, "assessment", """Return JSON with `statuses` mapping the four target words pedestrian, path, landscape, distance to one of used, equivalent, missing, misused, uncertain. Scene: people walking on a path across a grassy landscape, distant hills. Answer: Several people are walking on a path; the distance is a bicycle. Use only the confirmed response as evidence. Include `explanations` keyed by each target. Evaluate meaning as well as word spelling.""")
            print("Assessment statuses:", json.dumps(result.get("statuses", {}), ensure_ascii=False)[:500])
            if not isinstance(result.get("statuses"), dict) or not {"pedestrian", "path", "landscape", "distance"} <= result["statuses"].keys():
                raise ValueError("Assessment probe is incomplete")
    except (RuntimeError, ValueError, KeyError, IndexError, TypeError, httpx.HTTPError) as exc:
        print(str(exc).replace(settings.api_key, "[redacted]"))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
