import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from fastapi.testclient import TestClient
from pydantic import ValidationError

from app.main import app
from app.config import Settings
from app.schemas import Assessment, SceneTask, Level
from app.vocabulary import build_database, search_vocabulary

FIXTURES = Path(__file__).resolve().parents[2] / "SightSpeak" / "Resources"


class ContractTests(unittest.TestCase):
    def test_model_network_policy_defaults_to_direct_and_can_opt_in(self):
        with patch.dict("os.environ", {"MODEL_TRUST_ENV": "false"}):
            self.assertFalse(Settings.load().trust_env)
        with patch.dict("os.environ", {"MODEL_TRUST_ENV": "true"}):
            self.assertTrue(Settings.load().trust_env)

    def test_shared_demo_fixtures(self):
        for file in FIXTURES.glob("demo-cet*.json"):
            data = json.loads(file.read_text())
            task = SceneTask.model_validate(data["task"])
            self.assertEqual(len(data["answers"]), 2)
            for attempt in data["answers"]:
                Assessment.model_validate(attempt["assessment"]).validate_against(task, attempt["transcript"])

    def test_rejects_wrong_level_and_unknown_word_id(self):
        data = json.loads((FIXTURES / "demo-cet6.json").read_text())
        invalid = {**data["task"], "level": "CET4"}
        with self.assertRaises(ValidationError):
            SceneTask.model_validate(invalid)
        task = SceneTask.model_validate(data["task"])
        response = data["answers"][0]["assessment"]
        response["vocabularyResults"][0]["wordId"] = "not-in-task"
        with self.assertRaises(ValueError):
            Assessment.model_validate(response).validate_against(task, data["answers"][0]["transcript"])

    def test_health_does_not_expose_credentials(self):
        response = TestClient(app).get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["status"], "ok")
        self.assertEqual(set(response.json()), {"status", "modelConfigured", "mode"})


class VocabularyTests(unittest.TestCase):
    def test_level_form_and_alias_retrieval(self):
        with tempfile.TemporaryDirectory() as folder:
            database = Path(folder) / "test.sqlite3"
            self.assertGreater(build_database(database), 5000)
            terms = ["pedestrians", "people walking", "path", "grassy field"]
            cet4 = {word.id for word in search_vocabulary(terms, Level.CET4, path=database)}
            cet6 = {word.id for word in search_vocabulary(terms, Level.CET6, path=database)}
            self.assertIn("cet:path", cet4)
            self.assertIn("cet:meadow", cet4)
            self.assertNotIn("cet:pedestrian", cet4)
            self.assertIn("cet:pedestrian", cet6)
            self.assertEqual(search_vocabulary(["zzzz-unmatched"], Level.CET6, path=database), [])
            for file in FIXTURES.glob("demo-cet*.json"):
                task = SceneTask.model_validate(json.loads(file.read_text())["task"])
                ids = {w.id for w in search_vocabulary([word.lemma for word in task.vocabulary], task.level, path=database)}
                self.assertEqual(ids, {word.wordId for word in task.vocabulary})
