from pathlib import Path
from typing import Annotated, Literal

import joblib
import pandas as pd
from fastapi import FastAPI
from pydantic import BaseModel, Field

from features import encode

MODEL_VERSION = "v3.0"
VARIANT = "titanic-fare"
# This file is generated locally by train.py; never load a user-supplied pickle.
artifact = joblib.load(Path(__file__).with_name("model.pkl"))
app = FastAPI(title="Titanic Fare Inference API", version=MODEL_VERSION)


class Passenger(BaseModel):
    model_config = {"extra": "forbid"}
    Pclass: Literal[1, 2, 3]
    Sex: Literal["female", "male"]
    Age: Annotated[float, Field(ge=0, allow_inf_nan=False)] | None = None
    SibSp: Annotated[int, Field(ge=0)]
    Parch: Annotated[int, Field(ge=0)]


@app.get("/health")
def health() -> dict:
    return {"status": "ok"}


@app.post("/predict")
def predict(passenger: Passenger) -> dict:
    features = encode(pd.DataFrame([passenger.model_dump()]), artifact["age_median"])
    fare = float(artifact["model"].predict(features)[0])
    return {"model_version": MODEL_VERSION, "variant": VARIANT, "fare_estimate": round(fare, 2)}
