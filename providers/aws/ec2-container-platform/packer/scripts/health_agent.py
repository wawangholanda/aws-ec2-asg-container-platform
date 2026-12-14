#!/usr/bin/env python3
"""Fail-closed active-slot readiness endpoint for EC2 Auto Scaling."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json, os
from pathlib import Path
from urllib.error import URLError, HTTPError
from urllib.request import urlopen

STATE_FILE = Path(os.getenv("ECP_HEALTH_AGENT_STATE_FILE", "/var/lib/ecp-health-agent/active-slot"))
HEALTH_PATH = os.getenv("ECP_HEALTH_AGENT_APP_HEALTH_PATH", "/healthz")
AGENT_PATH = os.getenv("ECP_HEALTH_AGENT_PATH", "/health/ready")
BLUE_PORT = int(os.getenv("ECP_HEALTH_AGENT_BLUE_PORT", "6060"))
GREEN_PORT = int(os.getenv("ECP_HEALTH_AGENT_GREEN_PORT", "6061"))
LISTEN_HOST = os.getenv("ECP_HEALTH_AGENT_LISTEN_HOST", "0.0.0.0")
LISTEN_PORT = int(os.getenv("ECP_HEALTH_AGENT_LISTEN_PORT", "9000"))
TIMEOUT_SECONDS = float(os.getenv("ECP_HEALTH_AGENT_TIMEOUT_SECONDS", "2"))

def readiness():
    try:
        slot = STATE_FILE.read_text(encoding="utf-8").strip().lower()
    except OSError:
        return False, None, "active_slot_unset"
    ports = {"blue": BLUE_PORT, "green": GREEN_PORT}
    if slot not in ports:
        return False, None, "active_slot_invalid"
    try:
        with urlopen(f"http://127.0.0.1:{ports[slot]}{HEALTH_PATH}", timeout=TIMEOUT_SECONDS) as response:
            if response.status == 200:
                return True, slot, "ready"
            return False, slot, "application_not_ready"
    except (HTTPError, URLError, TimeoutError, OSError, ValueError):
        return False, slot, "application_unreachable"

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != AGENT_PATH:
            self.send_response(404); self.end_headers(); return
        healthy, slot, reason = readiness()
        payload = json.dumps({"status": "ok" if healthy else "not_ready", "active_slot": slot, "reason": reason}).encode("utf-8")
        self.send_response(200 if healthy else 503)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers(); self.wfile.write(payload)
    def log_message(self, fmt, *args):
        return

if __name__ == "__main__":
    ThreadingHTTPServer((LISTEN_HOST, LISTEN_PORT), Handler).serve_forever()
