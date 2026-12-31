"""A stand-in proxy with made-up accounts, on loopback: demo.py PORT [plugin|controller|slow]

The second argument makes it answer like a proxy with that part missing, or
only after six seconds.
"""
import json
import sys
import time
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer

#            provider, account, session left, resets in h, week left, resets in h, session limit
ACCOUNTS = [("claude", "claude-home", 62, 2.1, 48, 75, None), ("claude", "claude-work", 91, 4.2, 74, 120, 20),
            ("claude", "claude-studio", 35, 1.1, 22, 30, None), ("codex", "codex-plus", 80, 3.3, 57, 96, None)]


def report(missing):
  now = datetime.now(timezone.utc)
  providers = {}
  for provider, name, session, session_h, week, week_h, limit in ACCOUNTS:
    windows = [{"id": kind, "left": left, "resets_at": (now + timedelta(hours=hours)).isoformat(), "limit": cap,
                "keep_pace": False, "pace_points": 5}
               for kind, left, hours, cap in (("five_hour", session, session_h, limit), ("weekly", week, week_h, None))]
    providers.setdefault(provider, []).append({"name": name, "on": True, "paused": False, "next": False, "why": "",
                                               "windows": windows})
  return {"schema": 1, "checked": now.isoformat(), "stale": False, "problem": "No status yet" if missing else "",
          "providers": [] if missing else [{"id": k, "accounts": v} for k, v in providers.items()]}


class Proxy(BaseHTTPRequestHandler):
  missing = sys.argv[2] if len(sys.argv) > 2 else ""

  def do_GET(self):
    if self.missing == "slow":
      time.sleep(6)
    found = self.path.endswith("/usage.json") and self.missing != "plugin"
    self.send_response(200 if found else 404)
    self.end_headers()
    if found:
      self.wfile.write(json.dumps(report(self.missing == "controller")).encode())

  def log_message(self, *args):
    pass


HTTPServer(("127.0.0.1", int(sys.argv[1])), Proxy).serve_forever()
