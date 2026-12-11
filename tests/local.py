"""Exercise all API stages without requiring Kubernetes."""

import importlib.util
import os
import re
import sys
from pathlib import Path

from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]


def client(directory: str, version: str, fault: str = "none") -> TestClient:
    os.environ.update(MODEL_VERSION=version, FAULT_MODE=fault)
    spec = importlib.util.spec_from_file_location("lab06_test_app", ROOT / directory / "main.py")
    module = importlib.util.module_from_spec(spec)
    sys.path.insert(0, str(ROOT / directory))
    try:
        spec.loader.exec_module(module)
    finally:
        sys.path.pop(0)
    return TestClient(module.app, raise_server_exceptions=False)


with client("app", "v1.0") as api:
    assert api.get("/health").status_code == 200
    result = api.get("/infer").json()
    assert result["model_version"] == "v1.0" and result["result"]
    print("v1.0:", result)

for fault, health_status in [("infer", 200), ("both", 500)]:
    with client("app", "v1.0", fault) as api:
        actual = (api.get("/health").status_code, api.get("/infer").status_code)
        assert actual == (health_status, 500)
        print(f"v1.0/{fault}: /health HTTP {actual[0]}, /infer HTTP {actual[1]}")

with client("app", "v2.0") as api:
    for size in ("sentence", "paragraph", "text"):
        response = api.get("/infer", params={"size": size})
        assert response.status_code == 200
        result = response.json()
        assert result["model_version"] == "v2.0" and result["result"]
        if size == "text":
            assert len(re.split(r"\n\s*\n", result["result"])) > 1 or "\n" in result["result"]
        print(f"v2.0/{size}: {result}")
    assert api.get("/infer", params={"size": "invalid"}).status_code == 422

with client("model", "v3.0") as api:
    assert api.get("/health").status_code == 200
    passenger = {"Pclass": 3, "Sex": "female", "Age": 22, "SibSp": 1, "Parch": 0}
    for age in (22, None):
        response = api.post("/predict", json={**passenger, "Age": age})
        assert response.status_code == 200, response.text
        result = response.json()
        assert result["model_version"] == "v3.0" and result["variant"] == "titanic-fare"
        assert isinstance(result["fare_estimate"], (float, int))
        print(f"v3.0/Age={age}:", result)
    assert api.post("/predict", json={**passenger, "Pclass": 4}).status_code == 422
