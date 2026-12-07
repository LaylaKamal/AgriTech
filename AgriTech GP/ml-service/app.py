# Loads svm_run1_probability.joblib once and builds the eight inputs.
# Default port is 5001. Set ML_PORT to use another port.
# A sent place name is returned as a label. It is not an SVM input.

from __future__ import annotations

import os
import sys
from pathlib import Path
from typing import Any, Optional

from flask import Flask, jsonify, request
from flask_cors import CORS

ROOT = Path(__file__).resolve().parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from feature_builder import FEATURE_ORDER as BUILDER_FEATURES
from feature_builder import build_features
from ml.predict import load_model, predict_top_crops

FEATURE_ORDER = list(BUILDER_FEATURES)

app = Flask(__name__)
CORS(app)

try:
    SELECTED_SVM = load_model("svm")
except FileNotFoundError:
    SELECTED_SVM = None


def _eight_features(body: dict[str, Any]) -> Optional[dict[str, float]]:
    if not all(key in body for key in FEATURE_ORDER):
        return None
    return {key: float(body[key]) for key in FEATURE_ORDER}


@app.get("/ml/health")
def health():
    return jsonify(
        {
            "status": "ok",
            "service": "agritech-ml",
            "model_loaded": SELECTED_SVM is not None,
        }
    )


@app.post("/recommend")
@app.post("/ml/recommend")
def recommend():
    body = request.get_json(silent=True) or {}
    top_k = int(body.get("top_k") or 3)
    top_k = max(1, min(top_k, 5))
    if SELECTED_SVM is None:
        return jsonify({"error": "svm_run1_probability.joblib is not loaded."}), 500

    lat = lon = None
    try:
        features = _eight_features(body)
        if features is None:
            lat = float(body.get("latitude", body.get("lat")))
            lon = float(body.get("longitude", body.get("lon")))

            class _Location:
                pass

            location = _Location()
            location.lat = lat
            location.lon = lon
            location.phosphorus_ppm = body.get("phosphorus_ppm")
            location.potassium_ppm = body.get("potassium_ppm")
            row = build_features(location)[0]
            features = {name: float(value) for name, value in zip(BUILDER_FEATURES, row)}
    except (TypeError, ValueError) as exc:
        return jsonify(
            {
                "error": str(exc) or "Send latitude and longitude, or the eight model inputs.",
                "required": ["latitude", "longitude"],
                "or": FEATURE_ORDER,
            }
        ), 400

    ranked = predict_top_crops(features, "svm", top_k=top_k)
    payload: dict[str, Any] = {
        "model": "svm",
        "inputs": {"features": features},
        "recommendations": ranked,
    }
    if lat is not None and lon is not None:
        payload["latitude"] = lat
        payload["longitude"] = lon
        payload["place"] = body.get("place") or body.get("city") or ""
        payload["data_sources"] = ["open-meteo", "soilgrids"]
    return jsonify(payload)


if __name__ == "__main__":
    port = int(os.environ.get("ML_PORT", "5001"))
    app.run(host="0.0.0.0", port=port, debug=os.environ.get("FLASK_DEBUG") == "1")
