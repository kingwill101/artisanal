// Minimal static file server for local verification of the web demo.
//
// Serves `.wasm` as application/wasm and `.mjs` as text/javascript so
// `WebAssembly.compileStreaming` and ES module imports work.
//
// Usage: node tool/serve.mjs [dir=build/web] [port=8080]
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const exampleDir = path.resolve(fileURLToPath(new URL('..', import.meta.url)));
const root = path.resolve(exampleDir, process.argv[2] ?? 'build/web');
const port = Number(process.argv[3] ?? 8080);

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm',
  '.map': 'application/json',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
};

const server = http.createServer((req, res) => {
  const urlPath = decodeURIComponent(new URL(req.url ?? '/', 'http://localhost').pathname);
  const requested = urlPath === '/' ? '/index.html' : urlPath;
  const file = path.resolve(root, '.' + requested);
  if (file !== root && !file.startsWith(root + path.sep)) {
    res.writeHead(403);
    res.end('Forbidden');
    return;
  }
  fs.readFile(file, (error, data) => {
    if (error) {
      res.writeHead(404, {'Content-Type': 'text/plain; charset=utf-8'});
      res.end('Not found: ' + requested);
      return;
    }
    res.writeHead(200, {
      'Content-Type': MIME[path.extname(file)] ?? 'application/octet-stream',
      'Cache-Control': 'no-store',
    });
    res.end(data);
  });
});

server.listen(port, '127.0.0.1', () => {
  console.log(`Serving ${root}\nhttp://127.0.0.1:${port}/`);
});
