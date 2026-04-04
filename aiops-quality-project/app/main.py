import logging
from contextlib import asynccontextmanager
from pathlib import Path
from typing import List

import joblib
import numpy as np
from alibi_detect.cd import KSDrift
from fastapi import FastAPI
from prometheus_client import Counter, Histogram
from prometheus_fastapi_instrumentator import Instrumentator
from pydantic import BaseModel

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

# Paths — app/main.py is 2 levels deep inside Docker WORKDIR /app
PROJECT_ROOT = Path(__file__).parent.parent
MODEL_PATH = PROJECT_ROOT / "model" / "model.pkl"
REF_DATA_PATH = PROJECT_ROOT / "model" / "reference_data.npy"

DRIFT_WINDOW = 10

# Prometheus custom metrics
drift_counter = Counter(
    "aiops_drift_detected_total",
    "Total number of drift detections",
    ["reason"],
)
prediction_confidence = Histogram(
    "aiops_prediction_confidence",
    "Max probability of each prediction",
    buckets=[0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 0.95, 0.99, 1.0],
)

# Global state
state: dict = {}
request_buffer: List[List[float]] = []


@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info("Loading model from %s", MODEL_PATH)
    state["model"] = joblib.load(MODEL_PATH)

    logger.info("Loading reference data from %s", REF_DATA_PATH)
    reference_data = np.load(REF_DATA_PATH)

    logger.info("Initializing KSDrift detector (p_val=0.05)")
    state["detector"] = KSDrift(reference_data, p_val=0.05)

    logger.info("Startup complete")
    yield
    state.clear()
    request_buffer.clear()
    logger.info("Shutdown complete")


app = FastAPI(title="AIOps Inference Service", lifespan=lifespan)

Instrumentator().instrument(app).expose(app)


class PredictRequest(BaseModel):
    features: List[float]


class PredictResponse(BaseModel):
    prediction: int
    probabilities: List[float]
    drift_detected: bool


@app.post("/predict", response_model=PredictResponse)
def predict(request: PredictRequest):
    global request_buffer

    features = np.array(request.features).reshape(1, -1)
    logger.info("Received prediction request: features=%s", request.features)

    model = state["model"]
    proba = model.predict_proba(features)[0].tolist()
    prediction = int(np.argmax(proba))
    max_conf = float(max(proba))

    prediction_confidence.observe(max_conf)

    # Drift detection via buffer
    request_buffer.append(request.features)
    drift_detected = False

    if len(request_buffer) >= DRIFT_WINDOW:
        batch = np.array(request_buffer)
        detector = state["detector"]
        result = detector.predict(batch)
        is_drift = bool(result["data"]["is_drift"])

        if is_drift:
            drift_detected = True
            logger.warning(
                "DRIFT DETECTED in batch of %d samples! result=%s",
                len(request_buffer),
                result["data"],
            )
            drift_counter.labels(reason="ks_drift").inc()
        else:
            logger.info("No drift detected in batch of %d samples", len(request_buffer))

        request_buffer.clear()

    logger.info(
        "Prediction: class=%d, proba=%s, drift_detected=%s",
        prediction,
        proba,
        drift_detected,
    )

    return PredictResponse(
        prediction=prediction,
        probabilities=proba,
        drift_detected=drift_detected,
    )


@app.get("/health")
def health():
    return {"status": "ok"}
