"""Two-stage grounded task generation and fixed-task answer assessment."""
import asyncio
import base64
import json
import logging
from pathlib import Path
import time
from typing import Annotated
from uuid import UUID

from pydantic import Field, StringConstraints, model_validator

from app.config import Settings
from app.errors import ErrorCode, ServiceError
from app.inflections import evidence_has_form, match_forms
from app.model_client import Model, validated_completion
from app.prompts import prompt
from app.schemas import Assessment, AssessmentRequest, Contract, Goal, InterviewFeedback, InterviewRequest, Level, Observation, SceneTask, SceneVocabulary
from app.task_identity import bind_task, is_bound_task
from app.vocabulary import DATABASE, VERSION, WordEntry, lookup_words, search_vocabulary, sense_pos

log = logging.getLogger("uvicorn.error")
OVERALL_QUESTION = "What can you see in this picture?"
ShortText = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=500)]
QueryText = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]


class VisionDraft(Contract):
    suitable: bool
    reason: str | None = None
    observations: list[ShortText] = Field(max_length=8)
    queryTerms: list[QueryText] = Field(max_length=32)

    @model_validator(mode="after")
    def useful_observations(self):
        if self.suitable:
            if len(self.observations) < 3 or len(set(s.casefold() for s in self.observations)) != len(self.observations):
                raise ValueError("Suitable image requires three or more distinct observations")
        return self


class GoalDraft(Contract):
    hint: ShortText
    reference: ShortText
    observationIds: list[ShortText] = Field(min_length=1, max_length=8)


class VocabularyDraft(Contract):
    wordId: ShortText
    observationIds: list[ShortText] = Field(min_length=1, max_length=8)
    senseIndex: int = Field(ge=0)
    meaningZh: ShortText
    collocation: ShortText
    example: ShortText


class TaskDraft(Contract):
    title: ShortText
    goals: list[GoalDraft] = Field(min_length=3, max_length=3)
    vocabulary: list[VocabularyDraft] = Field(max_length=5)


def valid_observation_ids(ids: list[str], allowed: set[str]) -> bool:
    return len(ids) == len(set(ids)) and set(ids) <= allowed


def candidate_payload(word: WordEntry) -> dict:
    return {"wordId": word.id, "lemma": word.lemma, "levels": word.levels, "forms": word.accepted_forms,
            "senses": word.senses[:10], "partOfSpeech": word.partOfSpeech}


def build_scene(payload: dict, observations: list[Observation], candidates: list[WordEntry], level: Level) -> SceneTask:
    draft = TaskDraft.model_validate(payload)
    observed_ids = {item.id for item in observations}
    words_by_id = {word.id: word for word in candidates}
    if len({goal.reference.casefold() for goal in draft.goals}) != 3 or len({goal.hint.casefold() for goal in draft.goals}) != 3:
        raise ValueError("Use three distinct content goals")
    questions = [OVERALL_QUESTION, *[goal.hint for goal in draft.goals[1:]]]
    if len({question.casefold() for question in questions}) != 3 or any(
        not question.endswith("?") or question.count("?") != 1 for question in questions
    ):
        raise ValueError("Use one overall question and two distinct single detail questions")
    if any(not valid_observation_ids(goal.observationIds, observed_ids) for goal in draft.goals):
        raise ValueError("Goal observation IDs must cite known observations exactly once")
    if len({word.wordId for word in draft.vocabulary}) != len(draft.vocabulary):
        raise ValueError("Duplicate vocabulary IDs")
    vocabulary = []
    for selected in draft.vocabulary:
        entry = words_by_id.get(selected.wordId)
        if entry is None or (level == Level.CET4 and Level.CET4.value not in entry.levels):
            raise ValueError("Selected vocabulary ID is not a retrieved candidate for this level")
        if not valid_observation_ids(selected.observationIds, observed_ids):
            raise ValueError("Vocabulary observation IDs must cite known observations")
        if selected.senseIndex >= len(entry.senses[:10]):
            raise ValueError("senseIndex is outside the supplied dictionary senses")
        sense = entry.senses[selected.senseIndex]
        if selected.meaningZh not in sense or not any("\u4e00" <= char <= "\u9fff" for char in selected.meaningZh):
            raise ValueError("meaningZh must be an exact short Chinese substring from the selected sense")
        if not match_forms(selected.collocation, entry.accepted_forms) or not match_forms(selected.example, entry.accepted_forms):
            raise ValueError("Collocation and example must contain the selected lemma or allowed form")
        vocabulary.append(SceneVocabulary(
            wordId=entry.id, lemma=entry.lemma, partOfSpeech=sense_pos(sense) or entry.partOfSpeech,
            meaningZh=selected.meaningZh, levels=list(entry.levels), observationIds=selected.observationIds,
            collocation=selected.collocation, example=selected.example,
        ))
    return SceneTask(
        id="unbound", level=level, vocabularyVersion=VERSION, title=draft.title, prompt=OVERALL_QUESTION,
        observations=observations, goals=[Goal(id=f"g{i}", hint=OVERALL_QUESTION if i == 1 else goal.hint, reference=goal.reference)
                                         for i, goal in enumerate(draft.goals, start=1)], vocabulary=vocabulary,
    )


async def generate_scene(model: Model, settings: Settings, image: bytes, level: Level,
                         session_id: UUID, request_id: UUID, db_path: Path = DATABASE) -> SceneTask:
    start = time.monotonic()
    # Check availability before spending model tokens.
    await asyncio.to_thread(lookup_words, [], level, VERSION, db_path)
    encoded = base64.b64encode(image).decode("ascii")
    vision = await validated_completion(model, [
        {"role": "system", "content": prompt("vision")},
        {"role": "user", "content": [
            {"type": "text", "text": "Analyze the visible scene for an English expression exercise."},
            {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + encoded}},
        ]},
    ], VisionDraft.model_validate, "vision")
    if not vision.suitable:
        raise ServiceError(ErrorCode.INVALID_IMAGE, "图片中的可观察信息不足，请选择包含清晰场景的照片。")
    observations = [Observation(id=f"o{i}", description=fact) for i, fact in enumerate(vision.observations, start=1)]
    candidates = await asyncio.to_thread(search_vocabulary, vision.queryTerms, level, 30, db_path)
    task = await validated_completion(model, [
        {"role": "system", "content": prompt("task")},
        {"role": "user", "content": json.dumps({
            "level": level.value, "observations": [o.model_dump() for o in observations],
            "candidates": [candidate_payload(word) for word in candidates],
        }, ensure_ascii=False)},
    ], lambda payload: build_scene(payload, observations, candidates, level), "task")
    task = bind_task(task, session_id, settings.api_key)
    log.info("Scene generated session=%s request=%s level=%s version=%s candidateIds=%s selectedIds=%s seconds=%.2f",
             session_id, request_id, level.value, VERSION, [word.id for word in candidates],
             [word.wordId for word in task.vocabulary], time.monotonic() - start)
    return task


def validate_assessment(payload: dict, task: SceneTask, transcript: str, words: dict[str, WordEntry]) -> Assessment:
    result = Assessment.model_validate(payload)
    result.validate_against(task, transcript)
    for goal_result in result.goalResults:
        if goal_result.status == "missing" and goal_result.evidence is not None:
            raise ValueError("Missing goal must have null evidence")
        if goal_result.status != "covered" and not (goal_result.hint or "").strip():
            raise ValueError("Missing or uncertain goal needs a hint")
    for word_result in result.vocabularyResults:
        entry = words[word_result.wordId]
        transcript_matches = match_forms(transcript, entry.accepted_forms)
        evidence_matches = evidence_has_form(transcript, word_result.evidence or "", entry.accepted_forms)
        if word_result.status in {"used", "misused"} and not evidence_matches:
            raise ValueError(f"{word_result.wordId}: used or misused evidence must include an allowed target form")
        if word_result.status == "equivalent" and evidence_matches:
            raise ValueError(f"{word_result.wordId}: equivalent evidence must be an alternative expression")
        if word_result.status == "missing" and (word_result.evidence is not None or transcript_matches):
            raise ValueError(f"{word_result.wordId}: missing requires null evidence and no target form in the transcript")
        if word_result.status != "used" and not (word_result.hint or "").strip():
            raise ValueError(f"{word_result.wordId}: feedback hint is required")
    if not result.retryPrompt.strip() or len(result.retryPrompt) > 500:
        raise ValueError("retryPrompt must be a concise nonempty instruction")
    for suggestion in result.suggestions:
        if not suggestion.revision.strip() or not suggestion.explanation.strip():
            raise ValueError("Language suggestion must provide a revision and explanation")
    return result


async def assessment_context(task: SceneTask, transcript: str, session_id: UUID, settings: Settings,
                             db_path: Path) -> tuple[dict[str, WordEntry], list[dict]]:
    entries = await asyncio.to_thread(lookup_words, [word.wordId for word in task.vocabulary],
                                      task.level, task.vocabularyVersion, db_path)
    if not is_bound_task(task, session_id, settings.api_key):
        raise ServiceError(ErrorCode.INVALID_INPUT, "练习任务已改变或不属于当前会话，请重新生成任务。")
    if set(entries) != {word.wordId for word in task.vocabulary}:
        raise ServiceError(ErrorCode.INVALID_INPUT, "任务词汇与当前词库不匹配，请重新生成任务。")
    word_context = []
    for word in task.vocabulary:
        entry = entries[word.wordId]
        if (word.lemma != entry.lemma or tuple(level.value for level in word.levels) != entry.levels
                or not any(word.meaningZh in sense for sense in entry.senses)):
            raise ServiceError(ErrorCode.INVALID_INPUT, "任务词汇与词库原始数据不一致。")
        word_context.append({**word.model_dump(mode="json"), "allowedForms": entry.accepted_forms,
                             "matchedForms": match_forms(transcript, entry.accepted_forms)})
    return entries, word_context


async def evaluate_answer(model: Model, settings: Settings, request: AssessmentRequest,
                          db_path: Path = DATABASE) -> Assessment:
    start = time.monotonic()
    task, transcript = request.task, request.transcript
    entries, word_context = await assessment_context(task, transcript, request.sessionId, settings, db_path)
    context = {
        "level": task.level.value, "round": request.round, "prompt": task.prompt,
        "observations": [observation.model_dump() for observation in task.observations],
        "goals": [goal.model_dump() for goal in task.goals], "vocabulary": word_context,
        "confirmedTranscript": transcript,
    }
    result = await validated_completion(model, [
        {"role": "system", "content": prompt("assessment")},
        {"role": "user", "content": json.dumps(context, ensure_ascii=False)},
    ], lambda payload: validate_assessment(payload, task, transcript, entries), "assessment")
    log.info("Assessment completed session=%s request=%s round=%s version=%s wordStatuses=%s seconds=%.2f",
             request.sessionId, request.requestId, request.round, task.vocabularyVersion,
             {item.wordId: item.status for item in result.vocabularyResults}, time.monotonic() - start)
    return result


def validate_interview(payload: dict, request: InterviewRequest, words: dict[str, WordEntry]) -> InterviewFeedback:
    result = InterviewFeedback.model_validate(payload)
    if not result.summary.strip() or not result.exampleAnswer.strip():
        raise ValueError("Provide a concise summary and a complete example answer")
    diagnostic = result.diagnostic()
    validate_assessment(diagnostic.model_dump(), request.task, request.transcript, words)
    evidence = [item.evidence for item in [*result.goalResults, *result.vocabularyResults] if item.evidence is not None]
    evidence += [item.original for item in result.suggestions]
    if any(not any(text in answer.transcript for answer in request.answers) for text in evidence):
        raise ValueError("Evidence must be an exact substring of one confirmed answer")
    return result


async def evaluate_interview(model: Model, settings: Settings, request: InterviewRequest,
                             db_path: Path = DATABASE) -> InterviewFeedback:
    start = time.monotonic()
    task = request.task
    entries, word_context = await assessment_context(task, request.transcript, request.sessionId, settings, db_path)
    context = {
        "level": task.level.value,
        "observations": [observation.model_dump() for observation in task.observations],
        "goals": [goal.model_dump() for goal in task.goals],
        "vocabulary": word_context,
        "answers": [answer.model_dump() for answer in request.answers],
    }
    result = await validated_completion(model, [
        {"role": "system", "content": prompt("interview")},
        {"role": "user", "content": json.dumps(context, ensure_ascii=False)},
    ], lambda payload: validate_interview(payload, request, entries), "interview")
    log.info("Interview completed session=%s request=%s version=%s wordStatuses=%s seconds=%.2f",
             request.sessionId, request.requestId, task.vocabularyVersion,
             {item.wordId: item.status for item in result.vocabularyResults}, time.monotonic() - start)
    return result
