import os
from typing import Literal

import lorem
from fastapi import FastAPI

MODEL_VERSION = os.getenv("MODEL_VERSION", "v1.0")
FAULT_MODE = os.getenv("FAULT_MODE", "none")

app = FastAPI(title="Inference API", version=MODEL_VERSION)

@app.get("/health")
def health() -> dict:
    if FAULT_MODE == "both":
        raise RuntimeError("Health endpoint intentionally failed for lab 06")
    return {"status": "ok"}


def response(size: str) -> dict:
    if FAULT_MODE in {"infer", "both"}:
        raise RuntimeError("Inference intentionally failed for lab 06")
    generators = {
        "sentence": lorem.sentence,
        "paragraph": lorem.paragraph,
        "text": lorem.text,
    }
    return {"model_version": MODEL_VERSION, "result": generators[size]()}


if MODEL_VERSION == "v2.0":
    @app.get("/infer")
    def infer(size: Literal["sentence", "paragraph", "text"] = "sentence") -> dict:
        return response(size)
else:
    @app.get("/infer")
    def infer() -> dict:
        return response("sentence")
