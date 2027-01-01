#!/usr/bin/python3 -I
"""Print what is left of each provider's accounts as JSON, for Panel.qml.

  usage.py ADDRESS     ADDRESS is CLIProxyAPI's, such as http://127.0.0.1:8317
  usage.py ADDRESS ACCOUNT five_hour|weekly PERCENT|off
                       sets that account's limit, where Usage routing allows it

Reads usage.json of the proxy's Usage routing plugin (1.28 or newer). That
needs no key and nothing is changed. A limit goes only to the address that
usage.json names for it, and only when that is on the proxy's own host. Claude and Codex accounts signed in on
this machine with `omarchy agent account add` and not in the pool are added
from Omarchy's own collectors.

Everything read is capped in size, count and time, and checked before use.
"""

import json
import math
import os
import re
import signal
import stat
import subprocess
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import urlsplit

RESOURCE = "/v0/resource/plugins/usage-routing"
SPANS = {"Session": timedelta(hours=5), "Weekly": timedelta(days=7), "Monthly": timedelta(days=30)}
TITLES = {"five_hour": "Session", "weekly": "Weekly"}
STATE = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
DEADLINE = 50              # seconds for everything, name lookup included
MAX_BYTES = 512 * 1024     # of one answer
MAX_PROVIDERS, MAX_ACCOUNTS, MAX_TEXT = 8, 32, 200


class Problem(Exception):
  """Why there are no numbers; the text is a code Panel.qml has words for."""


class NoRedirects(urllib.request.HTTPRedirectHandler):
  def redirect_request(self, *args):
    return None


def base(address):
  """http(s)://host[:port][/path] of the proxy. A pasted page address works too."""
  address = address.strip()
  if "://" not in address:
    address = "http://" + address
  try:
    parts = urlsplit(address)
    if parts.scheme not in ("http", "https") or not parts.hostname or parts.username or parts.password:
      raise ValueError
    parts.port  # raises on a bad one
  except ValueError:
    raise Problem("address") from None
  path = re.split(r"/(?:v0/|v8/|management\.html)", parts.path + "/")[0].rstrip("/")
  return f"{parts.scheme}://{parts.netloc}{path}"


def fetch(address):
  opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirects)
  try:
    with opener.open(address + RESOURCE + "/usage.json", timeout=15) as response:
      raw = response.read(MAX_BYTES + 1)
  except urllib.error.HTTPError as exc:
    exc.close()
    raise Problem("plugin" if exc.code == 404 else "unreachable") from None
  except (OSError, ValueError):
    raise Problem("unreachable") from None
  try:
    if len(raw) > MAX_BYTES:
      raise ValueError
    report = json.loads(raw)
    if report["schema"] != 1 or not isinstance(report["providers"], list):
      raise ValueError
  except (ValueError, KeyError, TypeError, RecursionError):
    raise Problem("plugin") from None
  if report.get("problem"):
    raise Problem("controller")
  return report


def limits_address(address, report):
  """Where limits can be set, or "" when they can't be: on the proxy's own host only."""
  named = report.get("limits_url")
  if not isinstance(named, str) or not named or len(named) > MAX_TEXT or not named.isprintable() or " " in named:
    return ""
  proxy = urlsplit(address)
  if named.startswith("/") and not named.startswith("//"):
    return f"{proxy.scheme}://{proxy.netloc}{named}"
  try:
    parts = urlsplit(named)
    parts.port
  except ValueError:
    return ""
  same = parts.scheme in ("http", "https") and parts.hostname == proxy.hostname and "@" not in parts.netloc
  return named if same else ""


def set_limit(address, account, window, value):
  """Saves one limit. Raises the reason it wasn't: readonly, refused or unreachable."""
  percent = None if value == "off" else int(value)
  target = limits_address(address, fetch(address))
  if not target:
    raise Problem("readonly")
  request = urllib.request.Request(target + "/limit", method="POST", headers={"Content-Type": "application/json"},
                                   data=json.dumps({"account": account, "window": window, "percent": percent}).encode())
  opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirects)
  try:
    with opener.open(request, timeout=30) as response:
      answer = json.loads(response.read(MAX_BYTES))
      if answer["saved"] is not True:
        raise ValueError
      return {"saved": True, "applied": answer.get("applied") is True}
  except urllib.error.HTTPError as exc:
    exc.close()
    raise Problem("refused") from None
  except OSError:
    raise Problem("unreachable") from None
  except (ValueError, KeyError, TypeError, RecursionError):
    raise Problem("refused") from None


def text(value):
  """One line of printable text, or ""."""
  return "".join(c for c in value if c.isprintable())[:MAX_TEXT] if isinstance(value, str) else ""


def percent(value):
  """0 to 100, or None."""
  if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
    return None
  return max(0.0, min(100.0, float(value)))


def moment(value):
  try:
    at = datetime.fromisoformat(value) if value else None
    return at.astimezone(timezone.utc) if at and at.tzinfo else None
  except (TypeError, ValueError, OverflowError):
    return None


def pool(report, now):
  providers = {}
  for provider in report["providers"][:MAX_PROVIDERS]:
    name = text(provider.get("id"))
    for account in (provider.get("accounts") or [])[:MAX_ACCOUNTS]:
      if account.get("on") is not True:  # switched off by hand or signed out: not in the total
        continue
      full = text(account.get("name"))
      label = full.removeprefix(name + "-") or full
      windows = {}
      for window in (account.get("windows") or [])[:MAX_PROVIDERS]:
        title, left = TITLES.get(window.get("id")), percent(window.get("left"))
        if title and left is not None:
          windows[title] = (window, left, moment(window.get("resets_at")))
      # A plan with one monthly allowance reports it as both windows.
      weekly = windows.get("Weekly")
      if weekly and weekly[2] and weekly[2] - now > timedelta(days=8):
        windows = {"Monthly": weekly}
      rows = {}
      for title, (window, left, reset) in windows.items():
        rows[title] = row(label, title, left, reset, now)
        limit = rows[title]["fixed"] = percent(window.get("limit"))
        # A limit that keeps to pace moves by itself, so it isn't one to drag.
        if window.get("keep_pace") is not True:
          rows[title].update(account=full, window=window["id"])
        if window.get("keep_pace") is True and rows[title]["pace"] is not None:
          points = percent(window.get("pace_points"))
          limit = max(limit or 0, rows[title]["pace"] - (5 if points is None else points))
        rows[title]["limit"] = limit
      if weekly and weekly[1] < 1 and "Session" in rows:
        rows["Session"].update(left=0, pace=None, reset="", limit=None, fixed=None, account="",
                               note="Used up for the week")
      if account.get("paused") is True and rows:
        below = [r for r in rows.values() if r["limit"] is not None and r["left"] < r["limit"]]
        if below:
          below[0]["note"] = f"Paused: your limit is {below[0]['limit']:.0f}%"
        else:
          next(iter(rows.values()))["note"] = "Paused: " + (text(account.get("why")) or "by Usage routing")
      if rows:
        providers.setdefault(name, []).append((label, rows))
  return providers


def row(name, title, left, reset, now):
  pace = None
  if reset and reset > now:
    pace = round(min(1, (reset - now) / SPANS[title]) * 100, 1)
  return {"name": name, "left": left, "pace": pace, "reset": reset.isoformat() if reset else "", "limit": None,
          "note": "", "fixed": None, "account": "", "window": ""}


def small_file(path):
  """A regular file's bytes through one descriptor, never through a link."""
  fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
  with os.fdopen(fd, "rb") as stream:
    if not stat.S_ISREG(os.fstat(fd).st_mode):
      raise OSError("not a file")
    raw = stream.read(MAX_BYTES + 1)
  if len(raw) > MAX_BYTES:
    raise ValueError("too large")
  return raw


def output(command):
  """At most MAX_BYTES of a command's output. The deadline ends it and its children."""
  child = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, start_new_session=True)
  try:
    raw = child.stdout.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES:
      raise ValueError("too large")
    if child.wait():
      raise ValueError("failed")
    return raw
  finally:
    if child.poll() is None:
      os.killpg(child.pid, signal.SIGKILL)
      child.wait()
    child.stdout.close()


def local_accounts(agent, known, now):
  """Accounts only signed in here. Omarchy keeps a registry once there are two."""
  try:
    if len(json.loads(small_file(STATE / "omarchy/agents/accounts" / f"{agent}.json"))["accounts"]) < 2:
      return []
    # --limits-only answers from its own cache for up to 15 minutes.
    accounts = json.loads(output([f"omarchy-agent-usage-{agent}", "--limits-only"])).get("accounts") or []
    found = []
    for account in accounts[:MAX_ACCOUNTS]:
      # someone@example.com is "example", as the pool names its accounts.
      name = text((account.get("email") or "").partition("@")[2].partition(".")[0] or account.get("label") or account["id"])
      if name in known:
        continue
      rows = {}
      for limit in (account.get("limits") or [])[:MAX_ACCOUNTS]:
        if limit.get("title"):  # a single model's own allowance
          continue
        reset, label = moment(limit.get("resetsAt")), limit["label"].lower()
        title = "Monthly" if "720h" in label or "month" in label else "Weekly" if "week" in label or "168h" in label else "Session"
        used = percent(limit["percent"] * 100)
        if used is None:
          continue
        rows[title] = row(name, title, 100.0 if reset and reset <= now else round(100 - used, 1), reset, now)
        if account.get("stale"):
          rows[title]["note"] = "Not up to date"
      if rows:
        found.append((name, rows))
    return found
  except (OSError, ValueError, KeyError, TypeError, AttributeError, RecursionError):
    return []


def total(title, rows, now):
  """Every account counts the same: the pool doesn't say how large a plan is."""
  count = len(rows)
  # An account without a pace (its window hasn't started, or its week is used
  # up) is neither ahead nor behind.
  pace = sum(r["left"] if r["pace"] is None else r["pace"] for r in rows) / count
  coming = [r for r in rows if r["reset"] and r["left"] < 100 and datetime.fromisoformat(r["reset"]) > now]
  first = min(coming, key=lambda r: r["reset"], default=None)
  # Below its limit an account has nothing to use, so it gains from there.
  gain = 100 - max(first["left"], first["fixed"] or 0) if first else 0
  return {"title": title, "left": sum(r["left"] for r in rows) / count,
          "pace": pace if any(r["pace"] is not None for r in rows) else None,
          "gain": gain / count, "gainAt": first["reset"] if first else "",
          "accounts": rows}


def report(address, now):
  data = fetch(address)
  try:
    providers = pool(data, now)
  except (AttributeError, TypeError, KeyError):
    raise Problem("plugin") from None
  for agent in ("claude", "codex"):
    extra = local_accounts(agent, [name for name, _ in providers.get(agent, [])], now)
    if extra:
      providers.setdefault(agent, []).extend(extra)
  result = []
  for provider, accounts in providers.items():
    windows = [total(t, rows, now) for t in SPANS if (rows := [r[t] for _, r in accounts if t in r])]
    if windows:
      result.append({"id": provider, "name": provider.capitalize(), "count": len(accounts), "windows": windows})
  if not result:
    raise Problem("accounts")
  checked = moment(data.get("checked"))
  return {"checked": checked.isoformat() if checked else now.isoformat(), "stale": data.get("stale") is True,
          "editable": bool(limits_address(address, data)), "providers": result}


def main():
  def late(*_):
    raise Problem("unreachable")
  signal.signal(signal.SIGALRM, late)
  signal.alarm(DEADLINE)
  out = {}
  try:
    address = base(sys.argv[1] if len(sys.argv) > 1 else "")
    if len(sys.argv) == 5:
      out = set_limit(address, *sys.argv[2:])
    else:
      out = {"address": address, "page": address + RESOURCE + "/status"}
      out.update(report(address, datetime.now(timezone.utc)))
  except Problem as exc:
    out["problem"] = str(exc)
  signal.alarm(0)
  print(json.dumps(out))
  return 1 if "problem" in out else 0


if __name__ == "__main__":
  sys.exit(main())
