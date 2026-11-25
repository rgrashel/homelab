#!/usr/bin/env node
// Transparent front door for dsh.
//
// dsh issues a new auth token on every container start and has no way to pin one,
// so the bare URL 401s until you paste the fresh token. This proxy sits in front:
// it forwards everything to dsh untouched, except a cookie-less request for "/",
// which it answers with a redirect to "/?token=<current>", reading the token from
// dsh web's log file. After that dsh sets its own cookie and this stays out of the way.
const http = require('node:http');
const net = require('node:net');
const fs = require('node:fs');

const LISTEN = Number(process.env.DSH_REDIRECT_PORT || 3081);
const TARGET_HOST = '127.0.0.1';
const TARGET_PORT = Number(process.env.DSH_PORT || 3080);
const LOG = process.env.DSH_LOG || '/tmp/dsh-web.log';  // dsh web's own output (entrypoint.sh tees it here)
const COOKIE_PREFIX = 'dsh-auth-';

function currentToken() {
  return new Promise((resolve) => {
    fs.readFile(LOG, 'utf8', (err, text) => {
      if (err) return resolve(null);
      const matches = text.match(/token=([A-Za-z0-9_-]+)/g);
      resolve(matches ? matches[matches.length - 1].slice(6) : null);
    });
  });
}

const proxy = (req, res) => {
  const upstream = http.request(
    { host: TARGET_HOST, port: TARGET_PORT, path: req.url, method: req.method, headers: req.headers },
    async (up) => {
      // A stale cookie from a previous container gets a 401. Re-authenticate the
      // browser instead of showing dsh's "reopen the URL printed by dsh web".
      const isNavigation = req.method === 'GET' && (req.headers.accept || '').includes('text/html');
      if (up.statusCode === 401 && isNavigation && !(req.url || '').includes('token=')) {
        const token = await currentToken();
        if (token) {
          up.resume();
          res.writeHead(302, { Location: `/?token=${token}`, 'Cache-Control': 'no-store' });
          return res.end();
        }
      }
      res.writeHead(up.statusCode, up.headers);
      up.pipe(res);
    },
  );
  upstream.on('error', (e) => { res.writeHead(502).end(`dsh unreachable: ${e.message}`); });
  req.pipe(upstream);
};

const server = http.createServer(async (req, res) => {
  const path = (req.url || '/').split('?')[0];
  const hasAuthCookie = (req.headers.cookie || '').includes(COOKIE_PREFIX);
  const wantsToken = !hasAuthCookie && path === '/' && !(req.url || '').includes('token=');

  if (wantsToken) {
    const token = await currentToken();
    if (token) {
      res.writeHead(302, { Location: `/?token=${token}`, 'Cache-Control': 'no-store' });
      return res.end();
    }
    // No token found: fall through and let dsh answer for itself.
  }
  proxy(req, res);
});

// WebSockets (the Web UI needs these) are passed straight through.
server.on('upgrade', (req, socket, head) => {
  const upstream = net.connect(TARGET_PORT, TARGET_HOST, () => {
    upstream.write(
      `${req.method} ${req.url} HTTP/1.1\r\n` +
      Object.entries(req.headers).map(([k, v]) => `${k}: ${v}`).join('\r\n') +
      '\r\n\r\n',
    );
    if (head && head.length) upstream.write(head);
    socket.pipe(upstream).pipe(socket);
  });
  upstream.on('error', () => socket.destroy());
  socket.on('error', () => upstream.destroy());
});

server.listen(LISTEN, process.env.DSH_REDIRECT_BIND || '0.0.0.0', () =>
  process.stderr.write(`dsh redirector on http://127.0.0.1:${LISTEN} -> ${TARGET_HOST}:${TARGET_PORT}\n`),
);
