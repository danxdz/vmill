"""Loopback-only read-only drawing worker. Accepts STEP bytes, never file paths."""
import argparse
import base64
import binascii
import json
import os
import tempfile
import threading
import hashlib
from collections import OrderedDict
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

VERSION = 'tsm-drawing/2'
MAX_BODY = 48*1024*1024
gate = threading.Lock()
views = OrderedDict()
view_bytes = 0


class Server(ThreadingHTTPServer):
    # Windows lets two processes share one port when SO_REUSEADDR is set. A
    # second engine started while the first is busy must stop, not share it.
    allow_reuse_address = os.name != 'nt'
    daemon_threads = True


class Handler(BaseHTTPRequestHandler):
    def allowed(self):
        return (self.headers.get('Host') == f'127.0.0.1:{self.server.server_port}' and
                self.headers.get('Origin', 'null') == 'null')

    def reply(self, status, value):
        raw = json.dumps(value, allow_nan=False, separators=(',', ':')).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(raw)))
        self.send_header('Access-Control-Allow-Origin', 'null')
        self.send_header('Access-Control-Allow-Private-Network', 'true')
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(raw)

    def do_OPTIONS(self):
        if not self.allowed():
            return self.reply(403, {'error': 'Local file origin required'})
        self.send_response(204)
        self.send_header('Access-Control-Allow-Origin', 'null')
        self.send_header('Access-Control-Allow-Methods', 'POST, GET, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type, X-TSM-Drawing')
        self.send_header('Access-Control-Allow-Private-Network', 'true')
        self.end_headers()

    def do_GET(self):
        self.reply(200 if self.allowed() and self.path == '/health' else 403,
                   {'engine': VERSION, 'busy': gate.locked(), 'cached_views': len(views)})

    def do_POST(self):
        if not self.allowed() or self.path != '/view' or self.headers.get('X-TSM-Drawing') != '1':
            return self.reply(403, {'error': 'Drawing request required'})
        try:
            length = int(self.headers.get('Content-Length', '0'))
            if not 0 < length <= MAX_BODY:
                return self.reply(413, {'error': 'STEP request exceeds 48 MB'})
            if not gate.acquire(blocking=False):
                return self.reply(409, {'error': 'Un calcul CAO est déjà en cours.'})
            try:
                body = json.loads(self.rfile.read(length))
                if set(body)-{'step', 'axis', 'kind', 'position_mm', 'positive', 'hidden', 'context'}:
                    raise ValueError('Unknown drawing option')
                step = base64.b64decode(body.pop('step'), validate=True)
                if not step.lstrip().startswith(b'ISO-10303-21;'):
                    raise ValueError('STEP exchange header absent')
                key = hashlib.sha256(step).hexdigest()+'|'+json.dumps(body, sort_keys=True, allow_nan=False)
                if key in views:
                    views.move_to_end(key)
                    return self.reply(200, views[key][0])
                from draft_views import draft
                result = draft(step, **body)
                global view_bytes
                size = len(json.dumps(result))
                if size <= 8*1024*1024:
                    views[key] = (result, size)
                    view_bytes += size
                    while len(views) > 24 or view_bytes > 32*1024*1024:
                        _, (_, old_size) = views.popitem(last=False)
                        view_bytes -= old_size
                self.reply(200, result)
            finally:
                gate.release()
        except (ValueError, KeyError, TypeError, binascii.Error) as error:
            self.reply(422, {'error': str(error)})
        except Exception as error:
            self.reply(422, {'error': 'Calcul CAO : '+str(error)[:300]})

    def log_message(self, *_):
        pass


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--port', type=int, default=8766)
    args = parser.parse_args()
    server = Server(('127.0.0.1', args.port), Handler)
    server.serve_forever()
