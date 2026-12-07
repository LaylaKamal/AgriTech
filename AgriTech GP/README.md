# AgriTech

**Crop recommendations from a location, its soil, and the recent weather.**

AgriTech ranks five crops for a point in Saudi Arabia. The phone app sends the coordinates. A Python service builds eight inputs and a saved support-vector machine returns a match score for each crop.

[![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Node.js](https://img.shields.io/badge/Node.js-339933?logo=nodedotjs&logoColor=white)](https://nodejs.org)
[![Python](https://img.shields.io/badge/Python-3776AB?logo=python&logoColor=white)](https://www.python.org)
[![Flask](https://img.shields.io/badge/Flask-000000?logo=flask&logoColor=white)](https://flask.palletsprojects.com)
[![scikit-learn](https://img.shields.io/badge/scikit--learn-F7931E?logo=scikitlearn&logoColor=white)](https://scikit-learn.org)

Taif University · Department of Computer Science · Fall 2026

## Overview

Choosing a crop before planting depends on soil and weather that are hard to read together. AgriTech is a decision-support app for that moment. The user places a pin, or uses the current location, and the app ranks wheat, barley, corn, tomato, and sorghum.

The result is a ranked list with match scores. It supports the planting decision. It does not replace local agricultural advice.

The account, alerts, and saved place name stay on the device. There is no server database and no server login.

## Key features

- OpenStreetMap pin, typed coordinates, or the device location
- Eight model inputs built for that point: nitrogen, phosphorus, potassium, pH, soil moisture, temperature, humidity, and rain
- Nitrogen and pH from local SoilGrids maps; weather from the previous seven days on Open-Meteo
- Optional phosphorus and potassium. A blank field uses a regional estimate, not a laboratory result
- Five crops ranked by SVM probability. The Flutter client always asks for all five
- Crop page with the match score, a stored water-need range, the request temperature, and NPK
- Profile with a local account, six preset places, and on-device notification switches

## Screens

This repository does not include interface screenshots. The running app has six steps:

1. **Home** — start an analysis
2. **Location** — map, current location, optional phosphorus and potassium
3. **Processing** — the screen stays up for at least five seconds while the request runs. That wait is in the interface, not the server time
4. **Results** — the five crops, highest match score first
5. **Crop details** — score, water need, temperature, and NPK
6. **Profile** — local account, farm units, and notification switches

Preset places on the profile screen are Riyadh, Buraydah, Taif, Jazan, Abha, and Al-Ahsa. Each one runs the same pipeline.

## System architecture

```mermaid
flowchart LR
  App["Flutter app"] -->|"POST /recommend"| Node["Node.js API :3000"]
  Node -->|"POST /ml/recommend"| Py["Flask service :5001"]
  Py --> Maps["Local soil maps"]
  Py --> Weather["Open-Meteo"]
  Py --> Model["SVM pipeline"]
  Node -->|"GET /place"| Nominatim["Nominatim"]
```

The place name is a label on the screen. It is not an input to the model.

## Tech stack

| Area | What the project uses |
| --- | --- |
| Frontend | Flutter, Dart. `flutter_map`, `geolocator`, `google_fonts`, `http`, `latlong2`, `shared_preferences` |
| API | Node.js 18+ with the built-in `http` and `https` modules. No npm packages |
| Machine learning service | Python, Flask, flask-cors, scikit-learn, joblib, NumPy, rasterio, requests |
| Model | `Pipeline`: `StandardScaler` + `SVC` (`kernel=rbf`, `C=1`, `gamma=0.01`, `probability=True`) |
| Maps and weather | Local GeoTIFF soil maps. Open-Meteo forecast API for the previous seven days. OpenStreetMap tiles. Nominatim for the English place name |
| Persistence | `SharedPreferences` on the device. No database |

## Project structure

```text
AgriTech/
├── frontend/          Flutter client
│   ├── lib/main.dart  Screens and the request body
│   ├── assets/images/ Logo and crop images
│   ├── web/           Browser build input
│   └── macos/         macOS runner
├── backend/
│   └── server.js      Port 3000. Forwards JSON and serves the web build
└── ml-service/
    ├── app.py         Port 5001. Loads the SVM once
    ├── feature_builder.py
    ├── soil_data/     saudi_nitrogen_0_5cm.tif, saudi_ph_0_5cm.tif
    └── ml/
        ├── predict.py
        └── models/svm_run1_probability.joblib
```

## How it works

1. The location screen sends latitude, longitude, `top_k: 5`, and phosphorus or potassium only when those fields are filled. A place name is sent as a label.
2. Node.js forwards that JSON unchanged to `POST /ml/recommend`.
3. Python reads nitrogen and pH from the local maps at 0–5 cm. Nitrogen is stored in cg/kg and divided by 100. The pH raster is divided by 10. An empty cell uses the nearest filled cell within 5 km.
4. Weather is the previous seven complete days in `Asia/Riyadh`: mean temperature, mean humidity, mean soil moisture at 0–7 cm, and the mean of the seven daily rainfall totals.
5. If phosphorus or potassium is missing, `feature_builder.py` fills the regional default for that coordinate box. Outside those boxes the default is 14.0 ppm phosphorus and 180.0 ppm potassium.
6. The scaled SVM returns a probability for each of the five crops. The match score is that probability times 100, rounded to two decimals. The list is sorted from highest to lowest.
7. The results screen shows that order. The crop page reads the water-need text stored in the app. The model does not write that text.

## Installation

Prerequisites:

- Python 3.11 or newer
- Node.js 18 or newer
- Flutter SDK compatible with Dart `>=3.3.0 <4.0.0`

The service reads environment variables from the shell. There is no `.env` file in this repository.

```bash
cd ml-service
python3 -m pip install -r requirements.txt

cd ../frontend
flutter pub get
```

The Node.js API has no install step.

| Variable | Where | Default |
| --- | --- | --- |
| `ML_PORT` | Python service | `5001` |
| `PORT` | Node.js API | `3000` |
| `ML_URL` | Node.js API | `http://127.0.0.1:5001` |
| `FLASK_DEBUG` | Python service | off. Set to `1` to enable Flask debug |
| `API_BASE` | Flutter, `--dart-define` | browser origin on web, otherwise `http://127.0.0.1:3000` |

## Running the project

Start Python first, then Node.js, then Flutter. Use three terminals from the repository root.

```bash
cd ml-service
python3 app.py
```

```bash
cd backend
node server.js
```

```bash
cd frontend
flutter run -d macos
```

If port 5001 is already taken:

```bash
ML_PORT=5002 python3 app.py
ML_URL=http://127.0.0.1:5002 node server.js
```

For a browser session, build the web client and open `http://127.0.0.1:3000`.

```bash
cd frontend
flutter build web --release
```

`server.js` serves `frontend/build/web`. A browser page calls its own origin, so the page and the API stay on port 3000.

## Usage

On the location screen, leave phosphorus and potassium blank to use the regional estimate, or type a soil-test value. The optional pH warning on that screen does not replace the pH read from the map, and that typed pH is not sent in the request.

A direct request to the Python service:

```bash
curl -s http://127.0.0.1:5001/ml/health
```

```bash
curl -s http://127.0.0.1:5001/ml/recommend \
  -H 'Content-Type: application/json' \
  -d '{"latitude":24.71,"longitude":46.68,"top_k":5,"place":"Riyadh"}'
```

If `top_k` is omitted, the service returns 3 crops. The value is clamped between 1 and 5. The Flutter client sends 5.

## Machine learning

The file loaded at startup is `ml-service/ml/models/svm_run1_probability.joblib`. It was saved with scikit-learn 1.6.1. `svm_run1.joblib` is the same selection without probability estimates, and the service does not load it while the probability file is present.

| Item | Value |
| --- | --- |
| Algorithm | RBF support-vector machine, `C=1`, `gamma=0.01` |
| Classes | barley, corn, sorghum, tomato, wheat |
| Training source | `crops_training.csv` |
| Rows used to fit / held out | 1,600 / 400 |
| Reported result | 66.25% ± 3.61% |

That figure is the Chapter 4 result stored in `model_meta.json`. It is the accuracy on the training table. It is not a measurement on Saudi farms.

`crops_training.csv` is not included in this repository. The service predicts with the saved model and does not train on startup.

`predict.py` also contains helpers for other model files and a score adjustment. `app.py` does not call those paths. A request uses `predict_top_crops(..., "svm")` only.

## API

### Node.js

| Method | Path | Behavior |
| --- | --- | --- |
| `GET` | `/health` | `{ "status": "ok", "service": "agritech-node", "forwards_to": "..." }` |
| `POST` | `/recommend` | Forwards the raw JSON body to Python |
| `POST` | `/ml/recommend` | Same forward |
| `GET` | `/place?lat=&lon=` | English place name from Nominatim |

### Python

| Method | Path | Behavior |
| --- | --- | --- |
| `GET` | `/ml/health` | `{ "status": "ok", "service": "agritech-ml", "model_loaded": true }` |
| `POST` | `/ml/recommend` | Ranked crops |
| `POST` | `/recommend` | Same handler |

Send either `latitude` and `longitude`, or all eight feature names. A location request can also include `phosphorus_ppm`, `potassium_ppm`, `top_k`, and `place`.

A successful location response includes `model`, `inputs.features`, `recommendations`, `latitude`, `longitude`, `place`, and `data_sources`. Each recommendation has `crop`, `match_score`, `water_efficiency_score`, `climate_fit_score`, and `why`. The ranking uses `match_score`.

If the model file is missing, the service returns `500`. A bad body returns `400`. If Python is down, Node.js returns `502`.

## Testing

This repository does not include an automated test suite. Run the three services in the section above and use the app.

## Limitations

- The reported accuracy describes `crops_training.csv`, not farms in Saudi Arabia.
- The training table does not cover the hottest inland summer days or the more alkaline soils typical of the region. Salinity is not an input. Date palm is not one of the five crops.
- A blank phosphorus or potassium value is a regional estimate.
- The account, alerts, quiet hours, and SMS switch are stored on the device. The SMS switch does not send a message.
- The soil maps are files on the machine running Python. They are not a live SoilGrids request.

## Future work

- Retrain on Saudi farm soil tests and harvest records, and add date palm.
- Compare other algorithms with real yields.
- Add Arabic, server accounts, saved history, and offline access.
- Host the services on an always-on server.
- Add irrigation guidance from the crop, soil moisture, and local weather.
- Review recommendations with the Ministry of Environment, Water and Agriculture before practical use.

## Team

College of Computers and Information Technology, Taif University. Supervised by Dr. Mubarakah Alotaibi.

**Team leader:** Layla Marwan Kamal

**Team members:**

- Dhai Abdullah Alotaibi
- Rema Gassan Alzhrani
- Manar Saeed Almalki
- Tayoof Motab Al Aklabi
- Hejran Ahmed Rajhi
- Yasmine Hassan Alshehri
- Atha Saleh Awadallah Alotaibi
- Wed Ayman Alsulaimani
- Mrym Abdullah Alghamdi
