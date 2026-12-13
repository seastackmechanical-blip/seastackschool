// Practice copy of the hidden AI School pages with sample data:  node scripts/preview-school.mjs
// then open http://localhost:3100/?as=student#/school-preview   (as=visitor, student or staff)
import http from "node:http"; import fs from "node:fs"; import path from "node:path"; import { fileURLToPath } from "node:url";
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const types = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".png": "image/png", ".webmanifest": "application/manifest+json", ".vrm": "model/gltf-binary" };
http.createServer((q, r) => {
  const name = decodeURIComponent(new URL(q.url, "http://x").pathname).replace(/^\/+/, "") || "index.html", file = path.join(root, name);
  if (name === "preview-mock.js") { r.writeHead(200, { "content-type": types[".js"] }); return r.end("window.SC_DATA=" + fs.readFileSync(path.join(root, "scripts/preview-data.json"), "utf8") + ";\n" + fs.readFileSync(path.join(root, "scripts/preview-mock.js"), "utf8")); }
  if (!file.startsWith(root) || !types[path.extname(file)] || !fs.existsSync(file)) { r.writeHead(404); return r.end("Not found"); }
  r.writeHead(200, { "content-type": types[path.extname(file)], "cache-control": "no-store" });
  r.end(name === "index.html" ? fs.readFileSync(file, "utf8").replace(/<script src="https:\/\/cdn\.jsdelivr\.net\/npm\/@supabase[^>]*><\/script>/, '<script src="preview-mock.js"></script>') : fs.readFileSync(file));
}).listen(3100, "127.0.0.1", () => console.log("Practice preview on http://localhost:3100/?as=student#/school-preview"));
