from fastapi import FastAPI

from app.config import Settings

app = FastAPI(title="SightSpeak model proxy", version="0.1.0")


@app.get("/health")
def health():
    settings = Settings.load()
    return {"status": "ok", "modelConfigured": settings.configured, "mode": "development"}
