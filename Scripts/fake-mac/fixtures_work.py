"""Made-up factories, pull requests, goals and projects for the fake Mac. Everything here is invented sample data."""
import copy
import os
import uuid

from fixtures import Failure

FACTORIES = [
    {"id": "f1", "name": "Night shift", "status": "running", "progress": 0.4, "maxParallel": 2, "questionsMode": "whenUnsure",
     "tasks": [{"workItem": 4211, "title": "Apple Pay in checkout", "session": "b1", "milestone": "Plan ready, writing code"},
               {"workItem": 4198, "title": "Cart badge shows the wrong count after removing an item", "session": "b3"}],
     "questions": [{"id": "q1", "text": "Should the Apple Pay button show on the cart page too, or only at checkout?",
                    "options": ["Only at checkout", "On the cart page too"], "workItem": 4211}],
     "lanes": {"working": 2, "needsYou": 2, "review": 1, "done": 3}, "mainText": "In main: #4170, #4185 and #4190. Waiting to merge: #4201.",
     "scopes": ["acme-ios"]},
    {"id": "f2", "name": "Bug sweeper for the web shop and the order history", "status": "paused", "progress": None, "maxParallel": 1,
     "questionsMode": "checkpointsOnly", "tasks": [], "questions": [], "lanes": {"done": 4}, "scopes": [{"id": "acme-web"}]},
    {"id": "f3", "name": "Weekend PBIs", "status": "never", "maxParallel": 3, "questionsMode": "never", "tasks": [], "questions": [], "scopes": ["home"]},
]
RULES = {
    "f1": {"scopes": ["acme-ios"], "assignedToMe": True, "unassigned": False, "pbis": True, "bugs": True, "sprint": "current",
           "resumeStarted": False, "newWorkItems": "propose", "questions": "whenUnsure", "defaultStrategy": "tdd",
           "strategyRules": [{"id": "R1", "match": "tag", "value": "payments", "strategy": "review"}],
           "checkpoints": ["planReady", "beforePR"],
           "customCheckpoints": [{"id": "C1", "title": "Before touching the payment provider", "instruction": "Show me the API calls first.", "on": True}],
           "askTexts": {}, "openPRs": True, "completePRs": False, "maxParallel": 2, "duration": "until", "until": "2026-11-24T06:00:00Z"},
    "f2": {"scopes": ["acme-web"], "assignedToMe": True, "unassigned": True, "pbis": False, "bugs": True, "sprint": "any",
           "questions": "checkpointsOnly", "checkpoints": ["beforePR"], "openPRs": True, "completePRs": True, "maxParallel": 1,
           "duration": "hours", "hours": 6},
    "f3": {"scopes": [], "questions": "never", "maxParallel": 3, "duration": "untilStopped"},
}
OPTIONS = {
    "scopes": [{"id": "acme-ios", "title": "Acme Shop · iOS"}, {"id": "acme-web", "title": "Acme Shop · Web"}, {"id": "acme", "title": "Acme Shop"}],
    "strategies": [{"slug": "", "title": "No strategy (one session)"}, {"slug": "tdd", "title": "Test first"},
                   {"slug": "review", "title": "Build, then a second session reviews it before the pull request"}],
    "checkpoints": [
        {"id": "beforeStart", "title": "Before starting a task", "detail": "It tells you how it understood the item and waits for your go-ahead.", "requires": []},
        {"id": "planReady", "title": "When the plan is ready, before writing code", "detail": "You see the steps it will take and can adjust them.", "requires": []},
        {"id": "missingKnowledge", "title": "When it needs knowledge that isn't in the facts", "detail": "A business rule, a decision, how an outside system behaves: it asks instead of guessing.", "requires": []},
        {"id": "beforePR", "title": "Before opening a pull request", "detail": "You see the title and a summary of the changes first.", "requires": ["openPRs"]},
        {"id": "beforeComplete", "title": "Before completing (merging) a pull request", "detail": "It waits for your yes before merging.", "requires": ["openPRs", "completePRs"]},
    ],
    "maxParallel": [1, 2, 3, 4, 5, 6, 8, 10],
}

PRS = [
    {"id": 812, "title": "Apple Pay in checkout", "repo": "shop-ios", "repo_id": "r1", "scope": "acme-ios", "url": "https://example.com/pr/812",
     "draft": False, "author": "You", "source": "feature/4211-apple-pay", "target": "main", "created": "2026-11-20", "merge_status": "succeeded",
     "auto_complete": False, "reviewers": [{"name": "Sam Berg", "vote": 10, "required": True, "vote_name": "approved"},
                                           {"name": "Kim Holm", "vote": 0, "required": False, "vote_name": "no vote"}],
     "work_items": [4211], "open_threads": 2, "threads_total": 3,
     "policies": [{"name": "CI", "kind": "Build", "status": "rejected", "blocking": True, "expired": False}],
     "blockers": ["2 open comments", "The build failed"], "strategies": ["squash", "noFastForward"], "keep_branch": False,
     "description": "Adds **Apple Pay** to checkout.\n\nThe button shows when the device supports it.",
     "threads": [
         {"id": 5, "status": "active", "file": "/Checkout/PaySheet.swift", "line": 48, "published": True,
          "comments": [{"id": 1, "author": "Sam Berg", "content": "Can this be a `let`?", "date": "2026-11-21T09:12:00Z"},
                       {"id": 2, "author": "You", "content": "It changes when the cart does.", "date": "2026-11-21T10:01:00Z"}]},
         {"id": 6, "status": "active", "file": "", "line": None, "published": True,
          "comments": [{"id": 3, "author": "Kim Holm", "content": "Please add a screenshot of the sheet on the iPad.", "date": "2026-11-22T14:30:00Z"}]},
         {"id": 7, "status": "fixed", "file": "/Checkout/Cart.swift", "line": 12, "published": True,
          "comments": [{"id": 4, "author": "Sam Berg", "content": "Typo in the label.", "date": "2026-11-20T08:00:00Z"}]},
     ]},
    {"id": 805, "title": "Fix cart badge count", "repo": "shop-web", "repo_id": "r2", "scope": "acme-web", "url": "https://example.com/pr/805",
     "draft": False, "author": "You", "source": "bugfix/4198-badge", "target": "main", "merge_status": "succeeded", "auto_complete": False,
     "reviewers": [{"name": "Sam Berg", "vote": 10, "required": True, "vote_name": "approved"}], "work_items": [4198],
     "open_threads": 0, "threads_total": 0, "policies": [{"name": "CI", "kind": "Build", "status": "approved", "blocking": True, "expired": False}],
     "blockers": [], "strategies": ["squash"], "keep_branch": False, "description": "", "threads": []},
]
CLOSED = [{"id": 790, "title": "Order history filters", "repo": "shop-web", "status": "completed"}]

GOALS = [
    {"id": "ship-apple-pay", "title": "Ship Apple Pay before Black Friday", "horizon": "This month", "status": "active",
     "lastProgress": "PR open; one review comment left.", "openSuggestions": 1},
    {"id": "learn-swiftui-layout", "title": "Get good at custom SwiftUI layouts", "horizon": "Q1", "status": "active", "lastProgress": None,
     "openSuggestions": 0},
    {"id": "run-10k", "title": "Run 10 km without stopping", "horizon": "Spring", "status": "paused", "openSuggestions": 0},
    {"id": "old-blog", "title": "Write a blog post a month", "horizon": "2026", "status": "dropped", "openSuggestions": 0},
]

PROJECTS = {"current": "acme", "home": "/Users/someone", "projects": [
    {"id": "acme", "title": "Acme Shop",
     "locations": [{"name": "iOS app", "path": "~/src/acme-ios", "exists": True, "repository": True},
                   {"name": "Web shop", "path": "~/src/acme-web", "exists": True, "repository": True},
                   {"name": "Design files", "path": "~/Documents/Acme designs that live in a long folder name", "exists": False, "repository": False}],
     "scopes": [{"id": "acme", "title": "Overview", "wide": True, "paths": [], "remotes": [], "includes": [], "related": [], "entries": 42},
                {"id": "acme-ios", "title": "iOS", "paths": ["~/src/acme-ios"], "remotes": [], "includes": ["acme-web"], "related": ["home"], "entries": 17},
                {"id": "acme-web", "title": "Web", "paths": ["~/src/acme-web"], "remotes": [], "includes": [], "related": [], "entries": 9}]},
    {"id": "home", "title": "Home", "locations": [{"name": "Notes", "path": "~/notes", "exists": True, "repository": False}],
     "scopes": [{"id": "home", "title": "Home", "wide": True, "paths": [], "entries": 5}]},
]}
FOLDERS = {
    "~": ["src", "Documents", "notes"],
    "~/src": ["acme-ios", "acme-web", "garden", "kb-experiments"],
    "~/Documents": ["Acme designs that live in a long folder name"],
}
REPOS = {"~/src/acme-ios", "~/src/acme-web", "~/src/garden"}


def _landing(state, title, detail, branch=None, pr=None, unpushed=0):
    out = {"state": state, "title": title, "detail": detail, "main": "main", "inMain": state == "main", "unpushed": unpushed}
    if branch:
        out["branch"] = branch
    if pr:
        out["pr"] = {"number": pr, "url": f"https://example.com/acme/pulls/{pr}", "state": "open", "base": "main"}
    return out


def _card(wid, title, lane, kind="task", **extra):
    return {"workItem": wid, "title": title, "kind": kind, "lane": lane, "scope": "acme-ios",
            "url": f"https://example.com/acme/items/{wid}", **extra}


QUEUED = {("f1", 4233)}
# Pull requests f1 opened that wait for the user's review: work item → state (waiting/approved/others).
REVIEWS = {4205: "waiting"}
CREATED = []
NEXT_ITEM = [4300]


def _board(f):
    """`factory.board` for one factory: invented lanes for f1, empty ones for the others."""
    busy = f["status"] == "running"
    if f["id"] == "f1":
        up = [_card(4230, "Saved cards in the wallet screen", "upNext", "next", unassigned=True, strategy="TDD"),
              _card(4231, "Order history paging is slow on long histories", "upNext", "next", bug=True),
              _card(4233, "Haptics when an item is added to the cart", "upNext", "next", strategy="Pair")]
        up += [_card(c["id"], c["title"], "upNext", "next", bug=c["bug"]) for c in CREATED if c["factory"] == f["id"]]
        for c in up:
            c["queued"] = (f["id"], c["workItem"]) in QUEUED
        up = [c for c in up if c["queued"]] + [c for c in up if not c["queued"]]
        working = [_card(4198, "Cart badge shows the wrong count after removing an item", "working", bug=True, busy=busy, active=True,
                         session="b3", sessionTitle="#4198 Cart badge", now="Running the tests (CartTests)", started=1764400000,
                         landing=_landing("local", "Only on this Mac", "The work is on feature/4198-cart-badge on this Mac; nothing is pushed yet.",
                                          "feature/4198-cart-badge", unpushed=3)),
                   _card(4215, "Rename “Basket” to “Cart” everywhere", "working", busy=False, active=True, session="b5", helpers=1,
                         now="Writing the code", continues=True, waitsFor="Waits for the test suite to finish"),
                   _card(4219, "Track checkout drop-off", "working", busy=busy, active=True, session="b10", now="Adding the events",
                         landing=_landing("unknown", "Not known", "Where its code is wasn't worked out."))]
        needs = [_card(4211, "Apple Pay in checkout", "needsYou", session="b1", sessionTitle="#4211 Apple Pay", active=True,
                       waits={"kind": "question", "question": "q1", "text": f["questions"][0]["text"] if f["questions"] else "Which way?",
                              "options": f["questions"][0]["options"] if f["questions"] else []},
                       landing=_landing("pushed", "Pushed, no pull request", "feature/4211-apple-pay is pushed; there's no pull request yet.",
                                        "feature/4211-apple-pay")),
                 _card(4220, "Remove the old payment SDK", "needsYou", session="b6", active=True,
                       waits={"kind": "blocked", "text": "It wants to run: rm -rf Vendor/OldPay"}),
                 _card(4224, "New look for the checkout button", "needsYou", session="lk1", sessionTitle="#4224 Button looks", active=True,
                       waits={"kind": "session", "text": "I drew two looks for the button. Which one?", "options": ["Rounded", "Flat"],
                              "previews": {"id": "pv-buttons", "titles": ["Rounded", "Flat"]}})]
        needs.append(_card(4199, "Coupon field on the cart", "needsYou", session="b11", active=False, canFinish=True, outcome="Resolved",
                           waits={"kind": "question", "question": "q4199", "text": "Pull request #315 was merged into main. Should I move #4199 to Done?",
                                  "options": ["Move to Done", "Keep it open"]},
                           landing=_landing("main", "In main", "Merged into main with pull request #315.")))
        pr318 = _landing("pullRequest", "PR #318 open", "Pull request #318 waits for your review before it goes into main.",
                         "feature/4205-gift-cards", pr=318)
        if REVIEWS[4205] == "waiting":
            needs.append(_card(4205, "Gift cards at checkout", "needsYou", session="b7", sessionTitle="#4205 Gift cards", active=False,
                               outcome="Resolved", now="Pull request #318 waits for your review.", landing=pr318,
                               waits={"kind": "review", "text": "Pull request !318 waits for your review.",
                                      "options": ["Approve and complete", "Ask for changes", "Review it with Claude", "Someone else reviews it"],
                                      "pr": {"number": 318, "url": "https://example.com/acme/pulls/318", "title": "Gift cards at checkout"}}))
        review = [_card(4201, "Show delivery time on the order page", "review", session="b4", sessionTitle="#4201 Delivery time", active=False,
                        outcome="Resolved", now="Pull request #317 waits for a review.", canFinish=True,
                        landing=_landing("pullRequest", "PR #317 open", "Pull request #317 waits to be merged into main.",
                                         "feature/4201-delivery-time", pr=317))]
        if REVIEWS[4205] == "others":
            review.append(_card(4205, "Gift cards at checkout", "review", session="b7", active=False, outcome="Resolved",
                                now="Someone else reviews pull request #318.", landing=pr318))
        done = [_card(4190, "Fix crash on empty search", "done", bug=True, active=False, outcome="Closed",
                      landing=_landing("main", "In main", "Merged into main with pull request #310.")),
                _card(4176, "Faster product images", "done", active=False, outcome="Merged into main", now="Merged into main",
                      landing=_landing("main", "In main", "Merged into main with pull request #312.")),
                _card(4185, "Dark mode for receipts", "done", active=False, landing=_landing("main", "In main", "Merged into main.")),
                _card(4170, "Bigger tap targets in the tab bar", "done", active=False, landing=_landing("main", "In main", "Merged into main."))]
        if REVIEWS[4205] == "approved":
            done.insert(0, _card(4205, "Gift cards at checkout", "done", active=False, outcome="Merged into main", now="Merged into main",
                                 landing=_landing("main", "In main", "Merged into main with pull request #318.")))
        main = {"branch": "main", "inMain": [4170, 4176, 4185, 4190], "waiting": [4201], "branchOnly": [4198, 4211],
                "text": "3 of this factory's items are in main. #4201 waits to be merged; #4198 and #4211 are only on their branches."}
        summary = f"{f['status'].capitalize()}: 2 of {f['maxParallel'] + 1} places in use, 2 wait for you, 1 in review."
    else:
        up, working, needs, review, done = [], [], [], [], []
        main = {"branch": "main", "inMain": [], "waiting": [], "branchOnly": [], "text": ""}
        summary = "Nothing to do right now." if f["status"] != "never" else "It hasn't run yet. Start it to take work items from Up next."
    rules = RULES.get(f["id"], {})
    delivers = ("Opens a pull request and completes it once it's approved." if rules.get("completePRs")
                else "Opens a pull request; you review and merge it." if rules.get("openPRs", True)
                else "Pushes the branch and reports it ready; no pull request.")
    lanes = [
        {"id": "done", "title": "Done", "caption": "Finished: merged, or closed", "count": len(done), "cards": done, "empty": "Nothing yet."},
        {"id": "upNext", "title": "Up next", "caption": "What it takes next", "count": len(up) + (9 if up else 0), "more": 9 if up else 0,
         "cards": up, "empty": "Nothing waits: every work item it may take is started or done."},
        {"id": "working", "title": "Working", "caption": "Sessions building", "count": len(working), "cards": working, "empty": "No session works now."},
        {"id": "needsYou", "title": "Needs you", "caption": "Waiting for your answer or OK", "count": len(needs), "cards": needs,
         "empty": "Nothing waits for you."},
        {"id": "review", "title": "In review", "caption": "Pull request open", "count": len(review), "cards": review, "empty": "No open pull request."},
    ]
    return {"factory": {"id": f["id"], "name": f["name"], "status": f["status"],
                        "lanes": {l["id"]: l["count"] for l in lanes if l["id"] != "upNext"}},
            "summary": summary, "rules": {**rules, "delivers": delivers}, "main": main, "checked": 1764400000, "lanes": lanes}


def _factory(fid):
    f = next((x for x in FACTORIES if x["id"] == fid or x["name"] == fid), None)
    if f is None:
        raise Failure("not_found", "There's no such factory.")
    return f


def _problems(rules):
    out = []
    if not rules.get("scopes"):
        out.append("Pick at least one project to take work from.")
    return out


def _changed(f):
    return [(0.3, "factory.changed", {"id": f["id"], "status": f["status"]})]


def answer(method, p):
    if method == "work.create":
        titles = p.get("titles") or [l.strip() for l in (p.get("text") or p.get("title") or "").splitlines() if l.strip()]
        if not titles:
            raise Failure("bad_params", "Write at least one task.")
        created, failed = [], []
        for t in titles:
            if "fail" in t.lower():
                failed.append({"title": t, "error": "The tracker said no (a pretend failure)."})
                continue
            NEXT_ITEM[0] += 1
            created.append({"id": NEXT_ITEM[0], "title": t})
        f = _factory(p["factory"]) if p.get("factory") else None
        started = False
        if f:
            for c in created:
                CREATED.append({"id": c["id"], "title": c["title"], "factory": f["id"], "bug": p.get("kind") == "bug"})
                QUEUED.add((f["id"], c["id"]))
            if p.get("start") and f["status"] != "running":
                f["status"] = "running"
                started = True
        kind = "bug" if p.get("kind") == "bug" else "task"
        text = f"Created {len(created)} {kind}{'' if len(created) == 1 else 's'}"
        text += f" ({', '.join('#' + str(c['id']) for c in created)})" if created else ""
        text += f", queued first in {f['name']}" if f and created else ""
        text += f", which is starting" if started else ""
        text += "." + (f" Couldn't create {', '.join(x['title'] for x in failed)}." if failed else "")
        events = [(0.3, "factory.changed", {"id": f["id"], "status": f["status"]})] if f else []
        return {"created": created, "failed": failed, "queuedIn": f["name"] if f and created else None, "started": started, "text": text}, events
    if method == "factory.config.get":
        fid = p.get("id")
        if fid:
            f = _factory(fid)
            rules = RULES.get(f["id"], {})
            return {"factory": {"id": f["id"], "name": f["name"], "status": f["status"], "running": f["status"] == "running"},
                    "name": f["name"], "rules": rules, "problems": _problems(rules), "options": OPTIONS}, []
        return {"factory": None, "name": f"Software Factory {len(FACTORIES) + 1}", "rules": {"maxParallel": 3}, "problems": [], "options": OPTIONS}, []
    if method == "factory.config.save":
        rules = p.get("rules") or {}
        if not str(p.get("name", "")).strip():
            raise Failure("bad_params", "Give the factory a name.")
        if rules.get("duration") == "hours" and (rules.get("hours") or 0) <= 0:
            raise Failure("bad_params", "The number of hours must be more than 0. The end time has passed.")
        fid = p.get("id") or ""
        if fid:
            f = _factory(fid)
            f["name"] = p["name"]
            RULES[fid] = {**RULES.get(fid, {}), **rules}
            f["maxParallel"] = RULES[fid].get("maxParallel", f["maxParallel"])
        else:
            fid = "f" + uuid.uuid4().hex[:6]
            FACTORIES.append({"id": fid, "name": p["name"], "status": "never", "maxParallel": rules.get("maxParallel", 3),
                              "questionsMode": rules.get("questions", "whenUnsure"), "tasks": [], "questions": []})
            RULES[fid] = rules
        return {"id": fid}, [(0.2, "factory.changed", {"id": fid, "status": "never"})]
    if method == "factory.config.delete":
        f = _factory(p.get("id"))
        FACTORIES.remove(f)
        return {"deleted": True}, [(0.2, "factory.changed", {"id": f["id"], "status": "deleted"})]
    if method == "projects.config.get":
        return copy.deepcopy(PROJECTS), []
    if method == "projects.config.save":
        proj = p.get("project") or {}
        if not proj.get("title", "").strip():
            raise Failure("bad_params", "A project needs a title.")
        pid = p.get("id") or proj.get("newId") or proj["title"].lower().replace(" ", "-")
        scopes = []
        for s in proj.get("scopes", []):
            sid = s.get("id") or s["title"].lower().replace(" ", "-")
            scopes.append({**s, "id": sid})
        locs = [{**l, "exists": True, "repository": l["path"] in REPOS} for l in proj.get("locations", [])]
        new = {"id": pid, "title": proj["title"], "locations": locs, "scopes": scopes}
        PROJECTS["projects"] = [x for x in PROJECTS["projects"] if x["id"] != pid] + [new]
        return {"id": pid, "scopes": [s["id"] for s in scopes]}, [(0.2, "projects.changed", {}), (0.3, "index.changed", {})]
    if method == "folders.list":
        path = p.get("path") or "~"
        names = FOLDERS.get(path, [])
        parent = None if path == "~" else os.path.dirname(path) or "~"
        return {"path": path, "parent": parent,
                "folders": [{"name": n, "path": f"{path}/{n}", "repository": f"{path}/{n}" in REPOS} for n in names]}, []
    if method == "action.run":
        name, params = p.get("name"), p.get("params") or {}
        if name in ("factory.start", "factory.pause", "factory.resume", "factory.stop"):
            f = _factory(params.get("factory"))
            f["status"] = {"factory.start": "running", "factory.pause": "paused", "factory.resume": "running", "factory.stop": "stopped"}[name]
            return {"status": "done", "speech": f"{f['name']} is {f['status']} now.", "data": {}}, _changed(f)
        if name == "factory.settings":
            f = _factory(params.get("factory"))
            if "max_parallel" in params:
                f["maxParallel"] = params["max_parallel"]
            if "questions" in params:
                f["questionsMode"] = params["questions"]
            return {"status": "done", "speech": f"{f['name']} now runs {f['maxParallel']} at a time.", "data": {}}, _changed(f)
        if name in ("factory.answer", "factory.question.skip"):
            for f in FACTORIES:
                f["questions"] = [q for q in f["questions"] if q["id"] != params.get("question")]
            return {"status": "done", "speech": "Thanks, it carries on." if name == "factory.answer" else "It decides that one itself.", "data": {}}, \
                [(0.3, "factory.changed", {"id": "f1", "status": "running"})]
    return None


def run_action(name, p):
    if name == "factories.status":
        return {"status": "done", "speech": f"{len(FACTORIES)} factories.", "data": {"factories": FACTORIES}}
    if name == "factory.board":
        f = next((x for x in FACTORIES if x["id"] == p.get("factory")), None)
        if f is None:
            return {"status": "failed", "speech": "There's no such factory."}
        return {"status": "done", "speech": f["name"], "data": _board(f)}
    if name == "factory.item.requeue":
        if p.get("all"):
            return {"status": "done", "speech": "Moved every item back to Up next.", "data": {}}
        return {"status": "done", "speech": f"Moved #{', #'.join(p.get('work_items') or [])} back to Up next.", "data": {}}
    if name == "factory.queue":
        f = _factory(p.get("factory"))
        items = [int(x) for x in p.get("work_items") or []]
        if p.get("remove"):
            for i in items:
                QUEUED.discard((f["id"], i))
            return {"status": "done", "speech": f"Took #{', #'.join(map(str, items))} out of {f['name']}'s queue.", "data": {}}
        for i in items:
            QUEUED.add((f["id"], i))
        return {"status": "done", "speech": f"{f['name']} takes #{', #'.join(map(str, items))} first.", "data": {}}
    if name == "factory.review":
        return _review(p)
    if name == "factory.item.skip":
        return {"status": "done", "speech": f"It skips {p.get('work_item')} this run.", "data": {}}
    if name == "prs.list":
        return {"status": "done", "speech": f"You have {len(PRS)} open pull requests.",
                "data": {"prs": [{k: v for k, v in pr.items() if k not in ("threads", "description")} for pr in PRS], "closed": CLOSED}}
    if name == "pr.get":
        pr = next((x for x in PRS if x["id"] == int(p.get("id", 0))), None)
        if pr is None:
            return {"status": "failed", "speech": "There's no such pull request."}
        return {"status": "done", "speech": pr["title"], "data": pr}
    if name == "pr.comment":
        pr = next(x for x in PRS if x["id"] == int(p["id"]))
        pr["threads"].append({"id": 100 + len(pr["threads"]), "status": "active", "file": "", "line": None,
                              "comments": [{"id": 900 + len(pr["threads"]), "author": "You", "content": p.get("text", ""), "date": "2026-11-23T12:00:00Z"}]})
        pr["open_threads"] += 1
        return {"status": "done", "speech": "Posting the comment.", "data": {}}
    if name == "pr.reply":
        pr = next(x for x in PRS if x["id"] == int(p["id"]))
        t = next(x for x in pr["threads"] if x["id"] == int(p["thread"]))
        t["comments"].append({"id": uuid.uuid4().hex[:6], "author": "You", "content": p.get("text", ""), "date": "2026-11-23T12:00:00Z"})
        if p.get("resolve"):
            t["status"] = "fixed"
        return {"status": "done", "speech": "Posting the reply.", "data": {}}
    if name == "pr.thread":
        pr = next(x for x in PRS if x["id"] == int(p["id"]))
        t = next(x for x in pr["threads"] if x["id"] == int(p["thread"]))
        t["status"] = p.get("status", "active")
        return {"status": "done", "speech": f"Marking the thread {t['status']}.", "data": {}}
    if name and name.startswith("pr."):
        return {"status": "done", "speech": f"Done: {name}.", "data": {}}
    if name == "goals.list":
        return {"status": "done", "speech": "2 active goals.", "data": {"goals": GOALS}}
    if name == "goal.create":
        gid = p.get("title", "goal").lower().replace(" ", "-")[:30]
        GOALS.append({"id": gid, "title": p.get("title", ""), "horizon": p.get("horizon", ""), "status": "active", "openSuggestions": 0})
        return {"status": "done", "speech": "Added the goal.", "data": {"id": gid}}
    if name == "goal.status":
        for g in GOALS:
            if g["id"] == p.get("id"):
                g["status"] = p.get("status")
        return {"status": "done", "speech": f"The goal is {p.get('status')} now.", "data": {}}
    if name == "goal.progress":
        for g in GOALS:
            if g["id"] == p.get("id"):
                g["lastProgress"] = p.get("text")
        return {"status": "done", "speech": "Logged it.", "data": {}}
    if name == "goal.coach":
        return {"status": "done", "speech": "Asked the coach; the answer shows with the goal.", "data": {}}
    if name == "goal.delete":
        if not p.get("_confirmed"):
            return {"status": "needs_confirmation", "speech": "Delete the goal?", "token": "tok-goal.delete"}
    return None


def _review(p):
    import fixtures as F
    item = int(p.get("work_item") or 0)
    if REVIEWS.get(item) != "waiting":
        return {"status": "failed", "speech": f"#{item} has no open pull request."}
    decision = p.get("decision")
    if decision == "approve":
        REVIEWS[item] = "approved"
        return {"status": "done", "speech": f"Approved !318; it completes as soon as its checks pass, and #{item} moves to Done.", "data": {}}
    if decision == "changes":
        note = (p.get("note") or "").strip()
        if not note:
            return {"status": "failed", "speech": "What should change?"}
        F.CHATS.setdefault("b7", []).append({"role": "user", "text": f"The user reviewed your pull request !318 and asks for changes: {note}"})
        return {"status": "done", "speech": f"Sent your changes to #{item}'s session.", "data": {}}
    if decision == "claude":
        if not any(s["id"] == "rv1" for s in F.SESSIONS):
            F.SESSIONS.append({"id": "rv1", "title": "Review PR 318: Gift cards at checkout", "space": "build", "role": "solo",
                               "scope": "acme-ios", "state": "working", "busy": True, "updated": F.NOW, "count": 1})
            F.CHATS["rv1"] = [{"role": "user", "text": "Review pull request 318. Ask me before posting any comment or vote."}]
        return {"status": "done", "speech": "Started reviewing pull request 318.", "data": {"session": "rv1"}}
    if decision == "others":
        REVIEWS[item] = "others"
        return {"status": "done", "speech": f"#{item} waits for someone else's review; it moves to Done once merged.", "data": {}}
    return {"status": "failed", "speech": "approve, changes, claude or others?"}
