#!/usr/bin/env python3
"""enroll_server: the controller's HTTP service, for new routers and for the GUI.

  python3 enroll_server.py [--port 8080] [--optimize-every SECONDS]   (default 60, 0 = off)

For new routers (used by provision.py):
  GET  /relays                which WireGuard interfaces a new router must create (no secrets)
  POST /enroll                register a router: {"token", "name", "keys": {relay: public_key}}

For the GUI (JSON; sample responses are in lab/api-samples/):
  GET    /api/status          live state of every router (cached for a few seconds)
  GET    /api/network         network.yaml (the API password hidden)
  GET    /api/metrics         last measured delays and chosen relays
  POST   /api/apply           start `apply` as a background job -> {"id": ...}
  POST   /api/optimize        start `optimize` as a background job
  GET    /api/jobs            recent jobs (without their logs)
  GET    /api/jobs/ID         one job: state, log lines, result
  GET    /api/invites         unused invite codes
  POST   /api/invites         new invite: {"token": "..."} or {} for a random one
  DELETE /api/invites/TOKEN   withdraw an invite
  DELETE /api/sites/NAME      remove a site from network.yaml, then run optimize (a job)

Everything else under GET is the web UI: static files from client/ (open http://HOST:8080/).

If the environment variable NETCTL_TOKEN is set, /api/* needs the header
"Authorization: Bearer <NETCTL_TOKEN>". /relays and /enroll are protected by the invites.

One lock (ROUTERS) serializes everything that changes routers: jobs and enrollments run one
at a time, so `netctl.py apply/optimize/watch` should not run separately while the server is up.
"""
import argparse
import itertools
import json
import os
import secrets
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

import yaml

import netctl

CFG_PATH = "network.yaml"
ROUTERS = threading.Lock()   # anything that configures routers
CFG = threading.Lock()       # read-modify-write of network.yaml
TOKEN = os.environ.get("NETCTL_TOKEN")
STATUS_TTL = 5               # seconds a /api/status answer is reused
CLIENT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "client")   # the web UI
STATIC_TYPES = {".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8",
                ".css": "text/css; charset=utf-8", ".json": "application/json", ".svg": "image/svg+xml"}


def now():
    return time.strftime("%Y-%m-%d %H:%M:%S")


def load_cfg():
    return netctl.load(CFG_PATH)


def save_cfg(cfg):
    tmp = CFG_PATH + ".tmp"
    with open(tmp, "w") as f:
        yaml.safe_dump(cfg, f, sort_keys=False)
    os.replace(tmp, CFG_PATH)   # readers never see a half-written file
    STATUS["data"] = None       # the next /api/status reflects the change at once


# ---------- background jobs ----------

JOBS = {}
JOB_IDS = itertools.count(1)
KEEP_JOBS = 50


def start_job(kind, fn, hold_lock=True):
    """Run fn in a thread; its netctl output goes into the job's log.

    hold_lock=True: fn() runs holding ROUTERS. Otherwise fn(locked, log) gets a helper
    locked(f) to run parts under the lock, and log(msg) for its own messages.
    """
    job = {"id": next(JOB_IDS), "kind": kind, "state": "queued", "created": now(),
           "started": None, "finished": None, "log": [], "result": None, "error": None}
    JOBS[job["id"]] = job
    for old in sorted(JOBS)[:-KEEP_JOBS]:
        del JOBS[old]

    def log(msg=""):
        print(msg)
        job["log"].extend(str(msg).splitlines() or [""])

    def locked(f):
        with ROUTERS:
            if job["state"] == "queued":
                job["state"], job["started"] = "running", now()
            netctl.OUT = log
            try:
                return f()
            finally:
                netctl.OUT = print

    def run():
        try:
            job["result"] = locked(fn) if hold_lock else fn(locked, log)
            job["state"] = "done"
        except Exception as e:
            job["state"], job["error"] = "failed", str(e)
            log(f"ERROR: {e}")
        job["finished"] = now()
        STATUS["data"] = None   # routes may have changed: don't serve the cached status

    threading.Thread(target=run, daemon=True).start()
    return job


def busy(kinds):
    return any(j["state"] in ("queued", "running") and j["kind"] in kinds for j in JOBS.values())


def job_summary(j):
    return {k: v for k, v in j.items() if k not in ("log", "result")}


# ---------- enrollment ----------

def relay_public_key(api):
    for i in api.path("interface", "wireguard"):
        if i["name"] == "wg0":
            return i["public-key"]
    raise RuntimeError("relay has no wg0 interface")


def enroll(req):
    with ROUTERS, CFG:
        cfg = load_cfg()
        token = req.get("token")
        if token not in cfg["invites"]:
            return 403, {"error": "invalid or already used invite"}
        keys = req.get("keys") or {}
        if set(keys) != set(cfg["relays"]):
            return 400, {"error": f"need one key per relay: {list(cfg['relays'])}"}
        name = req.get("name")
        if not name or name in cfg["sites"]:
            return 400, {"error": f"name missing or already used: {name}"}

        new_id = max((s["id"] for s in cfg["sites"].values()), default=10) + 1
        lan = f"10.10.{new_id - 10}.0/24"
        print(f"[enroll] {name}: id {new_id}, LAN {lan}")

        relays_out = {}
        for r, rc in cfg["relays"].items():
            api, _ = netctl.api_connect(r, [rc["mgmt"]], cfg)
            log = netctl.logger(r)
            tun = f'{rc["net"]}.{new_id}'
            netctl.ensure(api, ("interface", "wireguard", "peers"), {"public-key": keys[r]},
                          {"interface": "wg0", "allowed-address": f"{tun}/32,{lan}"}, log)
            netctl.ensure(api, ("ip", "route"), {"dst-address": lan, "gateway": tun}, {}, log)
            relays_out[r] = {"public": rc["public"], "port": rc["port"], "net": rc["net"],
                             "site_if": rc["site_if"], "site_port": rc["site_port"],
                             "key": relay_public_key(api), "tunnel": f"{tun}/24"}
            api.close()

        cfg["sites"][name] = {"id": new_id, "lan": lan}
        cfg["invites"].remove(token)
        save_cfg(cfg)

    start_job(f"enroll {name}", lambda locked, log: finish(name, locked, log), hold_lock=False)
    return 200, {"name": name, "id": new_id, "lan": lan, "api": cfg["api"], "relays": relays_out}


def finish(name, locked, log):
    """Wait until the new router's tunnel is up, then run optimize for the whole network:
    measure delays including the new site, pick relays for its pairs, apply.

    optimize fails while the new router is still unreachable, so each attempt doubles as the
    reachability check. The lock is taken per attempt, so other enrollments are not blocked.
    """
    for attempt in range(1, 13):
        time.sleep(10)
        try:
            result = locked(lambda: netctl.optimize(load_cfg()))
            log(f"[enroll] {name} is in the network")
            return result
        except Exception as e:
            log(f"[enroll] waiting for {name} (attempt {attempt}/12): {e}")
    raise RuntimeError(f"gave up on {name}: run apply by hand")


# ---------- GUI API ----------

STATUS = {"time": 0, "data": None}
STATUS_LOCK = threading.Lock()


def get_status():
    with STATUS_LOCK:   # concurrent GUI polls share one round of router queries
        if STATUS["data"] is None or time.time() - STATUS["time"] > STATUS_TTL:
            STATUS["data"], STATUS["time"] = netctl.collect_status(load_cfg()), time.time()
        return STATUS["data"]


def public_network():
    cfg = load_cfg()
    cfg["api"] = {**cfg["api"], "password": "***"}
    return cfg


def add_invite(req):
    token = (req.get("token") or f"INVITE-{secrets.token_hex(3).upper()}").strip()
    with CFG:
        cfg = load_cfg()
        if token in cfg["invites"]:
            return 409, {"error": f"invite already exists: {token}"}
        cfg["invites"].append(token)
        save_cfg(cfg)
    return 200, {"token": token}


def remove_invite(token):
    with CFG:
        cfg = load_cfg()
        if token not in cfg["invites"]:
            return 404, {"error": f"no such invite: {token}"}
        cfg["invites"].remove(token)
        save_cfg(cfg)
    return 200, {"removed": token}


def remove_site(name):
    """Forget a site, then run optimize: its peers and routes are removed from every other
    router, and delays and relay choices are recomputed for the sites that remain
    (metrics.json then no longer mentions the removed site).

    The site router itself keeps its configuration (reset it by hand to reuse it).
    """
    with CFG:
        cfg = load_cfg()
        if name not in cfg["sites"]:
            return 404, {"error": f"no such site: {name}"}
        del cfg["sites"][name]
        save_cfg(cfg)
    job = start_job(f"remove {name}", lambda: netctl.optimize(load_cfg()))
    return 202, job_summary(job)


def run_command(kind):
    fn = {"apply": netctl.apply, "optimize": netctl.optimize}[kind]
    job = start_job(kind, lambda: fn(load_cfg()))
    return 202, job_summary(job)


def periodic_optimize(every):
    """Re-measure delays and re-apply every `every` seconds: follows changing delays,
    refreshes P2P endpoints after IP changes and repairs manual drift."""
    while True:
        time.sleep(every)
        if load_cfg()["sites"] and not busy({"apply", "optimize", "optimize (auto)"}):
            start_job("optimize (auto)", lambda: netctl.optimize(load_cfg()))


def route(method, path, body):
    """GUI API dispatch: (method, path) -> (http code, JSON-able data)."""
    parts = [unquote(p) for p in path.strip("/").split("/")][1:]   # drop "api"
    if method == "GET":
        if parts == ["status"]:
            return 200, get_status()
        if parts == ["network"]:
            return 200, public_network()
        if parts == ["metrics"]:
            return 200, netctl.current_metrics(load_cfg())
        if parts == ["invites"]:
            return 200, {"invites": load_cfg()["invites"]}
        if parts == ["jobs"]:
            return 200, {"jobs": [job_summary(j) for j in sorted(JOBS.values(), key=lambda j: -j["id"])]}
        if len(parts) == 2 and parts[0] == "jobs" and parts[1].isdigit() and int(parts[1]) in JOBS:
            return 200, JOBS[int(parts[1])]
    if method == "POST":
        if parts in (["apply"], ["optimize"]):
            return run_command(parts[0])
        if parts == ["invites"]:
            return add_invite(body)
    if method == "DELETE" and len(parts) == 2:
        if parts[0] == "invites":
            return remove_invite(parts[1])
        if parts[0] == "sites":
            return remove_site(parts[1])
    return 404, {"error": f"not found: {method} {path}"}


def static_file(path):
    """URL path -> a file under client/, or None. Never leaves client/."""
    rel = unquote(path).lstrip("/") or "index.html"
    full = os.path.realpath(os.path.join(CLIENT_DIR, rel))
    if not full.startswith(CLIENT_DIR + os.sep) or not os.path.isfile(full):
        return None
    if os.path.splitext(full)[1] not in STATIC_TYPES:
        return None
    return full


class Handler(BaseHTTPRequestHandler):
    def send_static(self, full):
        with open(full, "rb") as f:
            body = f.read()
        self.send_response(200)
        self.send_header("Content-Type", STATIC_TYPES[os.path.splitext(full)[1]])
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        self.wfile.write(body)

    def reply(self, code, data):
        body = json.dumps(data, default=str).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        # the GUI may be served from another port or host (a dev server, a file)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(body)

    def body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(n)) if n else {}

    def handle_api(self, method):
        if TOKEN and self.headers.get("Authorization") != f"Bearer {TOKEN}":
            return self.reply(401, {"error": "missing or wrong Authorization: Bearer token"})
        try:
            code, data = route(method, urlparse(self.path).path, self.body() if method == "POST" else {})
        except Exception as e:
            code, data = 500, {"error": str(e)}
        self.reply(code, data)

    def do_OPTIONS(self):   # CORS preflight
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")
        self.end_headers()

    def do_GET(self):
        if self.path.startswith("/api/"):
            return self.handle_api("GET")
        if self.path == "/relays":
            cfg = load_cfg()
            return self.reply(200, {"relays": {r: {"site_if": rc["site_if"], "site_port": rc["site_port"]}
                                               for r, rc in cfg["relays"].items()}})
        full = static_file(urlparse(self.path).path)   # the web UI (client/)
        if full:
            return self.send_static(full)
        self.reply(404, {"error": "not found"})

    def do_DELETE(self):
        if self.path.startswith("/api/"):
            return self.handle_api("DELETE")
        self.reply(404, {"error": "not found"})

    def do_POST(self):
        if self.path.startswith("/api/"):
            return self.handle_api("POST")
        if self.path != "/enroll":
            return self.reply(404, {"error": "not found"})
        try:
            code, data = enroll(self.body())
        except Exception as e:
            code, data = 500, {"error": str(e)}
        self.reply(code, data)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="netctl controller: enrollment and GUI API")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--optimize-every", type=int, default=60, metavar="SECONDS",
                    help="run optimize periodically (default 60 s, 0 = off); replaces `netctl.py watch`")
    a = ap.parse_args()
    if a.optimize_every:
        threading.Thread(target=periodic_optimize, args=(a.optimize_every,), daemon=True).start()
    print(f"controller listening on :{a.port}" + (" (API token required)" if TOKEN else "")
          + (f", optimize every {a.optimize_every} s" if a.optimize_every else ", periodic optimize off"))
    ThreadingHTTPServer(("0.0.0.0", a.port), Handler).serve_forever()
