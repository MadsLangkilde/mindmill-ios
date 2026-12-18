"""`stats.summary` for the Statistics tile, and livelier sample data for Home's tiles (more builds, working sessions with
their steps, a pull request with changes asked for, work items in more states). All invented."""
import datetime
import random
import time

import fixtures as F
import fixtures_test as T
import fixtures_work as W

_METRICS = ["sessions", "messages", "questionsAnswered", "factoryDone", "prsMerged", "buildsOk", "buildsFailed"]


def _day(i, days):
    return (datetime.date.today() - datetime.timedelta(days=days - 1 - i)).isoformat()


def _summary(days):
    rnd = random.Random(42)
    out = []
    for i in range(days):
        weekday = (datetime.date.today() - datetime.timedelta(days=days - 1 - i)).weekday()
        quiet = weekday >= 5
        s = rnd.randint(0, 2) if quiet else rnd.randint(2, 9)
        out.append({"date": _day(i, days), "sessions": s, "messages": s * rnd.randint(4, 11),
                    "questionsAnswered": rnd.randint(0, s + 1), "factoryDone": 0 if quiet else rnd.randint(0, 4),
                    "prsMerged": 0 if quiet else rnd.randint(0, 2), "buildsOk": rnd.randint(0, 3) if not quiet else 0,
                    "buildsFailed": rnd.randint(0, 1)})
    totals = {m: sum(d[m] for d in out) for m in _METRICS}
    return {"days": out, "totals": totals, "generated": time.time()}


def answer(method, p):
    if method == "stats.summary":
        days = max(1, min(int(p.get("days") or 14), 90))
        return _summary(days), []
    return None


def _enrich():
    now = time.time()
    def build(i, target, kind, title, state, days, **more):
        d = {"id": f"h{i}", "scope": "acme", "target": target, "kind": kind, "title": title, "state": state, "number": 20 + i,
             "created": now - days * 86400, "hasLog": True}
        if target != "web":
            d["platform"] = "ios"
        d.update(more)
        return d
    extra = [
        build(9, "testflight", "testflight", "Acme iOS 1.5 (TestFlight)", "building", 0.003, step="Archiving the app"),
        build(8, "ios", "url", "Acme iOS (ad hoc)", "installed", 0.2, versionName="1.5.0", versionCode="61"),
        build(7, "web", "preview", "Acme web preview", "sent", 0.6),
        build(6, "ios", "url", "Acme iOS (ad hoc)", "failed", 1, message="CheckoutView.swift:88: Cannot find 'ApplePayButton' in scope"),
        build(5, "ios", "url", "Acme iOS (ad hoc)", "installed", 2, versionName="1.4.2", versionCode="58"),
        build(4, "ios", "url", "Acme iOS (ad hoc)", "installed", 3, versionName="1.4.1", versionCode="57"),
        build(3, "web", "preview", "Acme web preview", "failed", 4, message="npm run build stopped: 1 error."),
        build(2, "ios", "url", "Acme iOS (ad hoc)", "installed", 5, versionName="1.4.0", versionCode="55"),
        build(1, "ios", "url", "Acme iOS (ad hoc)", "installed", 6, versionName="1.3.2", versionCode="52"),
    ]
    T.DELIVERIES.extend(extra)
    for s in F.SESSIONS:
        if s["id"] == "b2":
            s["progress"] = {"steps": ["Read the code", "Write the payment sheet", "Write the tests", "Open a pull request"],
                             "current": 1, "now": "Writing PaySheet.swift", "next": "Write the tests", "done": False}
    F.SESSIONS.append({"id": "b4", "title": "#4150 Order history filters", "space": "build", "role": "solo", "scope": "acme-web",
                       "state": "working", "busy": True, "updated": now - 1500, "count": 14,
                       "progress": {"steps": ["Plan", "Build the filters", "Run the tests", "Open a pull request"], "current": 2,
                                    "now": "Running the test suite", "done": False}})
    F.SESSIONS.append({"id": "b5", "title": "Night shift: #4220 Receipt emails", "space": "build", "role": "solo", "scope": "acme-web",
                       "state": "blocked", "busy": False, "updated": now - 2400, "count": 9, "needsYou": True})
    for f in W.FACTORIES:
        if f["id"] == "f1":
            f["lanes"] = {"upNext": 4, "working": 2, "needsYou": 1, "review": 2, "done": 6}
    W.PRS.append({"id": 818, "title": "Receipt emails in Danish", "repo": "shop-web", "repo_id": "r2", "scope": "acme-web",
                  "url": "https://example.com/pr/818", "draft": False, "author": "You", "source": "feature/4220-receipts", "target": "main",
                  "merge_status": "succeeded", "auto_complete": False,
                  "reviewers": [{"name": "Kim Holm", "vote": -5, "required": True, "vote_name": "waiting for author"}],
                  "work_items": [4220], "open_threads": 1, "threads_total": 1,
                  "policies": [{"name": "CI", "kind": "Build", "status": "queued", "blocking": True, "expired": False}],
                  "blockers": ["Waiting for author"], "strategies": ["squash"], "keep_branch": False, "description": "", "threads": []})
    F.ITEMS.extend([
        {"id": 4220, "type": "PBI", "title": "Receipt emails in Danish", "state": "Committed", "sprint": "Acme\\Sprint 48", "assignee": "You",
         "mine": True, "url": "https://example.com/4220", "tags": ["web"]},
        {"id": 4231, "type": "Task", "title": "Translate the receipt template", "state": "Done", "sprint": "Acme\\Sprint 48", "assignee": "You",
         "mine": True, "url": "https://example.com/4231", "tags": []},
        {"id": 4240, "type": "Bug", "title": "Search is slow on the order page", "state": "Approved", "sprint": "Acme\\Sprint 49",
         "assignee": "Sam", "mine": False, "url": "https://example.com/4240", "tags": []},
    ])


_enrich()
