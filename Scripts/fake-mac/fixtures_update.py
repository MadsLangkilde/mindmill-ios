"""Updating MindWheel from the phone, a tracker ask, needs-you sessions with nothing but prose, and a stress method for
the fake Mac. Everything here is invented sample data."""
import os
import sys
import time

import fixtures as F

UPDATE = {"running": os.environ.get("APP_VERSION", "2026.12.10"), "latest": "2026.12.18", "state": "idle", "last": None}
NOTES = ["The phone reconnects quietly after the background", "Build is violet", "Questions always get buttons"]

F.SESSIONS += [
    {"id": "b8", "title": "#4227 Saved addresses", "space": "build", "role": "solo", "scope": "acme-ios", "state": "idle", "busy": False,
     "updated": time.time() - 90, "count": 2, "needsYou": False,
     "trackerAsk": {"workItem": 4227, "title": "Saved addresses", "type": "Product Backlog Item", "event": "start", "current": "New",
                    "suggested": "Active", "column": "New", "suggestedColumn": "Active",
                    "columns": [{"name": "New", "state": "New"}, {"name": "Active", "state": "Active"}, {"name": "In PR", "state": "Active"},
                                {"name": "Resolved", "state": "Resolved"}],
                    "states": [{"name": "New", "category": "Proposed"}, {"name": "Active", "category": "InProgress"},
                                                      {"name": "Resolved", "category": "Resolved"}, {"name": "Removed", "category": "Removed"}],
                    "tags": ["ios"], "scope": "acme-ios", "scopeTitle": "iOS", "tracker": "Azure DevOps",
                    "question": "Implementation started on #4227 “Saved addresses” (Product Backlog Item, New in Azure DevOps). Move it on the board?",
                    "remember": [{"title": "Every time for PBIs in Acme Shop"}, {"title": "Every time for PBIs tagged ios in Acme Shop", "tag": "ios"}]}},
    {"id": "b9", "title": "#4229 Receipt e-mails", "space": "build", "role": "solo", "scope": "acme-web", "state": "waiting", "busy": False,
     "updated": time.time() - 45, "count": 2, "needsYou": True},
    {"id": "p9", "title": "Quarterly goals draft", "space": "plan", "role": "solo", "scope": "acme", "state": "waiting", "busy": False,
     "updated": time.time() - 30, "count": 2, "needsYou": True, "kind": "ideas"},
]
F.CHATS["b8"] = [{"role": "user", "text": "Start on #4227."}, {"role": "assistant", "text": "On it: the branch is ready."}]
F.CHATS["b9"] = [{"role": "user", "text": "Send receipts by e-mail."},
                 {"role": "status", "text": "Waiting for the test suite to finish."}]
F.CHATS["p9"] = [{"role": "user", "text": "Draft the quarterly goals."},
                 {"role": "assistant", "text": "I've drafted four goals from the notes. Should I put them in Goals now?"}]


def _server():
    return sys.modules.get("__main__")


def _restart_into(version):
    def go():
        UPDATE["running"] = version
        UPDATE["state"] = "idle"
        UPDATE["last"] = None
        F.down_until = time.time() + float(os.environ.get("RESTART_SECONDS", "3"))
        for c in list(getattr(_server(), "clients", [])):
            try:
                c.writer.close()
            except Exception:
                pass
        return {}
    return go


def _progress(version, phase, fraction=None, message=""):
    def make():
        d = {"version": version, "phase": phase, "message": message}
        if fraction is not None:
            d["fraction"] = fraction
        UPDATE["state"] = {"downloading": "downloading", "verifying": "installing", "installing": "installing",
                           "restarting": "restarting"}.get(phase, "idle")
        UPDATE["last"] = d
        return d
    return make


def answer(method, p):
    if method == "app.update.check":
        newer = UPDATE["running"] != UPDATE["latest"]
        out = {"running": UPDATE["running"], "available": newer, "canInstall": True, "state": UPDATE["state"],
               "latest": {"version": UPDATE["latest"], "title": "Steadier phones", "notes": NOTES, "beta": False} if newer else None}
        if UPDATE["state"] != "idle" and UPDATE["last"]:
            out["progress"] = UPDATE["last"]
        return out, []
    if method == "app.update.install":
        v = p.get("version") or ""
        if v != UPDATE["latest"]:
            raise F.Failure("bad_params", f"MindWheel {UPDATE['latest']} is the newest version now, not {v}. Check again.")
        if os.environ.get("UPDATE_FAILS"):
            return {"started": True, "version": v}, [(1.0, "app.update.progress", _progress(v, "failed", message="The download's signature didn't match, so nothing was installed."))]
        steps = [(0.3 + i * 0.5, "app.update.progress", _progress(v, "downloading", i / 8, "Downloading…")) for i in range(9)]
        t = 0.3 + 9 * 0.5
        steps += [(t, "app.update.progress", _progress(v, "verifying", message="Checking the signature…")),
                  (t + 0.8, "app.update.progress", _progress(v, "installing", message="Replacing MindWheel…")),
                  (t + 1.6, "app.update.progress", _progress(v, "restarting", message="Restarting MindWheel…")),
                  (t + 2.0, "app.restarting", _restart_into(v))]
        return {"started": True, "version": v}, steps
    if method == "session.tracker":
        s = next((x for x in F.SESSIONS if x["id"] == p.get("id")), None)
        if s is None or "trackerAsk" not in s:
            return {"moved": False}, []
        ask = s.pop("trackerAsk")
        state = None if p.get("leave") or p.get("dismiss") else p.get("state")
        column = None if p.get("leave") or p.get("dismiss") else p.get("column")
        if column:
            line = f"Moved #{ask['workItem']} to the {column} column in Azure DevOps."
        else:
            line = f"Moved #{ask['workItem']} to {state} in Azure DevOps." if state else f"Left #{ask['workItem']} where it is."
        state = state or column
        F.CHATS.setdefault(s["id"], []).append({"role": "status", "text": line})
        s["count"] = len(F.CHATS[s["id"]])
        return {"moved": state is not None, "state": state},  [(0.2, "session.changed", lambda: {"id": s["id"], "count": s["count"], "busy": False, "state": "idle"})]
    if method == "stress.slow":
        return {"_delay": float(p.get("seconds", 40)), "slow": True}, []
    return None, []
