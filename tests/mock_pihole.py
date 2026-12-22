import json, sys, time, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
OPEN = "--open" in sys.argv
PORT = int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 8053
state = {"blocking": True, "until": None, "sids": set()}
class H(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        b = json.dumps(obj).encode()
        self.send_response(code); self.send_header("Content-Type","application/json")
        self.send_header("Content-Length",str(len(b))); self.end_headers(); self.wfile.write(b)
    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(n) or b"{}")
    def _authed(self): return OPEN or self.headers.get("X-FTL-SID") in state["sids"]
    def _blk(self):
        if state["until"] and time.time() >= state["until"]: state.update(blocking=True, until=None)
        t = state["until"] - time.time() if state["until"] else None
        return {"blocking": "enabled" if state["blocking"] else "disabled", "timer": t, "took": 0.0001}
    def do_POST(self):
        if self.path == "/api/auth":
            if self._body().get("password") == "test":
                sid = uuid.uuid4().hex; state["sids"].add(sid)
                return self._send(200, {"session":{"valid":True,"totp":False,"sid":sid,"validity":1800}})
            return self._send(401, {"session":{"valid":False,"totp":False,"sid":None}})
        if not self._authed(): return self._send(401, {"error":{"key":"unauthorized","message":"Unauthorized"}})
        if self.path == "/api/dns/blocking":
            b = self._body(); state["blocking"] = b["blocking"]
            state["until"] = time.time() + b["timer"] if (not b["blocking"] and b.get("timer")) else None
            return self._send(200, self._blk())
        self._send(404, {})
    def do_GET(self):
        if self.path.startswith("/admin/api.php"):
            from urllib.parse import urlparse, parse_qs
            q = parse_qs(urlparse(self.path).query, keep_blank_values=True)
            if q.get("auth", [""])[0] != "tok5": return self._send(200, [])
            if "disable" in q:
                state["blocking"] = False; return self._send(200, {"status": "disabled"})
            if "enable" in q:
                state["blocking"] = True; return self._send(200, {"status": "enabled"})
            st = "enabled" if state["blocking"] else "disabled"
            if "summaryRaw" in q:
                return self._send(200, {"dns_queries_today": 900, "ads_blocked_today": 90,
                    "ads_percentage_today": 10.0, "domains_being_blocked": 5000, "status": st})
            return self._send(200, {"status": st})
        if not self._authed(): return self._send(401, {"error":{"key":"unauthorized","message":"Unauthorized"}})
        if self.path == "/api/dns/blocking": return self._send(200, self._blk())
        if self.path == "/api/padd":
            b = self._blk()
            return self._send(200, {"blocking": b["blocking"], "gravity_size": 181245,
                "queries": {"total": 48213, "blocked": 6120, "percent_blocked": 12.69},
                "%cpu": 0.3, "%mem": 1.5, "sensors": {"cpu_temp": None if OPEN else 47.85, "hot_limit": 60, "unit": "C"}})
        if self.path == "/api/info/sensors":
            return self._send(200, {"sensors": {"list": [
                {"name": "nvme", "path": "hwmon0", "temps": [{"name": "Composite", "value": 38.0}]},
                {"name": "coretemp", "path": "hwmon1", "temps": [{"name": "Package id 0", "value": 52.0}]}],
                "cpu_temp": None, "unit": "C"}})
        if self.path == "/api/network/interfaces":
            return self._send(200, {"interfaces": [
                {"name": "lo", "addresses": [{"address": "127.0.0.1", "family": "inet"}]},
                {"name": "eth0", "addresses": [{"address": "192.168.0.123", "local": "192.168.0.123", "family": "inet"}]},
                {"name": "tailscale0", "addresses": [
                    {"address": "fd7a:115c:a1e0::1", "family": "inet6"},
                    {"address": "100.100.1.2", "local": "100.100.1.2", "family": "inet"}]}]})
        if self.path == "/api/info/system":
            return self._send(200, {"system": {"cpu": {"nprocs": 4, "%cpu": 34.0},
                "memory": {"ram": {"%used": 41.27}}}})
        if self.path == "/api/stats/summary":
            return self._send(200, {"queries":{"total":48213,"blocked":6120,"percent_blocked":12.69},
                                    "gravity":{"domains_being_blocked":181245}})
        self._send(404, {})
    def do_DELETE(self):
        state["sids"].discard(self.headers.get("X-FTL-SID")); self._send(204, {})
    def log_message(self, fmt, *a):
        sys.stdout.write("%s %s\n" % (time.strftime("%H:%M:%S"), fmt % a)); sys.stdout.flush()
ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
