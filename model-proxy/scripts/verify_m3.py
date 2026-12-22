"""Exercise the real local M3 APIs using licensed photos and authored answers."""
import argparse
import json
from pathlib import Path
import time
from uuid import uuid4

import httpx

from app.config import ROOT
from app.schemas import Assessment, SceneTask
from app.vocabulary import lookup_words

CASES = {
    "park-cet6": (ROOT.parent / "SightSpeak/Resources/park-walkway.jpg", "CET6",
                  "People are walking along a path.",
                  "Several pedestrians are strolling along the paved, winding path. The vegetation is mostly green and dry brown grass across a wide meadow. Low hills and a tree stand near the hazy horizon, and a small kite flies in the sky. Some people walk their dogs, and a picnic table with benches stands near the edge of the grass."),
    "park-cet4": (ROOT.parent / "SightSpeak/Resources/park-walkway.jpg", "CET4",
                  "People are walking along a path.",
                  "Several people and their dogs are walking along a winding path through a wide meadow of green and brown grass. Low hills stretch across the hazy horizon and a kite is flying in the sky. A picnic table with benches stands near the path."),
    "study-cet4": (ROOT / "tests/samples/study-desk.jpg", "CET4",
                   "There is a computer on a wooden table.",
                   "An open portable computer is on a light wooden desk, with a dark screen and a keyboard. A black desk lamp with a long thin arm stands to the left of the laptop and extends above it. To the right are stacks of books, several volumes, loose documents, a notebook and files in a holder, with some rolled papers nearby."),
    "food-cet6": (ROOT / "tests/samples/rice-vegetables.jpg", "CET6",
                  "There is rice on a plate.",
                  "Two portions of white rice with visible grains sit on a white plate. A mixture of meat, sliced onions, red tomato pieces and green pepper is in a reddish sauce between the portions. In the background another plate of rice and clear glasses are visible, and a person in a red patterned shirt sits behind the table with a hand near it."),
}


def send(client: httpx.Client, method: str, url: str, **kwargs):
    start = time.monotonic()
    response = client.request(method, url, **kwargs)
    elapsed = round(time.monotonic() - start, 2)
    if response.status_code != 200:
        raise RuntimeError(f"{url} returned HTTP {response.status_code}: {response.text[:400]}")
    return response.json(), elapsed


def run_case(client: httpx.Client, base_url: str, name: str) -> dict:
    image, level, first, second = CASES[name]
    session_id, request_id = str(uuid4()), str(uuid4())
    task_data, seconds = send(client, "POST", base_url + "/v1/scenes", data={
        "level": level, "sessionId": session_id, "requestId": request_id,
    }, files={"image": (image.name, image.read_bytes(), "image/jpeg")})
    task = SceneTask.model_validate(task_data)
    if task.level.value != level:
        raise RuntimeError("Task level changed")
    words = lookup_words([word.wordId for word in task.vocabulary], task.level, task.vocabularyVersion)
    if set(words) != {word.wordId for word in task.vocabulary}:
        raise RuntimeError("Selected word is absent from the real level-filtered vocabulary")
    base = {
        "case": name, "level": level, "sourceVersion": task.vocabularyVersion, "sceneRequestId": request_id,
        "sceneSeconds": seconds, "goalReferences": {goal.id: goal.reference for goal in task.goals},
        "selectedWords": [{"id": word.wordId, "lemma": word.lemma, "levels": [item.value for item in word.levels],
                           "meaningZh": word.meaningZh} for word in task.vocabulary], "rounds": [],
    }
    print(f"{name}: scene {seconds}s, words {[word.lemma for word in task.vocabulary]}", flush=True)
    for round_number, transcript in enumerate((first, second), 1):
        request_id = str(uuid4())
        data, elapsed = send(client, "POST", base_url + "/v1/assessments", json={
            "sessionId": session_id, "requestId": request_id, "round": round_number,
            "task": task_data, "transcript": transcript,
        })
        assessment = Assessment.model_validate(data)
        assessment.validate_against(task, transcript)
        round_result = {"round": round_number, "requestId": request_id, "seconds": elapsed,
                        "goalCoverage": sum(r.status == "covered" for r in assessment.goalResults),
                        "correctWordCount": sum(r.status == "used" for r in assessment.vocabularyResults),
                        "goals": [r.model_dump() for r in assessment.goalResults],
                        "words": [r.model_dump() for r in assessment.vocabularyResults],
                        "suggestions": [r.model_dump() for r in assessment.suggestions],
                        "retryPrompt": assessment.retryPrompt}
        base["rounds"].append(round_result)
        print(f"  round {round_number}: {elapsed}s, content {round_result['goalCoverage']}/3, words {round_result['correctWordCount']}/{len(task.vocabulary)}", flush=True)
    return base


def run_diagnostic(client: httpx.Client, base_url: str) -> dict:
    """Use a retrieved word in an intentionally wrong sentence, plus a fragment."""
    incorrect = {"pedestrian": "A dog is a pedestrian.", "meadow": "A meadow is flying in the sky.",
                 "landscape": "A person is a landscape.", "horizon": "The horizon is a dog.",
                 "path": "A path is drinking water.", "kite": "A kite is a kind of grass.",
                 "bench": "A bench is a cloud.", "vegetation": "The dogs are vegetation.",
                 "pavement": "The pavement is a person.", "slope": "A slope is eating food.",
                 "distance": "The distance is a dog."}
    image = CASES["park-cet6"][0]
    session_id, request_id = str(uuid4()), str(uuid4())
    data, scene_seconds = send(client, "POST", base_url + "/v1/scenes", data={
        "level": "CET6", "sessionId": session_id, "requestId": request_id,
    }, files={"image": (image.name, image.read_bytes(), "image/jpeg")})
    task = SceneTask.model_validate(data)
    options = [word for word in task.vocabulary if word.lemma in incorrect]
    if not options:
        raise RuntimeError("No selected word has a manually authored misuse example")
    word = options[0]
    transcript = "People are walking in the park. " + incorrect[word.lemma]
    if len(options) > 1:
        transcript += " " + options[1].lemma.capitalize() + "..."
    feedback, seconds = send(client, "POST", base_url + "/v1/assessments", json={
        "sessionId": session_id, "requestId": str(uuid4()), "round": 1, "task": data, "transcript": transcript,
    })
    assessment = Assessment.model_validate(feedback)
    assessment.validate_against(task, transcript)
    result = next(item for item in assessment.vocabularyResults if item.wordId == word.wordId)
    print(f"Misuse diagnostic: {word.lemma} → {result.status} ({seconds}s)", flush=True)
    if result.status != "misused":
        raise RuntimeError("The actual model did not recognize the intentionally misused target")
    return {"case": "misuse-diagnostic", "selectedWord": word.wordId, "syntheticTranscript": transcript,
            "verifiedStatus": result.status, "evidence": result.evidence, "sceneSeconds": scene_seconds,
            "seconds": seconds, "allWordStatuses": [item.model_dump() for item in assessment.vocabularyResults]}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-url", default="http://127.0.0.1:8000")
    parser.add_argument("--case", choices=CASES, action="append")
    parser.add_argument("--diagnostic-only", action="store_true", help="Run one live intentional word misuse check.")
    parser.add_argument("--output", type=Path, help="Write results containing public test evidence and IDs (no credentials).")
    args = parser.parse_args()
    results = []
    success = True
    with httpx.Client(timeout=75, trust_env=False) as client:
        names = ("misuse-diagnostic",) if args.diagnostic_only else args.case or CASES
        for name in names:
            try:
                url = args.base_url.rstrip("/")
                results.append(run_diagnostic(client, url) if name == "misuse-diagnostic" else run_case(client, url, name))
            except (RuntimeError, ValueError, httpx.HTTPError) as exc:
                print(f"{name} FAILED: {exc}", flush=True)
                success = False
    if args.output:
        args.output.write_text(json.dumps(results, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
