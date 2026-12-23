"""Local transport check with a fixture credential and the real curl binary."""
from email import policy
from email.parser import BytesParser
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import subprocess
import tempfile
import threading

calls = []
class Upload(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        head = ('Content-Type: ' + self.headers['Content-Type'] + '\r\n\r\n').encode()
        form = BytesParser(policy=policy.default).parsebytes(head + self.rfile.read(int(self.headers['Content-Length'])))
        calls.append((self.path, self.headers.get('Authorization'), [
            (p.get_param('name', header='Content-Disposition'), p.get_filename(), p.get_payload(decode=True))
            for p in form.iter_parts()]))
        self.send_response(200 if len(calls) == 1 else 401)
        self.end_headers()
        self.wfile.write(b'{"uploads":[]}')

with HTTPServer(('127.0.0.1', 0), Upload) as server:
    root = Path(tempfile.mkdtemp(prefix='gc2-upload-test-'))
    (root/'access').write_text('fixture-only\n')
    (root/'link').symlink_to('access')
    files = {'one ;two,3.png': b'\x89PNG\r\n\x00', 'two.yaml': b'key: value\n'}
    for name, data in files.items():
        (root/name).write_bytes(data)
    script = Path(__file__).with_name('gc2-upload').read_text()
    script = script.replace('~lab-lead/handoff/gc2-lead-tools.token', './access')
    script = script.replace('https://gc2.lab.shirelto.com', f'http://127.0.0.1:{server.server_port}')
    assert 'lab.shirelto.com' not in script and '~lab-lead' not in script
    def run(*args):
        result = subprocess.run(['/bin/bash', '-p', '-c', script, 'gc2-upload', *args],
                                cwd=root, capture_output=True, timeout=5)
        assert b'fixture-only' not in result.stdout + result.stderr
        return result
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for args in [[], ['--verbose'], ['access'], ['link'], ['two.yaml', 'missing']]:
        assert run(*args).returncode and not calls
    uploaded = run(*files)
    assert uploaded.returncode == 0 and uploaded.stdout == b'{"uploads":[]}'
    assert calls == [('/mcp/uploads', 'Bearer fixture-only', [('file', k, v) for k, v in files.items()])]
    assert run('two.yaml').returncode == 22 and len(calls) == 2
    server.shutdown()
print('PASS multiple files, exact bytes, credential isolation, invalid inputs and unauthorized response')
