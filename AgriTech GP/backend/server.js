// Node.js API. Forwards JSON to Python. The SVM does not run here.
// Code address for Python is port 5001. Set ML_URL if that port is taken.
const fs = require("fs");
const http = require("http");
const https = require("https");
const path = require("path");

const PORT = Number(process.env.PORT || 3000);
const webRoot = path.join(__dirname, "..", "frontend", "build", "web");
const ML_URL = process.env.ML_URL || "http://127.0.0.1:5001";

function sendJson(res, status, body) {
  const raw = JSON.stringify(body);
  res.writeHead(status, {
    "Content-Type": "application/json",
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "Content-Type",
    "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
  });
  res.end(raw);
}

function forward(req, res) {
  const chunks = [];
  req.on("data", (chunk) => chunks.push(chunk));
  req.on("end", () => {
    const payload = Buffer.concat(chunks);
    const target = new URL("/ml/recommend", ML_URL);
    const outbound = http.request(
      target,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Content-Length": payload.length,
        },
      },
      (upstream) => {
        const parts = [];
        upstream.on("data", (chunk) => parts.push(chunk));
        upstream.on("end", () => {
          res.writeHead(upstream.statusCode || 502, {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": "*",
          });
          res.end(Buffer.concat(parts));
        });
      }
    );
    outbound.on("error", () => {
      sendJson(res, 502, {
        error: "The Python ML service is not running.",
        ml_url: ML_URL,
      });
    });
    outbound.end(payload);
  });
}

// English place name for the screen. Not an SVM input.
function englishPlace(name) {
  const key = String(name).toLowerCase().replace(/[āá]/g, "a").replace(/[īí]/g, "i").replace(/[ūú]/g, "u").replace(/['’]/g, "");
  const known = {
    "at taif": "Taif",
    "al taif": "Taif",
    "taif": "Taif",
    "ar riyadh": "Riyadh",
    riyadh: "Riyadh",
    buraydah: "Buraydah",
    buraidah: "Buraydah",
    jizan: "Jazan",
    jazan: "Jazan",
    abha: "Abha",
    "al ahsa": "Al-Ahsa",
    "al-ahsa": "Al-Ahsa",
  };
  return known[key] || name;
}

function placeLookup(req, res) {
  const url = new URL(req.url, "http://127.0.0.1");
  const lat = Number(url.searchParams.get("lat"));
  const lon = Number(url.searchParams.get("lon"));
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) {
    sendJson(res, 400, { error: "Send lat and lon." });
    return;
  }
  const target = `https://nominatim.openstreetmap.org/reverse?format=jsonv2&accept-language=en&lat=${lat}&lon=${lon}`;
  const call = https.get(
    target,
    { headers: { "User-Agent": "AgriTech-student-project", Accept: "application/json", "Accept-Language": "en" } },
    (upstream) => {
      const parts = [];
      upstream.on("data", (chunk) => parts.push(chunk));
      upstream.on("end", () => {
        try {
          const body = JSON.parse(Buffer.concat(parts).toString("utf8"));
          const address = body.address || {};
          const raw = address.city || address.town || address.village || address.municipality || address.province || address.state || "";
          sendJson(res, 200, { place: englishPlace(raw) });
        } catch (_) {
          sendJson(res, 502, { error: "The place name was not available." });
        }
      });
    }
  );
  call.on("error", () => sendJson(res, 502, { error: "The place name was not available." }));
}

const server = http.createServer((req, res) => {
  if (req.method === "OPTIONS") {
    sendJson(res, 204, {});
    return;
  }
  if (req.method === "GET" && req.url === "/health") {
    sendJson(res, 200, {
      status: "ok",
      service: "agritech-node",
      forwards_to: ML_URL,
    });
    return;
  }
  if (req.method === "POST" && (req.url === "/recommend" || req.url === "/ml/recommend")) {
    forward(req, res);
    return;
  }
  if (req.method === "GET" && (req.url || "").startsWith("/place?")) {
    placeLookup(req, res);
    return;
  }
  if (req.method === "GET") {
    serveWeb(req, res);
    return;
  }
  sendJson(res, 404, { error: "Not found" });
});

const webTypes = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript",
  ".css": "text/css",
  ".png": "image/png",
  ".json": "application/json",
  ".wasm": "application/wasm",
  ".svg": "image/svg+xml",
  ".ico": "image/x-icon",
  ".woff2": "font/woff2",
};

function serveWeb(req, res) {
  const raw = decodeURIComponent((req.url || "/").split("?")[0]);
  const rel = raw === "/" ? "/index.html" : raw;
  const file = path.normalize(path.join(webRoot, rel));
  if (!file.startsWith(webRoot)) {
    sendJson(res, 404, { error: "Not found" });
    return;
  }
  fs.readFile(file, (err, data) => {
    if (err) {
      fs.readFile(path.join(webRoot, "index.html"), (indexErr, index) => {
        if (indexErr) {
          sendJson(res, 404, { error: "The phone version is not built yet." });
          return;
        }
        res.writeHead(200, { "Content-Type": webTypes[".html"] });
        res.end(index);
      });
      return;
    }
    const type = webTypes[path.extname(file)] || "application/octet-stream";
    const headers = {
      "Content-Type": type,
      "Cache-Control": "no-cache",
    };
    if (type.startsWith("text/html")) headers["Clear-Site-Data"] = '"cache"';
    res.writeHead(200, headers);
    res.end(data);
  });
}

server.listen(PORT, "0.0.0.0", () => {
  console.log(`AgriTech Node API on http://127.0.0.1:${PORT}`);
  console.log(`Forwarding recommendations to ${ML_URL}`);
});
