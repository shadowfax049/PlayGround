#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_DIR="$PROJECT_DIR/dist"
PORT="${PORT:-3000}"
export PROJECT_DIR OUTPUT_DIR PORT

run_timed() {
  /usr/bin/time -p "$@"
}

cd "$PROJECT_DIR"

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ ! -d "$PROJECT_DIR/node_modules" ]]; then
    if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
      run_timed npm ci --no-audit --no-fund
    else
      run_timed npm install --no-audit --no-fund
    fi
  fi
  run_timed npm run build
  if [[ ! -f "$OUTPUT_DIR/index.html" ]]; then
    echo "Build completed, but $OUTPUT_DIR/index.html was not produced." >&2
    exit 1
  fi
elif [[ -f "$PROJECT_DIR/index.html" ]]; then
  run_timed node --input-type=module -e 'import {mkdirSync,copyFileSync} from "node:fs"; mkdirSync(process.env.OUTPUT_DIR,{recursive:true}); copyFileSync(`${process.env.PROJECT_DIR}/index.html`,`${process.env.OUTPUT_DIR}/index.html`)'
else
  # Keep a fresh checkout previewable when no application entrypoint was supplied.
  run_timed node --input-type=module <<'NODE'
import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
const out = process.env.OUTPUT_DIR
mkdirSync(out, { recursive: true })
writeFileSync(join(out, 'index.html'), `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#10131c"><title>Project Preview</title><style>
:root{color-scheme:dark;font-family:Inter,ui-sans-serif,system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#10131c;color:#f5f2eb}*{box-sizing:border-box}body{margin:0;min-height:100vh;display:grid;place-items:center;background:radial-gradient(ellipse at 50% 0%,#34334b 0,transparent 58%),#10131c;padding:24px}.card{width:min(720px,100%);padding:clamp(28px,7vw,64px);border:1px solid #ffffff24;border-radius:28px;background:#191c28eF;box-shadow:0 32px 100px #0008}.eyebrow{color:#d994a9;text-transform:uppercase;letter-spacing:.2em;font-size:.75rem;font-weight:700}h1{font-size:clamp(2rem,7vw,4.5rem);line-height:1.04;margin:18px 0}p{color:#c6c3ce;font-size:1.05rem;line-height:1.7;max-width:58ch}.status{display:inline-flex;align-items:center;gap:10px;margin-top:22px;padding:10px 14px;border:1px solid #ffffff20;border-radius:999px;color:#d9d7df;font-size:.85rem}.dot{width:8px;height:8px;border-radius:50%;background:#82d8ac;box-shadow:0 0 14px #82d8ac}</style></head>
<body><main class="card"><div class="eyebrow">Local preview</div><h1>Project is ready to serve.</h1><p>The startup and static hosting pipeline is running. Add an <code>index.html</code> or a package build that outputs <code>dist/index.html</code> to replace this setup fallback.</p><div class="status"><span class="dot"></span>Preview server online</div></main></body></html>`)
NODE
fi

run_timed node --input-type=module <<'NODE'
import { mkdirSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
const project = resolve(process.env.PROJECT_DIR)
const directory = resolve(process.env.OUTPUT_DIR)
if (!directory.startsWith(project + '/') || directory === project) throw new Error('Built output must be inside the project directory.')
const metadataDir = '/home/runner/work/_temp/omgithub-web'
mkdirSync(metadataDir, { recursive: true })
writeFileSync(`${metadataDir}/deployment-output.json`, JSON.stringify({ project, directory }))
NODE

# The server intentionally remains in the foreground for the controller-owned tmux session.
run_timed node --input-type=module - "$OUTPUT_DIR" <<'NODE'
import { createServer } from 'node:http'
import { readFile, stat } from 'node:fs/promises'
import { extname, resolve, sep } from 'node:path'
const root = resolve(process.argv[2])
const port = Number(process.env.PORT || 3000)
const types = {'.html':'text/html; charset=utf-8','.css':'text/css; charset=utf-8','.js':'text/javascript; charset=utf-8','.json':'application/json; charset=utf-8','.svg':'image/svg+xml','.png':'image/png','.jpg':'image/jpeg','.webp':'image/webp','.ico':'image/x-icon'}
const server = createServer(async (req, res) => {
  try {
    const pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname)
    let target = resolve(root, `.${pathname}`)
    if (target !== root && !target.startsWith(root + sep)) { res.writeHead(403); res.end('Forbidden'); return }
    try { if ((await stat(target)).isDirectory()) target = resolve(target, 'index.html') }
    catch { if (!extname(target)) target = resolve(root, 'index.html') }
    const body = await readFile(target)
    res.writeHead(200, {'Content-Type':types[extname(target)] || 'application/octet-stream','Cache-Control':'no-cache'})
    res.end(body)
  } catch { res.writeHead(404, {'Content-Type':'text/plain; charset=utf-8'}); res.end('Not found') }
})
server.listen(port, '0.0.0.0', () => console.log(`Serving ${root} on port ${port}`))
NODE
