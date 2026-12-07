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
