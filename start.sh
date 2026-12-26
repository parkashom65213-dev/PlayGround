#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PORT="${PORT:-3000}"
[[ "$PORT" =~ ^[0-9]+$ ]] || { echo "PORT must be numeric: $PORT" >&2; exit 1; }
cd "$PROJECT_DIR"

time_cmd() { /usr/bin/time -p "$@"; }
time_cmd mkdir -p "$PROJECT_DIR/dist"
time_cmd cp "$PROJECT_DIR/index.html" "$PROJECT_DIR/dist/index.html"
DEPLOYMENT_FILE="/home/runner/work/_temp/omgithub-web/deployment-output.json"
time_cmd mkdir -p "$(dirname "$DEPLOYMENT_FILE")"
time_cmd node - "$PROJECT_DIR" "$PROJECT_DIR/dist" "$DEPLOYMENT_FILE" <<'NODE'
const fs = require('node:fs')
const path = require('node:path')
const [project, directory, output] = process.argv.slice(2)
fs.writeFileSync(output, JSON.stringify({ project: path.resolve(project), directory: path.resolve(directory) }))
NODE

echo "No external dependencies; serving the built static game on port $PORT."
time_cmd node - "$PORT" "$PROJECT_DIR/dist" <<'NODE'
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const port = Number(process.argv[2])
const root = path.resolve(process.argv[3])
const types = { '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8', '.js': 'application/javascript; charset=utf-8', '.json': 'application/json; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg' }
http.createServer((req, res) => {
  let pathname
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname) } catch { res.writeHead(400).end('Bad request'); return }
  let file = path.resolve(root, '.' + pathname)
  if (file !== root && !file.startsWith(root + path.sep)) { res.writeHead(403).end('Forbidden'); return }
  try { if (fs.statSync(file).isDirectory()) file = path.join(file, 'index.html') } catch {}
  if (!fs.existsSync(file) || !fs.statSync(file).isFile()) file = path.join(root, 'index.html')
  res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' })
  if (req.method === 'HEAD') res.end(); else fs.createReadStream(file).pipe(res)
}).listen(port, '0.0.0.0', () => console.log(`Doctor Strange: Riftbound ready at http://0.0.0.0:${port}`))
NODE
