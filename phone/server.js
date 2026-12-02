const http = require("http");
const fs = require("fs");
const path = require("path");

const root = __dirname;
const types = {
  ".html": "text/html; charset=utf-8",
  ".webmanifest": "application/manifest+json",
  ".js": "text/javascript; charset=utf-8",
  ".png": "image/png"
};

function readBody(req) {
  return new Promise((resolve, reject) => {
    let body = "";
    req.on("data", (chunk) => {
      body += chunk;
      if (body.length > 4000) reject(new Error("uzun"));
    });
    req.on("end", () => resolve(body));
    req.on("error", reject);
  });
}

async function askFree(question) {
  const response = await fetch("https://text.pollinations.ai/openai", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      model: "openai-fast",
      messages: [
        {
          role: "system",
          content: "Sen Aile Asistanı içindeki kısa Türkçe yardımcısın. Ebeveyne pratik, sade cevap ver. İlaç dozu önerme ve değiştirme. Çocuk adı, okul adı veya sağlık bilgisi isteme. En fazla 8 cümle yaz."
        },
        { role: "user", content: question }
      ]
    })
  });
  const text = await response.text();
  if (!response.ok) {
    const wait = response.headers.get("retry-after");
    const limit = response.status === 402 || response.status === 429;
    throw new Error(limit ? `Ücretsiz sınır doldu. ${wait ? wait + " sn sonra tekrar dene." : "Biraz sonra tekrar dene."}` : "Cevap alınamadı.");
  }
  try {
    const data = JSON.parse(text);
    const answer = data.choices && data.choices[0] && data.choices[0].message && data.choices[0].message.content;
    return String(answer || "Cevap boş geldi.").slice(0, 1200);
  } catch (error) {
    return text.slice(0, 1200);
  }
}

function sendJson(res, status, payload) {
  res.writeHead(status, { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" });
  res.end(JSON.stringify(payload));
}

const dataDir = path.join(root, "data");
const voiceDir = path.join(dataDir, "ses");
const hatFile = path.join(dataDir, "hat.json");

function ensureData() {
  fs.mkdirSync(voiceDir, { recursive: true });
  if (!fs.existsSync(hatFile)) fs.writeFileSync(hatFile, "[]");
}

function readHat() {
  ensureData();
  try { return JSON.parse(fs.readFileSync(hatFile, "utf8")); } catch (error) { return []; }
}

function writeHat(messages) {
  const kept = messages.slice(-80);
  const ids = new Set(kept.filter((item) => item.kind === "ses").map((item) => item.id));
  fs.readdirSync(voiceDir).forEach((name) => {
    const id = name.split(".")[0];
    if (!ids.has(id)) fs.unlinkSync(path.join(voiceDir, name));
  });
  fs.writeFileSync(hatFile, JSON.stringify(kept));
  return kept;
}

function readRaw(req, limit) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on("data", (chunk) => {
      size += chunk.length;
      if (size > limit) {
        reject(new Error("Ses çok uzun. 20 saniyenin altında tut."));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on("end", () => resolve(Buffer.concat(chunks)));
    req.on("error", reject);
  });
}

function voiceExt(type) {
  if (type.includes("mp4") || type.includes("m4a") || type.includes("aac")) return "m4a";
  if (type.includes("mpeg")) return "mp3";
  if (type.includes("wav")) return "wav";
  return "webm";
}

const server = http.createServer(async (req, res) => {
  let urlPath = decodeURIComponent(req.url.split("?")[0]);
  if (req.method === "GET" && urlPath === "/api/hat") {
    return sendJson(res, 200, { messages: readHat() });
  }
  if (req.method === "POST" && urlPath === "/api/hat") {
    try {
      const data = JSON.parse(await readBody(req));
      const text = String(data.text || "").trim().slice(0, 500);
      const from = String(data.from || "").trim().slice(0, 80);
      const name = String(data.name || "Ebeveyn").trim().slice(0, 24);
      if (!text || !from) return sendJson(res, 400, { error: "Mesaj yaz." });
      const messages = readHat();
      messages.push({ id: Date.now().toString(36), from, name, kind: "yazi", text, at: Date.now() });
      writeHat(messages);
      sendJson(res, 200, { ok: true });
    } catch (error) {
      sendJson(res, 400, { error: "Mesaj gitmedi." });
    }
    return;
  }
  if (req.method === "POST" && urlPath === "/api/ses") {
    try {
      const query = new URL(req.url, "http://local").searchParams;
      const from = String(query.get("from") || "").trim().slice(0, 80);
      const name = String(query.get("name") || "Ebeveyn").trim().slice(0, 24);
      const audio = await readRaw(req, 1500000);
      if (!from || audio.length < 800) return sendJson(res, 400, { error: "Ses çok kısa." });
      const id = Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
      const ext = voiceExt(String(req.headers["content-type"] || ""));
      ensureData();
      fs.writeFileSync(path.join(voiceDir, `${id}.${ext}`), audio);
      const messages = readHat();
      messages.push({ id, ext, from, name, kind: "ses", at: Date.now() });
      writeHat(messages);
      sendJson(res, 200, { ok: true, id });
    } catch (error) {
      sendJson(res, 400, { error: error.message || "Ses gitmedi." });
    }
    return;
  }
  if (req.method === "GET" && urlPath.startsWith("/api/ses/")) {
    const id = urlPath.slice("/api/ses/".length).replace(/[^a-z0-9]/gi, "");
    const match = fs.existsSync(voiceDir) && fs.readdirSync(voiceDir).find((name) => name.startsWith(id + "."));
    if (!match) {
      res.writeHead(404);
      res.end("yok");
      return;
    }
    const ext = path.extname(match).slice(1);
    const mime = { webm: "audio/webm", m4a: "audio/mp4", mp3: "audio/mpeg", wav: "audio/wav" }[ext] || "application/octet-stream";
    res.writeHead(200, { "Content-Type": mime, "Cache-Control": "no-store" });
    fs.createReadStream(path.join(voiceDir, match)).pipe(res);
    return;
  }
  if (req.method === "POST" && urlPath === "/api/sor") {
    try {
      const data = JSON.parse(await readBody(req));
      const question = String(data.question || "").trim().slice(0, 800);
      if (question.length < 3) return sendJson(res, 400, { error: "Bir soru yaz." });
      const answer = await askFree(question);
      sendJson(res, 200, { answer });
    } catch (error) {
      sendJson(res, 502, { error: error.message || "Cevap alınamadı." });
    }
    return;
  }
  if (urlPath === "/") urlPath = "/index.html";
  const file = path.join(root, path.normalize(urlPath).replace(/^(\.\.[/\\])+/, ""));
  fs.readFile(file, (error, data) => {
    if (error) {
      res.writeHead(404);
      res.end("yok");
      return;
    }
    res.writeHead(200, {
      "Content-Type": types[path.extname(file)] || "application/octet-stream",
      "Cache-Control": "no-store"
    });
    res.end(data);
  });
});

server.listen(8080, "0.0.0.0");
server.requestTimeout = 60000;
