from dataclasses import dataclass, field
from pathlib import Path
import os

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]


@dataclass(frozen=True)
class Settings:
    base_url: str
    model: str
    api_key: str = field(repr=False)
    trust_env: bool = False

    @classmethod
    def load(cls) -> "Settings":
        load_dotenv(ROOT / ".env")
        return cls(
            base_url=os.environ.get("MODEL_BASE_URL", "").rstrip("/"),
            model=os.environ.get("MODEL_NAME", ""),
            api_key=os.environ.get("MODEL_API_KEY", ""),
            trust_env=os.environ.get("MODEL_TRUST_ENV", "false").strip().lower() in {"1", "true", "yes", "on"},
        )

    @property
    def configured(self) -> bool:
        return bool(self.base_url and self.model and self.api_key)
