from enum import Enum
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator


class Contract(BaseModel):
    model_config = ConfigDict(extra="forbid")


class Level(str, Enum):
    CET4 = "CET4"
    CET6 = "CET6"


class Observation(Contract):
    id: str
    description: str


class Goal(Contract):
    id: str
    hint: str
    reference: str


class SceneVocabulary(Contract):
    wordId: str
    lemma: str
    partOfSpeech: str
    meaningZh: str
    levels: list[Level] = Field(min_length=1)
    observationIds: list[str] = Field(min_length=1)
    collocation: str
    example: str


class SceneTask(Contract):
    id: str
    level: Level
    vocabularyVersion: str
    title: str
    prompt: str
    observations: list[Observation] = Field(min_length=1)
    goals: list[Goal] = Field(min_length=3, max_length=3)
    vocabulary: list[SceneVocabulary] = Field(max_length=5)

    @model_validator(mode="after")
    def validate_ids_and_levels(self):
        observation_ids = {item.id for item in self.observations}
        if len(observation_ids) != len(self.observations):
            raise ValueError("Duplicate observation ID")
        if len({goal.id for goal in self.goals}) != len(self.goals):
            raise ValueError("Duplicate goal ID")
        if len({word.wordId for word in self.vocabulary}) != len(self.vocabulary):
            raise ValueError("Duplicate word ID")
        for word in self.vocabulary:
            if not set(word.observationIds) <= observation_ids:
                raise ValueError("Unknown observation ID")
            if self.level == Level.CET4 and Level.CET4 not in word.levels:
                raise ValueError("Word exceeds CET-4 scope")
        return self


class GoalResult(Contract):
    goalId: str
    status: Literal["covered", "missing", "uncertain"]
    evidence: str | None
    hint: str | None


class VocabularyResult(Contract):
    wordId: str
    status: Literal["used", "equivalent", "missing", "misused", "uncertain"]
    evidence: str | None
    hint: str | None


class LanguageSuggestion(Contract):
    original: str
    revision: str
    explanation: str


class Assessment(Contract):
    goalResults: list[GoalResult]
    vocabularyResults: list[VocabularyResult]
    suggestions: list[LanguageSuggestion] = Field(max_length=2)
    retryPrompt: str

    def validate_against(self, task: SceneTask, transcript: str) -> None:
        if len(self.goalResults) != len(task.goals) or {r.goalId for r in self.goalResults} != {g.id for g in task.goals}:
            raise ValueError("Goal results do not match task")
        if len(self.vocabularyResults) != len(task.vocabulary) or {r.wordId for r in self.vocabularyResults} != {w.wordId for w in task.vocabulary}:
            raise ValueError("Vocabulary results do not match task")
        for result in [*self.goalResults, *self.vocabularyResults]:
            if result.status in {"covered", "used", "equivalent", "misused"} and not result.evidence:
                raise ValueError("Missing evidence")
            if result.evidence is not None and (not result.evidence or result.evidence not in transcript):
                raise ValueError("Evidence is absent from transcript")
        for suggestion in self.suggestions:
            if not suggestion.original or suggestion.original not in transcript:
                raise ValueError("Suggestion does not reference transcript")


class AssessmentRequest(Contract):
    sessionId: UUID
    requestId: UUID
    task: SceneTask
    round: Literal[1, 2]
    transcript: str = Field(min_length=1, max_length=4000)

    @field_validator("transcript")
    @classmethod
    def verified_text(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("Confirmed transcript must not be blank")
        return value


class InterviewAnswer(Contract):
    questionId: str
    transcript: str = Field(min_length=1, max_length=4000)

    @field_validator("transcript")
    @classmethod
    def nonblank(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("Confirmed answer must not be blank")
        return value


class InterviewRequest(Contract):
    sessionId: UUID
    requestId: UUID
    task: SceneTask
    answers: list[InterviewAnswer] = Field(min_length=3, max_length=3)

    @model_validator(mode="after")
    def ordered_answers(self):
        if [a.questionId for a in self.answers] != [g.id for g in self.task.goals]:
            raise ValueError("Answer each fixed question once, in order")
        return self

    @property
    def transcript(self) -> str:
        return "\n---\n".join(answer.transcript for answer in self.answers)


class InterviewFeedback(Contract):
    goalResults: list[GoalResult]
    vocabularyResults: list[VocabularyResult]
    suggestions: list[LanguageSuggestion] = Field(max_length=2)
    summary: str = Field(min_length=1, max_length=500)
    exampleAnswer: str = Field(min_length=1, max_length=1600)

    def diagnostic(self) -> Assessment:
        return Assessment(goalResults=self.goalResults, vocabularyResults=self.vocabularyResults,
                          suggestions=self.suggestions, retryPrompt=self.summary)


class APIError(Contract):
    code: str
    message: str
    retryable: bool
