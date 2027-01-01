"""usage.py against a stand-in proxy: python3 -m unittest discover -s tests"""
import json
import subprocess
import sys
import tempfile
import threading
import unittest
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "usage.py"
NOW = datetime.now(timezone.utc)


def window(kind, left, hours, limit=None, pace=False):
  return {"id": kind, "left": left, "resets_at": (NOW + timedelta(hours=hours)).isoformat(),
          "limit": limit, "keep_pace": pace, "pace_points": 5}


def account(name, *windows, on=True, paused=False, why=""):
  return {"name": name, "on": on, "paused": paused, "next": False, "why": why, "windows": list(windows)}


def usage(*accounts, **more):
  return {"schema": 1, "checked": NOW.isoformat(), "stale": False, "problem": "",
          "providers": [{"id": "claude", "accounts": list(accounts)}], **more}


class Reader(unittest.TestCase):
  def ask(self, answer, code=200, path="", headers=(), limit=(), reply=(200, {"saved": True, "applied": True})):
    body = answer if isinstance(answer, bytes) else json.dumps(answer).encode()
    self.paths = paths = []
    self.posts = posts = []

    class Proxy(BaseHTTPRequestHandler):
      def do_GET(self):
        paths.append(self.path)
        self.send_response(code)
        for name, value in headers:
          self.send_header(name, value)
        self.end_headers()
        try:
          self.wfile.write(body)
        except OSError:
          pass

      def do_POST(self):
        posts.append((self.path, json.loads(self.rfile.read(int(self.headers["Content-Length"])))))
        self.send_response(reply[0])
        if reply[0] == 302:
          self.send_header("Location", "/elsewhere")
        self.end_headers()
        self.wfile.write(json.dumps(reply[1]).encode())

      def log_message(self, *args):
        pass

    server = HTTPServer(("127.0.0.1", 0), Proxy)
    threading.Thread(target=server.serve_forever, args=(0.01,), daemon=True).start()  # stops at once
    self.addCleanup(server.server_close)
    self.addCleanup(server.shutdown)
    return self.run_script(f"http://127.0.0.1:{server.server_port}{path}", *limit)

  def run_script(self, address, *limit):
    with tempfile.TemporaryDirectory() as home:
      done = subprocess.run([sys.executable, "-I", str(SCRIPT), address, *limit], capture_output=True, text=True, timeout=30,
                            env={"HOME": home, "PATH": "/usr/bin:/bin", "http_proxy": "http://127.0.0.1:9"})
      self.assertEqual(done.stderr, "")
      self.assertEqual(list(Path(home).iterdir()), [])  # writes nothing
    return json.loads(done.stdout)

  def test_totals_limits_and_pauses(self):
    out = self.ask(usage(
      account("claude-home", window("five_hour", 40, 2.5, limit=20), window("weekly", 60, 84, pace=True)),
      account("claude-work", window("five_hour", 80, 5), window("weekly", 0, 24)),
      account("claude-off", window("five_hour", 1, 1), on=False)))
    self.assertNotIn("problem", out)
    claude = out["providers"][0]
    self.assertEqual((claude["name"], claude["count"]), ("Claude", 2))
    session, weekly = claude["windows"]
    self.assertEqual((session["title"], session["left"]), ("Session", 20))  # work's week is used up
    self.assertEqual(session["accounts"][1]["note"], "Used up for the week")
    self.assertEqual(session["accounts"][0]["limit"], 20)
    self.assertAlmostEqual(weekly["accounts"][0]["limit"], 45, delta=0.2)   # even pace 50, less 5 points
    self.assertEqual([a["name"] for a in weekly["accounts"]], ["home", "work"])

  def test_paused_accounts_say_why(self):
    rows = self.ask(usage(account("claude-home", window("five_hour", 10, 2, limit=20), paused=True),
                          account("claude-work", window("five_hour", 90, 2), paused=True, why="use only claude-home"))
                    )["providers"][0]["windows"][0]["accounts"]
    self.assertEqual([r["note"] for r in rows], ["Paused: your limit is 20%", "Paused: use only claude-home"])

  def test_a_monthly_plan_is_one_window(self):
    out = self.ask(usage(account("codex-plus", window("five_hour", 30, 600), window("weekly", 30, 600))))
    self.assertEqual([w["title"] for w in out["providers"][0]["windows"]], ["Monthly"])

  def test_a_pasted_page_address_works(self):
    for path in ("/", "/management.html#/plugins", "/v0/resource/plugins/usage-routing/status", "/proxy/v8/management"):
      with self.subTest(path):
        out = self.ask(usage(account("claude-home", window("weekly", 50, 24))), path=path)
        prefix = "/proxy" if path.startswith("/proxy") else ""
        self.assertEqual(self.paths, [prefix + "/v0/resource/plugins/usage-routing/usage.json"])
        self.assertTrue(out["page"].endswith(prefix + "/v0/resource/plugins/usage-routing/status"))

  def test_each_problem_is_named(self):
    self.assertEqual(self.ask({}, code=404)["problem"], "plugin")
    self.assertEqual(self.ask(b"<html>")["problem"], "plugin")
    self.assertEqual(self.ask({"schema": 2, "providers": []})["problem"], "plugin")
    self.assertEqual(self.ask(usage(problem="No status yet"))["problem"], "controller")
    self.assertEqual(self.ask(usage())["problem"], "accounts")
    self.assertEqual(self.ask({}, code=500)["problem"], "unreachable")
    self.assertEqual(self.run_script("127.0.0.1:9")["problem"], "unreachable")
    for bad in ("", "file:///etc/passwd", "http://", "http://user:secret@host", "http://host:port"):
      self.assertEqual(self.run_script(bad), {"problem": "address"})

  def test_which_limits_can_be_dragged(self):
    accounts = (account("claude-home", window("five_hour", 40, 2.5, limit=20), window("weekly", 60, 84, pace=True)),
                account("claude-work", window("five_hour", 80, 5, limit=50), window("weekly", 0, 24)))
    self.assertFalse(self.ask(usage(*accounts))["editable"])
    out = self.ask(usage(*accounts, limits_url="/usage-mcp"))
    self.assertTrue(out["editable"])
    session, weekly = out["providers"][0]["windows"]
    self.assertEqual([(r["account"], r["window"]) for r in session["accounts"]], [("claude-home", "five_hour"), ("", "five_hour")])
    self.assertEqual([r["account"] for r in weekly["accounts"]], ["", "claude-work"])  # keeps to pace: moves by itself
    for elsewhere in ("http://evil.example/x", "//evil.example", "https://127.0.0.1@evil.example", "file:///etc", 5, "/a b"):
      self.assertFalse(self.ask(usage(*accounts, limits_url=elsewhere))["editable"], elsewhere)
    self.assertTrue(self.ask(usage(*accounts, limits_url="http://127.0.0.1:8318"))["editable"])

  def test_below_its_limit_an_account_gains_from_there(self):
    out = self.ask(usage(account("claude-home", window("five_hour", 10, 2, limit=40))))
    self.assertEqual(out["providers"][0]["windows"][0]["gain"], 60)

  def test_a_limit_is_saved(self):
    home = usage(account("claude-home", window("five_hour", 40, 2)), limits_url="/usage-mcp")
    self.assertEqual(self.ask(home, limit=("claude-home", "five_hour", "30")), {"saved": True, "applied": True})
    self.assertEqual(self.posts, [("/usage-mcp/limit", {"account": "claude-home", "window": "five_hour", "percent": 30})])
    self.ask(home, limit=("claude-home", "weekly", "off"))
    self.assertIsNone(self.posts[0][1]["percent"])
    late = self.ask(home, limit=("claude-home", "weekly", "5"), reply=(200, {"saved": True, "applied": False}))
    self.assertEqual(late, {"saved": True, "applied": False})

  def test_a_limit_that_is_not_saved_says_why(self):
    home = usage(account("claude-home", window("five_hour", 40, 2)), limits_url="/usage-mcp")
    limit = ("claude-home", "five_hour", "30")
    self.assertEqual(self.ask({**home, "limits_url": ""}, limit=limit), {"problem": "readonly"})
    self.assertEqual(self.ask({**home, "limits_url": "http://evil.example"}, limit=limit), {"problem": "readonly"})
    self.assertEqual(self.posts, [])
    for reply in ((400, {"error": "x"}), (502, {}), (302, {}), (200, {}), (200, [1])):
      with self.subTest(reply):
        self.assertEqual(self.ask(home, limit=limit, reply=reply), {"problem": "refused"})
        self.assertEqual(len(self.posts), 1)  # no redirect is followed

  def test_hostile_answers_stay_small(self):
    self.assertEqual(self.ask(b"[" * 600_000)["problem"], "plugin")
    self.assertEqual(self.ask(b"[" * 200_000)["problem"], "plugin")
    self.assertEqual(self.ask({}, code=302, headers=[("Location", "http://127.0.0.1:9/")])["problem"], "unreachable")
    self.assertEqual(self.ask(usage("text", 5))["problem"], "plugin")
    many = [account(f"claude-{i}" + "x" * 5000 + "\n\x1b", window("weekly", 50, 24)) for i in range(60)]
    out = self.ask(usage(*many))
    names = [a["name"] for a in out["providers"][0]["windows"][0]["accounts"]]
    self.assertEqual(len(names), 32)
    self.assertTrue(all(len(n) <= 200 and n.isprintable() for n in names))
    odd = self.ask(b'{"schema":1,"providers":[{"id":"claude","accounts":[{"name":"a","on":true,"windows":'
                   b'[{"id":"weekly","left":NaN},{"id":"five_hour","left":1e999},{"id":"weekly","left":500}]}]}]}')
    self.assertEqual(odd["providers"][0]["windows"][0]["left"], 100)


if __name__ == "__main__":
  unittest.main()
