"""Server HTTP buatan yang sengaja membalas lambat, untuk uji TS-05 dan TS-06.

Setiap permintaan dibaca utuh, ditahan DELAY detik, lalu dibalas 503.
Server berhenti sendiri setelah UMUR detik. Log: blackbox_results/server_lambat_log.txt
"""
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PORT = 8765
DELAY = 35
UMUR = int(sys.argv[1]) if len(sys.argv) > 1 else 900
LOG = Path(__file__).resolve().parent.parent / "blackbox_results" / "server_lambat_log.txt"
lock = threading.Lock()


def tulis(baris):
    with lock, LOG.open("a", encoding="utf-8") as f:
        f.write(time.strftime("%H:%M:%S ") + baris + "\n")


class Lambat(BaseHTTPRequestHandler):
    def _tangani(self):
        panjang = int(self.headers.get("Content-Length") or 0)
        if panjang:
            self.rfile.read(panjang)
        tulis(f"MASUK {self.command} {self.path} ({panjang} byte)")
        time.sleep(DELAY)
        try:
            self.send_response(503)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(b'{"detail": "server lambat buatan"}')
            tulis(f"BALAS {self.command} {self.path} setelah {DELAY} detik")
        except OSError:
            tulis(f"PUTUS {self.command} {self.path}, klien sudah menutup koneksi")

    do_GET = _tangani
    do_POST = _tangani

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    LOG.parent.mkdir(exist_ok=True)
    LOG.write_text("", encoding="utf-8")
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Lambat)
    server.daemon_threads = True
    threading.Timer(UMUR, server.shutdown).start()
    tulis(f"Server lambat aktif di port {PORT}, jeda {DELAY} detik, umur {UMUR} detik")
    server.serve_forever()
    tulis("Server lambat berhenti")
