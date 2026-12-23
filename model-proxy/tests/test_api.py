from copy import deepcopy
from io import BytesIO
from pathlib import Path
import tempfile
import unittest
from uuid import uuid4

import httpx
from fastapi.testclient import TestClient
from PIL import Image

from app.config import Settings
from app.errors import ErrorCode, ServiceError
from app.main import app, get_database, get_model, get_settings, SCENE_LIMIT
from app.model_client import ModelClient, InvalidModelOutput
from app.schemas import Assessment, SceneTask
from app.vocabulary import build_database, VERSION

# Fixed input mirrors the public park photo and actual CET vocabulary entries.
VISION = {"suitable": True, "reason": None,
          "observations": ["People are walking along a path.", "The path crosses a meadow.", "Hills are visible in the distance."],
          "queryTerms": ["pedestrian", "path", "meadow", "distance"]}
DRAFT = {"title": "A park", "goals": [
    {"hint": "What are the people doing?", "reference": "People are walking along a path.", "observationIds": ["o1"]},
    {"hint": "What is around the path?", "reference": "The path crosses a meadow.", "observationIds": ["o2"]},
    {"hint": "What is in the distance?", "reference": "Hills are visible in the distance.", "observationIds": ["o3"]},
], "vocabulary": [
    {"wordId": "cet:pedestrian", "observationIds": ["o1"], "senseIndex": 0, "meaningZh": "行人", "collocation": "walking pedestrians", "example": "Pedestrians walk along the path."},
    {"wordId": "cet:path", "observationIds": ["o1", "o2"], "senseIndex": 0, "meaningZh": "小路", "collocation": "along a path", "example": "A path crosses the meadow."},
    {"wordId": "cet:meadow", "observationIds": ["o2"], "senseIndex": 0, "meaningZh": "草地", "collocation": "a green meadow", "example": "There is a meadow beside the path."},
    {"wordId": "cet:distance", "observationIds": ["o3"], "senseIndex": 0, "meaningZh": "远方", "collocation": "in the distance", "example": "Hills can be seen in the distance."},
]}
TRANSCRIPT = "People walk along a path. The distance is a bicycle."
FEEDBACK = {"goalResults": [
    {"goalId": "g1", "status": "covered", "evidence": "People walk along a path.", "hint": None},
    {"goalId": "g2", "status": "missing", "evidence": None, "hint": "可以描述草地。"},
    {"goalId": "g3", "status": "uncertain", "evidence": "The distance is a bicycle.", "hint": "尝试描述远处的小山。"},
], "vocabularyResults": [
    {"wordId": "cet:pedestrian", "status": "equivalent", "evidence": "People walk", "hint": "可用 pedestrian 描述行人。"},
    {"wordId": "cet:path", "status": "used", "evidence": "a path", "hint": None},
    {"wordId": "cet:meadow", "status": "missing", "evidence": None, "hint": "可以用 meadow 描述草地。"},
    {"wordId": "cet:distance", "status": "misused", "evidence": "The distance is a bicycle.", "hint": "用 in the distance 描述远处的物体。"},
], "suggestions": [{"original": "The distance is a bicycle.", "revision": "Hills are visible in the distance.", "explanation": "使用 in the distance 表达远处的位置。"}],
    "retryPrompt": "Describe the meadow and the hills in the distance."}


class FakeModel:
    def __init__(self, outputs):
        self.outputs = list(outputs)
        self.calls = []

    async def complete(self, messages):
        self.calls.append(messages)
        value = self.outputs.pop(0)
        if isinstance(value, Exception):
            raise value
        return deepcopy(value)


class APITests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory()
        cls.database = Path(cls.folder.name) / "cet.sqlite3"
        build_database(cls.database)
        image = BytesIO()
        Image.new("RGB", (200, 150), "green").save(image, format="JPEG")
        cls.image = image.getvalue()

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def setUp(self):
        self.settings = Settings("https://example.invalid/v1", "test-model", "test-secret", False)
        self.session = str(uuid4())
        self.client = TestClient(app)
        self.addCleanup(self.client.close)
        self.addCleanup(app.dependency_overrides.clear)
        app.dependency_overrides[get_settings] = lambda: self.settings
        app.dependency_overrides[get_database] = lambda: self.database
        self.set_model([VISION, DRAFT, FEEDBACK])

    def set_model(self, outputs):
        self.model = FakeModel(outputs)
        app.dependency_overrides[get_model] = lambda: self.model

    def scene(self, level="CET6", data=None, mime="image/jpeg"):
        return self.client.post("/v1/scenes", data={"level": level, "sessionId": self.session, "requestId": str(uuid4())},
                                files={"image": ("image.jpg", self.image if data is None else data, mime)})

    def assess(self, task, transcript=TRANSCRIPT, round=1, session=None):
        return self.client.post("/v1/assessments", json={"sessionId": session or self.session, "requestId": str(uuid4()),
                                                        "task": task, "round": round, "transcript": transcript})

    def assert_error(self, response, status, code):
        self.assertEqual(response.status_code, status, response.text)
        self.assertEqual(response.json()["code"], code)
        self.assertEqual(set(response.json()), {"code", "message", "retryable"})

    def test_full_scene_and_assessment_contract(self):
        response = self.scene()
        self.assertEqual(response.status_code, 200, response.text)
        task = response.json()
        SceneTask.model_validate(task)
        self.assertEqual(task["vocabularyVersion"], VERSION)
        self.assertEqual(task["vocabulary"][0]["lemma"], "pedestrian")
        self.assertEqual(task["vocabulary"][0]["levels"], ["CET6"])
        self.assertTrue(task["id"].startswith("scene-"))
        response = self.assess(task)
        self.assertEqual(response.status_code, 200, response.text)
        Assessment.model_validate(response.json()).validate_against(SceneTask.model_validate(task), TRANSCRIPT)
        self.assertEqual({r["wordId"]: r["status"] for r in response.json()["vocabularyResults"]},
                         {"cet:pedestrian": "equivalent", "cet:path": "used", "cet:meadow": "missing", "cet:distance": "misused"})
        self.assertEqual(len(self.model.calls), 3)
        self.set_model([FEEDBACK])
        self.assertEqual(self.assess(task, round=2).status_code, 200)

    def test_three_question_interview_evaluates_all_answers_once(self):
        task = self.scene().json()
        self.assertEqual(task["goals"][0]["hint"], "What can you see in this picture?")
        feedback = deepcopy(FEEDBACK)
        feedback.pop("retryPrompt")
        feedback["summary"] = "你描述了行人，可以补充草地与远处的小山。"
        feedback["exampleAnswer"] = "Pedestrians walk along a path across a meadow. Hills are in the distance."
        self.set_model([feedback])
        answers = [
            {"questionId": "g1", "transcript": "People walk along a path."},
            {"questionId": "g2", "transcript": "It is outdoors."},
            {"questionId": "g3", "transcript": "The distance is a bicycle."},
        ]
        payload = {"sessionId": self.session, "requestId": str(uuid4()), "task": task, "answers": answers}
        result = self.client.post("/v1/interviews", json=payload)
        self.assertEqual(result.status_code, 200, result.text)
        self.assertIn("exampleAnswer", result.json())
        self.assertEqual(len(self.model.calls), 1)
        payload["answers"] = answers[:2]
        self.assert_error(self.client.post("/v1/interviews", json=payload), 422, "INVALID_INPUT")
        payload["answers"] = [answers[1], answers[0], answers[2]]
        self.assert_error(self.client.post("/v1/interviews", json=payload), 422, "INVALID_INPUT")

    def test_grade_filter_rejects_model_selected_ineligible_id_then_recovers(self):
        cet4_draft = deepcopy(DRAFT)
        cet4_draft["vocabulary"] = cet4_draft["vocabulary"][1:]
        self.set_model([VISION, DRAFT, cet4_draft])
        response = self.scene(level="CET4")
        self.assertEqual(response.status_code, 200, response.text)
        self.assertTrue(all("CET4" in word["levels"] for word in response.json()["vocabulary"]))
        self.assertEqual(len(self.model.calls), 3)

    def test_rejects_unretrieved_id_unobserved_fact_or_invented_meaning(self):
        for mutate in (
            lambda draft: draft["vocabulary"][0].update(wordId="cet:invented"),
            lambda draft: draft["goals"][0].update(observationIds=["o999"]),
            lambda draft: draft["vocabulary"][0].update(meaningZh="凭空捏造的意思"),
        ):
            draft = deepcopy(DRAFT)
            mutate(draft)
            self.set_model([VISION, draft, draft])
            self.assert_error(self.scene(), 502, "INVALID_MODEL_OUTPUT")
            self.assertEqual(len(self.model.calls), 3)

    def test_no_matching_vocabulary_is_valid_and_distinct_from_index_failure(self):
        vision = {**VISION, "queryTerms": ["zzzzunmatched"]}
        task_draft = {**DRAFT, "vocabulary": []}
        self.set_model([vision, task_draft])
        result = self.scene()
        self.assertEqual(result.status_code, 200, result.text)
        self.assertEqual(result.json()["vocabulary"], [])
        self.set_model([{**FEEDBACK, "vocabularyResults": []}])
        response = self.assess(result.json())
        self.assertEqual(response.status_code, 200, response.text)
        app.dependency_overrides[get_database] = lambda: self.database.parent / "missing.sqlite3"
        self.set_model([])
        self.assert_error(self.scene(), 503, "VOCABULARY_UNAVAILABLE")
        self.assertEqual(len(self.model.calls), 0)

    def test_task_version_session_and_snapshot_are_fixed(self):
        scene = self.scene().json()
        self.set_model([])
        outdated = {**scene, "vocabularyVersion": "old"}
        self.assert_error(self.assess(outdated), 409, "VOCABULARY_VERSION_MISMATCH")
        changed = deepcopy(scene)
        changed["goals"][0]["reference"] = "A different goal"
        self.assert_error(self.assess(changed), 422, "INVALID_INPUT")
        self.assert_error(self.assess(scene, session=str(uuid4())), 422, "INVALID_INPUT")
        self.assert_error(self.assess(scene, transcript="  "), 422, "INVALID_INPUT")
        self.assertEqual(len(self.model.calls), 0)

    def test_used_requires_exact_word_form_and_missing_requires_no_form(self):
        task = self.scene().json()
        invalid = deepcopy(FEEDBACK)
        invalid["vocabularyResults"][0].update(status="used", evidence="People walk", hint=None)
        self.set_model([invalid, FEEDBACK])
        self.assertEqual(self.assess(task).status_code, 200)
        self.assertEqual(len(self.model.calls), 2)
        invalid = deepcopy(FEEDBACK)
        invalid["vocabularyResults"][1].update(status="missing", evidence=None, hint="补充小路。")
        self.set_model([invalid, invalid])
        self.assert_error(self.assess(task), 502, "INVALID_MODEL_OUTPUT")

        # A model can quote a substring which looks like a complete word when cut
        # out. Validation must still inspect the original answer's boundary.
        pathway_text = TRANSCRIPT.replace("a path", "a pathway")
        pathway_feedback = deepcopy(FEEDBACK)
        pathway_feedback["goalResults"][0]["evidence"] = "People walk along a pathway."
        self.set_model([pathway_feedback, pathway_feedback])
        self.assert_error(self.assess(task, transcript=pathway_text), 502, "INVALID_MODEL_OUTPUT")

    def test_rejects_unknown_duplicate_ids_and_fabricated_evidence(self):
        task = self.scene().json()
        for mutate in (
            lambda data: data["goalResults"][1].update(goalId="g1"),
            lambda data: data["vocabularyResults"][0].update(wordId="cet:unknown"),
            lambda data: data["vocabularyResults"][1].update(evidence="invented sentence"),
            lambda data: data["suggestions"][0].update(original="never said this"),
        ):
            invalid = deepcopy(FEEDBACK)
            mutate(invalid)
            self.set_model([invalid, invalid])
            self.assert_error(self.assess(task), 502, "INVALID_MODEL_OUTPUT")

    def test_inflected_word_and_uncertain_target_are_valid(self):
        task = self.scene().json()
        transcript = "Pedestrians walk along a path. The meadow..."
        feedback = deepcopy(FEEDBACK)
        feedback["goalResults"][0].update(evidence="Pedestrians walk along a path.")
        feedback["goalResults"][2].update(status="missing", evidence=None)
        feedback["vocabularyResults"][0].update(status="used", evidence="Pedestrians", hint=None)
        feedback["vocabularyResults"][2].update(status="uncertain", evidence="The meadow...", hint="请补充完整的描述。")
        feedback["vocabularyResults"][3].update(status="missing", evidence=None)
        feedback["suggestions"] = []
        self.set_model([feedback])
        response = self.assess(task, transcript=transcript)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["vocabularyResults"][2]["status"], "uncertain")

    def test_image_body_and_model_errors(self):
        self.set_model([])
        self.assert_error(self.scene(data=b"not an image"), 422, "INVALID_IMAGE")
        self.assert_error(self.scene(data=self.image, mime="image/png"), 422, "INVALID_IMAGE")
        self.assert_error(self.scene(data=b"x" * SCENE_LIMIT), 413, "REQUEST_TOO_LARGE")
        chunked = self.client.post("/v1/assessments", content=(b"x" * 65536 for _ in range(3)))
        self.assert_error(chunked, 413, "REQUEST_TOO_LARGE")
        self.assertEqual(len(self.model.calls), 0)
        self.set_model([{"suitable": False, "reason": "blank image", "observations": [], "queryTerms": []}])
        self.assert_error(self.scene(), 422, "INVALID_IMAGE")
        for error, status in [(ErrorCode.MODEL_UNAVAILABLE, 503), (ErrorCode.MODEL_TIMEOUT, 504)]:
            self.set_model([ServiceError(error)])
            self.assert_error(self.scene(), status, error.value)
            self.assertEqual(len(self.model.calls), 1)

    def test_malformed_completion_retries_once(self):
        self.set_model([InvalidModelOutput("Bad JSON"), VISION, DRAFT])
        self.assertEqual(self.scene().status_code, 200)
        self.set_model([InvalidModelOutput("Bad JSON"), InvalidModelOutput("Empty content")])
        self.assert_error(self.scene(), 502, "INVALID_MODEL_OUTPUT")
        self.assertEqual(len(self.model.calls), 2)


class ModelClientTests(unittest.IsolatedAsyncioTestCase):
    async def test_http_timeout_unauthorized_and_empty_content(self):
        settings = Settings("https://example.invalid/v1", "test", "secret", False)
        def timeout(request):
            raise httpx.ReadTimeout("timeout", request=request)
        for handler, error_code in [
            (timeout, ErrorCode.MODEL_TIMEOUT),
            (lambda request: httpx.Response(403, json={"error": {"message": "private"}}), ErrorCode.MODEL_UNAVAILABLE),
        ]:
            async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
                with self.assertRaises(ServiceError) as caught:
                    await ModelClient(settings, client).complete([])
                self.assertEqual(caught.exception.code, error_code)
        async with httpx.AsyncClient(transport=httpx.MockTransport(lambda request: httpx.Response(200, json={"choices": [{"message": {"content": ""}}]}))) as client:
            with self.assertRaises(InvalidModelOutput):
                await ModelClient(settings, client).complete([])
