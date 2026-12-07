"""Build the eight model inputs for one location. Section 4.3.4."""

from __future__ import annotations

from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

import numpy as np
import rasterio
import requests

FEATURE_ORDER = (
    "nitrogen_gkg",
    "phosphorus_ppm",
    "potassium_ppm",
    "ph",
    "soil_moisture_m3m3",
    "temp_c",
    "rh_pct",
    "rain_mm",
)

# Used only when the request does not include a soil-test value.
# These are defaults, not laboratory measurements for the selected field.
REGIONAL_DEFAULTS = (
    ("western_highlands", 20.5, 22.5, 39.5, 42.0, 22.0, 210.0),
    ("southwest_highlands", 17.8, 20.5, 41.5, 44.5, 20.0, 200.0),
    ("southern_coast", 16.0, 17.8, 41.5, 43.5, 16.0, 170.0),
    ("red_sea_coast", 18.0, 29.5, 34.5, 39.8, 16.0, 170.0),
    ("eastern", 22.0, 29.0, 48.0, 55.7, 13.0, 175.0),
    ("central", 22.0, 28.5, 42.0, 48.0, 12.0, 160.0),
    ("northern", 28.5, 32.2, 34.5, 48.0, 14.0, 180.0),
)
REST_OF_SAUDI_ARABIA = (14.0, 180.0)

ROOT = Path(__file__).resolve().parent / "soil_data"
NITROGEN_MAP = ROOT / "saudi_nitrogen_0_5cm.tif"
PH_MAP = ROOT / "saudi_ph_0_5cm.tif"
OPEN_METEO_URL = "https://api.open-meteo.com/v1/forecast"
HOURLY = ("temperature_2m", "relative_humidity_2m", "precipitation", "soil_moisture_0_to_7cm")
HOURLY_UNITS = ("°C", "%", "mm", "m³/m³")


def cg_per_kg_to_g_per_kg(cg_per_kg):
    """SoilGrids nitrogen is stored in cg/kg. 120 cg/kg is 1.2 g/kg."""
    return _number(cg_per_kg, "nitrogen_cgkg") / 100.0


def _number(value, name):
    try:
        number = float(value)
    except (TypeError, ValueError) as exc:
        raise ValueError(f"{name} must be a number") from exc
    if not np.isfinite(number):
        raise ValueError(f"{name} must be a number")
    return number


def _coordinates(req):
    if isinstance(req, dict):
        lat = req.get("lat", req.get("latitude"))
        lon = req.get("lon", req.get("longitude"))
        phosphorus = req.get("phosphorus_ppm")
        potassium = req.get("potassium_ppm")
    else:
        lat = getattr(req, "lat", getattr(req, "latitude", None))
        lon = getattr(req, "lon", getattr(req, "longitude", None))
        phosphorus = getattr(req, "phosphorus_ppm", None)
        potassium = getattr(req, "potassium_ppm", None)
    lat = _number(lat, "latitude")
    lon = _number(lon, "longitude")
    if not (-90 <= lat <= 90 and -180 <= lon <= 180):
        raise ValueError("Invalid coordinates")
    return lat, lon, phosphorus, potassium


def regional_default(lat, lon):
    for name, lat_min, lat_max, lon_min, lon_max, phosphorus, potassium in REGIONAL_DEFAULTS:
        if lat_min <= lat < lat_max and lon_min <= lon < lon_max:
            return name, phosphorus, potassium
    return "rest_of_saudi_arabia", REST_OF_SAUDI_ARABIA[0], REST_OF_SAUDI_ARABIA[1]


def _map_value(path, lat, lon):
    with rasterio.open(path) as src:
        if not (src.bounds.left <= lon <= src.bounds.right and src.bounds.bottom <= lat <= src.bounds.top):
            raise ValueError("Coordinates are outside the Saudi Arabia soil maps")
        grid = src.read(1)
        row, col = src.index(lon, lat)
        nodata = None if src.nodata is None else float(src.nodata)
        pixel_deg = abs(float(src.transform.a))

        def usable(value):
            return np.isfinite(value) and (nodata is None or float(value) != nodata)

        if usable(grid[row, col]):
            return float(grid[row, col])

        # SoilGrids has empty cells in parts of Saudi Arabia. Read the nearest filled cell within 5 km.
        max_pixels = int(np.ceil(5.0 / (pixel_deg * 111.0)))
        r0, r1 = max(0, row - max_pixels), min(grid.shape[0], row + max_pixels + 1)
        c0, c1 = max(0, col - max_pixels), min(grid.shape[1], col + max_pixels + 1)
        window = grid[r0:r1, c0:c1]
        filled = np.isfinite(window) if nodata is None else (window != nodata)
        if not filled.any():
            raise ValueError("No soil map value within 5 km")
        rr, cc = np.where(filled)
        distance_km = np.hypot((rr + r0 - row) * pixel_deg, (cc + c0 - col) * pixel_deg) * 111.0
        nearest = int(np.argmin(distance_km))
        if distance_km[nearest] > 5.0:
            raise ValueError("No soil map value within 5 km")
        return float(window[rr[nearest], cc[nearest]])


def read_soil(lat, lon):
    nitrogen_gkg = cg_per_kg_to_g_per_kg(_map_value(NITROGEN_MAP, lat, lon))
    ph = _map_value(PH_MAP, lat, lon) / 10.0
    return nitrogen_gkg, ph


def fetch_weather(lat, lon):
    try:
        response = requests.get(
            OPEN_METEO_URL,
            params={
                "latitude": lat,
                "longitude": lon,
                "hourly": ",".join(HOURLY),
                "past_days": 7,
                "forecast_days": 0,
                "timezone": "Asia/Riyadh",
            },
            timeout=30,
        )
        response.raise_for_status()
    except requests.RequestException as exc:
        raise ValueError("The weather service did not respond. Check the weather server address.") from exc
    return response.json()


def aggregate_previous_seven_days(data):
    hourly = data["hourly"]
    times = [datetime.fromisoformat(t) for t in hourly["time"]]
    expected_end = datetime.now(ZoneInfo("Asia/Riyadh")).date() - timedelta(days=1)
    if (
        len(times) != 168
        or times[0].hour != 0
        or any(t != times[0] + timedelta(hours=i) for i, t in enumerate(times))
        or times[-1].date() != expected_end
    ):
        raise ValueError("Expected the previous seven complete days")
    if any(data["hourly_units"][key] != unit for key, unit in zip(HOURLY, HOURLY_UNITS)):
        raise ValueError("Unexpected weather units")
    values = [np.asarray(hourly[key], dtype=float) for key in HOURLY]
    if any(v.shape != (168,) or not np.isfinite(v).all() for v in values):
        raise ValueError("Missing weather readings")
    temperature, humidity, precipitation, moisture = values
    daily_rain = precipitation.reshape(7, 24).sum(axis=1).mean()
    return {
        "temp_c": float(temperature.mean()),
        "rh_pct": float(humidity.mean()),
        "rain_mm": float(daily_rain),
        "soil_moisture_m3m3": float(moisture.mean()),
    }


def build_features(req):
    """Return the eight inputs in training order, shape (1, 8), unscaled."""
    lat, lon, phosphorus, potassium = _coordinates(req)
    _region, default_p, default_k = regional_default(lat, lon)
    phosphorus = default_p if phosphorus is None else _number(phosphorus, "phosphorus_ppm")
    potassium = default_k if potassium is None else _number(potassium, "potassium_ppm")
    if min(phosphorus, potassium) < 0:
        raise ValueError("Invalid phosphorus or potassium")
    nitrogen, ph = read_soil(lat, lon)
    weather = aggregate_previous_seven_days(fetch_weather(lat, lon))
    row = [
        nitrogen,
        phosphorus,
        potassium,
        ph,
        weather["soil_moisture_m3m3"],
        weather["temp_c"],
        weather["rh_pct"],
        weather["rain_mm"],
    ]
    return np.asarray([row], dtype=float)
