"""Sessions and their chats for the fake Mac: folded steps, options (one, several, a strategy), previews, questions put
to the overview, messages from others, a queue, a refused tool (allowed or dismissed), a merged pull request, suggestions, incognito, a
usage limit and where the code is. Everything here is invented sample data."""
import time

NOW = time.time()
_merged = []


def _at(ago):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - ago))


SESSIONS = [
    {"id": "s5", "title": "What did we decide about passkeys?", "space": "plan", "role": "assistant", "scope": "acme", "state": "waiting",
     "busy": False, "updated": NOW - 200, "count": 5, "needsYou": True, "kind": "questions", "ask": True, "keeping": "saved"},
    {"id": "s6", "title": "Salary talk prep", "space": "plan", "role": "assistant", "scope": "acme", "state": "idle", "busy": False,
     "updated": NOW - 900, "count": 2, "kind": "questions", "keeping": "incognito"},
    {"id": "s7", "title": "Release notes for 4.2", "space": "plan", "role": "solo", "scope": "acme", "state": "waiting", "busy": False,
     "updated": NOW - 1500, "count": 2, "needsYou": True, "kind": "ideas", "waitsFor": "Pick the topics"},
    {"id": "b4", "title": "#4230 Upgrade the payment SDK", "space": "build", "role": "solo", "scope": "acme-ios", "state": "blocked",
     "busy": False, "updated": NOW - 400, "count": 4, "needsYou": True, "waitsFor": "Allow a command",
     "landing": {"state": "local", "title": "Only on the Mac", "detail": "2 commits on payments-sdk-7, not pushed yet.", "main": "main",
                 "inMain": False, "branch": "payments-sdk-7", "unpushed": 2}},
    {"id": "b5", "title": "#4188 Order history filters", "space": "build", "role": "solo", "scope": "acme-web", "state": "idle",
     "busy": False, "updated": NOW - 5000, "count": 9,
     "landing": {"state": "main", "title": "In main", "detail": "Merged in pull request #87.", "main": "main", "inMain": True},
     "prOutcome": {"number": 87, "state": "merged", "text": "Pull request #87 “Order history filters” is merged.", "asks": True,
                   "cleanUp": True, "question": "Archive this session and clean up?",
                   "detail": "Clean up deletes the branch and the session's copy of the repository."}},
    {"id": "b6", "title": "#4241 Cart badge count", "space": "build", "role": "solo", "scope": "acme-web", "state": "waiting",
     "busy": False, "updated": NOW - 700, "count": 3, "needsYou": True, "waitsFor": "Asked the overview",
     "asks": {"question": "Should the badge count items or products?", "options": ["Products (Recommended)", "Items"]},
     "factory": {"id": "f2", "name": "Bug sweeper", "workItem": 4241}},
    {"id": "b7", "title": "#4211 Apple Pay: payment sheet", "space": "build", "role": "solo", "scope": "acme-ios", "state": "working",
     "busy": True, "updated": NOW - 30, "count": 8, "queued": 2,
     "landing": {"state": "pullRequest", "title": "Pull request #91", "detail": "Open, 3 commits, checks running.", "main": "main",
                 "inMain": False, "branch": "apple-pay-sheet", "pr": {"number": 91, "state": "open"}}},
    {"id": "b8", "title": "Why is the night shift stuck?", "space": "build", "role": "solo", "scope": "acme-ios", "state": "idle",
     "busy": False, "updated": NOW - 1100, "count": 2, "aboutFactory": {"id": "f1", "name": "Night shift"}},
    {"id": "b9", "title": "#4250 Speed up the product grid", "space": "build", "role": "solo", "scope": "acme-web", "state": "waiting",
     "busy": False, "updated": NOW - 2400, "count": 2, "needsYou": True, "limitStopped": True, "resumesAt": NOW + 5400},
    {"id": "b10", "title": "How does the cart sync work?", "space": "build", "role": "solo", "scope": "acme-web", "state": "idle",
     "busy": False, "updated": NOW - 3000, "count": 4, "ask": True, "kindTitle": "Questions"},
    {"id": "b14", "title": "#4262 Empty cart illustration", "space": "build", "role": "solo", "scope": "acme-web", "state": "waiting",
     "busy": False, "updated": NOW - 240, "count": 6, "needsYou": True, "asksArchive": True},
    {"id": "o1", "title": "Overview", "space": "build", "role": "overseer", "scope": "acme", "state": "waiting", "busy": False,
     "updated": NOW - 100, "count": 4, "needsYou": True, "waitsFor": "Two sessions ask"},
    {"id": "link:meeting:m9", "title": "Notes chat: design review", "space": "plan", "role": "solo", "state": "idle", "updated": NOW - 9 * 86400,
     "count": 3, "archived": True, "kind": "meetings", "link": {"screen": "meeting", "id": "m9"}},
    {"id": "b12", "title": "Spike: GraphQL client", "space": "build", "role": "solo", "scope": "acme-ios", "state": "idle",
     "updated": NOW - 20 * 86400, "count": 6, "archived": True},
    {"id": "b13", "title": "#4120 Dark mode tokens", "space": "build", "role": "solo", "scope": "acme-ios", "state": "idle",
     "updated": NOW - 12 * 86400, "count": 11, "archived": True},
]

CHATS = {
    "s5": [
        {"role": "user", "text": "What did we decide about passkeys?", "at": _at(260)},
        {"role": "tool", "text": "Grep\tpasskey"},
        {"role": "tool", "text": "Read\tacme/decisions/2026-11-12-login.md"},
        {"role": "assistant", "at": _at(240), "previews": {"id": "pv1", "titles": ["Sign-in today", "With passkeys"]},
         "text": "On 12 Nov you decided to keep passwordless login and add **passkeys** in Q1. Two ways to start:\n\n"
                 "```previews\nSign-in today | /tmp/signin-now.png\nWith passkeys | /tmp/signin-passkeys.png\n```\n\n"
                 "```choices\nStart with iOS (Recommended)\nStart with the web\nWait for the design review\n```\n"},
    ],
    "s6": [
        {"role": "user", "text": "Help me prepare what to say about my workload.", "at": _at(950)},
        {"role": "assistant", "text": "Here's an outline in three points. Nothing of this is kept.", "at": _at(930)},
    ],
    "s7": [
        {"role": "user", "text": "Which topics go in the 4.2 release notes?", "at": _at(1600)},
        {"role": "assistant", "at": _at(1550),
         "text": "These changed since 4.1. Pick the ones to write about:\n\n```choices multi\nApple Pay (Recommended)\nFaster product grid\n"
                 "Order history filters\nCart badge fix\n```\n\nI'll draft them in the order you pick."},
    ],
    "b4": [
        {"role": "user", "text": "Upgrade the payment SDK to version 7 and fix what breaks.", "at": _at(900)},
        {"role": "tool", "text": "Read\tPackage.swift"},
        {"role": "tool", "text": "Edit\tPackage.swift"},
        {"role": "tool", "text": "Bash\tResolve the packages\tswift package resolve"},
        {"role": "assistant", "text": "The SDK is at 7.0. I need to run the payment tests next, but that command wasn't allowed.", "at": _at(420)},
    ],
    "b5": [
        {"role": "user", "text": "Add date and status filters to the order history.", "at": _at(90000)},
        {"role": "assistant", "text": "Done and pushed: pull request #87 has the filters with tests.", "at": _at(86000)},
    ],
    "b6": [
        {"role": "user", "text": "✉ the factory\nWork on #4241: the cart badge shows the wrong count after removing an item.", "at": _at(1200),
         "from": {"name": "Factory: Bug sweeper", "kind": "factory"}, "body": "Work on #4241: the cart badge shows the wrong count after removing an item."},
        {"role": "tool", "text": "Grep\tbadgeCount"},
        {"role": "tool", "text": "Read\tweb/src/cart/Badge.tsx"},
        {"role": "assistant", "text": "Found it: the badge counts products, the cart page counts items. I've asked the overview which one is right.", "at": _at(700)},
    ],
    "b7": [
        {"role": "user", "text": "Build the Apple Pay payment sheet.", "at": _at(3600)},
        {"role": "tool", "text": "Read\tCheckout/PaymentSheet.swift"},
        {"role": "assistant", "text": "The sheet is in. Shall I add the receipt screen too?\n\n```choices\nYes (Recommended)\nNot now\n```", "at": _at(3000)},
        {"role": "user", "text": "Yes", "at": _at(2900)},
        {"role": "user", "text": "✉ Overview\nThe design review moved the receipt to the order page; keep it out of the sheet.", "at": _at(600),
         "from": {"name": "Overview", "kind": "overview"}, "body": "The design review moved the receipt to the order page; keep it out of the sheet."},
        {"role": "user", "text": "And use the brand navy for the pay button.", "spoken": True, "at": _at(300),
         "from": {"name": "Live voice", "kind": "voice"}, "body": "And use the brand navy for the pay button."},
        {"role": "tool", "text": "Edit\tCheckout/PaymentSheet.swift"},
        {"role": "tool", "text": "Bash\tRun the checkout tests\tswift test --filter CheckoutTests"},
    ],
    "b8": [
        {"role": "user", "text": "Why is the night shift stuck?", "at": _at(1200)},
        {"role": "assistant", "text": "It waits for an answer on #4211: whether Apple Pay goes in this sprint. Answer it on the factory's board.", "at": _at(1150)},
    ],
    "b9": [
        {"role": "user", "text": "The product grid is slow on old phones. Make it faster.", "at": _at(2600)},
        {"role": "assistant", "at": _at(2500),
         "text": "Before I start: which way should I work?\n\n```strategy\ntdd (Recommended)\nspike-first\n```"},
        {"role": "limit", "text": "The 5-hour limit is reached. It carries on by itself at 16:30."},
    ],
    "b10": [
        {"role": "user", "text": "How does the cart sync work?", "at": _at(3100)},
        {"role": "assistant", "text": "The cart is kept on the server and synced on every change through `CartStore.sync()`; "
                                      "conflicts keep the newest change.", "at": _at(3050)},
        {"role": "user", "text": "What does the wiki say about offline carts?", "at": _at(3020)},
        {"role": "assistant", "text": "The wiki needs a sign-in I don't have. Open it on the phone and share it with me:\n\n"
                                      "```capture\nhttps://example.com/wiki/offline-carts\n```", "at": _at(3000)},
    ],
    "b14": [
        {"role": "user", "text": "Add the empty cart illustration from the design kit.", "at": _at(1800)},
        {"role": "assistant", "text": "Which size should it use on phones?\n\n```choices\nSmall, 120 pt (Recommended)\nLarge, 200 pt\n```",
         "at": _at(1500), "dismissed": True},
        {"role": "user", "text": "Use the kit's default.", "at": _at(900)},
        {"role": "assistant", "text": "Done: the illustration shows at the kit's default size, and the tests pass. "
                                      "The work looks finished, so I'd archive this session.", "at": _at(240)},
    ],
    "o1": [
        {"role": "assistant", "text": "Two sessions wait: #4241 asks how the badge counts, and #4230 was refused a command.", "at": _at(120)},
    ],
}

DENIALS = {"b4": ["Bash(swift test --filter PaymentTests)"]}
SUGGESTIONS = {"s5": [
    {"id": "sug1", "section": "decisions", "title": "Passkeys start on iOS", "summary": "Passkeys come to the iOS app first, the web follows.",
     "reason": "You said so in this session."},
    {"id": "sug2", "section": "facts", "title": "Sign-in stays passwordless", "summary": "", "reason": ""},
]}
GONE = {"b12": "“Spike: GraphQL client” was gone: nothing of it was left on the Mac, so it was deleted."}
REPLIES = ["On it.", "Done. I changed two files and the tests pass.", "Good question: it depends on the order of the updates."]


def _f():
    import fixtures
    return fixtures


def _merge():
    if _merged:
        return
    F = _f()
    F.SESSIONS.extend(SESSIONS)
    F.CHATS.update(CHATS)
    _merged.append(True)


def _session(sid):
    return next((s for s in _f().SESSIONS if s["id"] == sid), None)


def _changed(sid):
    s = _session(sid) or {}
    return {"id": sid, "count": len(_f().CHATS.get(sid, [])), "busy": bool(s.get("busy")), "state": s.get("state", "idle")}


def _reply(sid, text):
    def go():
        F = _f()
        s = _session(sid)
        chat = F.CHATS.setdefault(sid, [])
        chat.append({"role": "tool", "text": "Read\tREADME.md"})
        chat.append({"role": "assistant", "text": text, "at": _at(0)})
        if s:
            s.update({"busy": False, "state": "waiting" if s.get("space") == "plan" else "idle", "updated": time.time(),
                      "count": len(chat), "queued": 0})
        return _changed(sid)
    return go


def _working(sid):
    s = _session(sid)
    if s:
        s.update({"busy": True, "state": "working", "needsYou": False, "updated": time.time()})


def answer(method, p):
    if not method.startswith("session"):
        return None
    _merge()
    F = _f()
    sid = p.get("id")
    s = _session(sid) if sid else None
    if method == "sessions.list":
        return {"sessions": [x for x in F.SESSIONS if p.get("archived") or not x.get("archived")]}, []
    if method in ("session.get", "session.send", "session.capture") and s is None and sid not in F.CHATS:
        return None
    if method == "session.get":
        items = F.CHATS.get(sid, [])
        since = int(p.get("since") or 0)
        out = {"session": s or {"id": sid, "title": "Session"}, "items": items[since:], "count": len(items)}
        if sid in DENIALS and (s or {}).get("state") == "blocked":
            out["denials"] = DENIALS[sid]
        if sid in SUGGESTIONS:
            out["suggestions"] = SUGGESTIONS[sid]
        return out, []
    if method == "session.send":
        if F.USAGE.get("limited"):
            raise F.Failure("limited", "The 5-hour limit is reached until 16:30. Send it then.")
        chat = F.CHATS.setdefault(sid, [])
        chat.append({"role": "user", "text": p.get("display") or p["text"], "spoken": bool(p.get("spoken")), "at": _at(0)})
        if s and s.get("busy"):
            s["queued"] = s.get("queued", 0) + 1
            return {"sent": True}, [(0.2, "session.changed", lambda: _changed(sid))]
        if s:
            s.pop("asks", None)
            s["questionLeftBehind"] = False
        _working(sid)
        reply = REPLIES[len(chat) % len(REPLIES)]
        return {"sent": True}, [(0.2, "session.changed", lambda: _changed(sid)), (1.5, "session.changed", _reply(sid, reply))]
    if method == "session.capture":
        words = len(p.get("text", "").split())
        F.CHATS.setdefault(sid, []).append({"role": "status", "text": f"🌐 Shared “{p.get('title') or p.get('url')}” ({words} words)", "at": _at(0)})
        return {"shared": True, "words": words}, [(0.2, "session.changed", lambda: _changed(sid))]
    if method == "session.new":
        if F.USAGE.get("limited") and p.get("message"):
            raise F.Failure("limited", "The 5-hour limit is reached until 16:30. Send it then.")
        new_id = f"n{len(F.SESSIONS)}"
        message = p.get("message") or ""
        about = next((f for f in _factories() if f["id"] == p.get("factory")), None)
        F.SESSIONS.insert(0, {"id": new_id, "title": (message.splitlines() or ["New session"])[0][:60] or "New session",
                              "space": p.get("space", "plan"), "role": "assistant" if p.get("assistant") else "solo",
                              "scope": p.get("scope") or "acme", "state": "working", "busy": True, "updated": time.time(), "count": 1,
                              "kind": "questions", "ask": bool(p.get("ask")), "keeping": "incognito" if p.get("incognito") else "saved",
                              **({"aboutFactory": {"id": about["id"], "name": about["name"]}} if about else {})})
        F.CHATS[new_id] = [{"role": "user", "text": message, "spoken": bool(p.get("spoken")), "at": _at(0)}] if message else []
        return {"id": new_id}, [(1.5, "session.changed", _reply(new_id, "Here's what I found: two things need you today."))]
    if method == "session.archive":
        if s and s.get("keeping") == "incognito" and p.get("archived"):
            F.SESSIONS.remove(s)
            F.CHATS.pop(sid, None)
        elif s:
            s["archived"] = bool(p.get("archived"))
        return {"archived": bool(p.get("archived"))}, []
    if method == "session.restore":
        if sid in GONE:
            if s:
                F.SESSIONS.remove(s)
            return {"gone": True, "message": GONE[sid]}, []
        if s:
            s["archived"] = False
        return ({"restored": True} if sid.startswith("link:") else {"restored": True, "session": s}), []
    if method == "session.archiveAnswer":
        archive = bool(p.get("archive"))
        if s:
            s.pop("asksArchive", None)
            s.update({"needsYou": False, "state": "idle", "archived": archive})
        return {"answered": True, "archived": archive}, [(0.2, "session.changed", lambda: _changed(sid))]
    if method == "session.dismissQuestion":
        if not s or not (s.get("needsYou") or s.get("asks")):
            return {"dismissed": False}, []
        if s.pop("asksArchive", None):
            s.update({"needsYou": False, "state": "idle"})
            return {"dismissed": True}, [(0.2, "session.changed", lambda: _changed(sid))]
        for item in reversed(_f().CHATS.get(sid, [])):
            if item.get("role") == "assistant":
                item["dismissed"] = True
                break
        s.pop("asks", None)
        s.update({"questionLeftBehind": True, "needsYou": False, "state": "idle"})
        return {"dismissed": True}, [(0.2, "session.changed", lambda: _changed(sid))]
    if method == "session.prAnswer":
        a = p.get("answer")
        if s:
            s.setdefault("prOutcome", {})["asks"] = False
            s["prOutcome"]["answer"] = a
            if a in ("archive", "cleanUp"):
                s["archived"] = True
        text = {"keep": "Kept. The session stays in the list.", "archive": "Archived.",
                "cleanUp": "Archived, and deleted the branch and the session's copy of the repository."}.get(a, "Done.")
        return {"answer": a, "text": text, "archived": a in ("archive", "cleanUp")}, []
    if method == "session.stop":
        if s:
            s.update({"busy": False, "state": "idle", "queued": 0})
        return {"stopped": True}, [(0.2, "session.changed", lambda: _changed(sid))]
    return None


def _factories():
    try:
        import fixtures_work
        return fixtures_work.FACTORIES
    except Exception:
        return []


ALWAYS = ["Bash(git:*)", "Bash(npm test)", "WebFetch"]


def run_action(name, p):
    if name == "tools.always_allowed":
        if isinstance(p.get("set"), list):
            ALWAYS[:] = [t for t in p["set"] if isinstance(t, str)]
        return {"status": "done", "speech": "", "data": {"tools": list(ALWAYS)}}
    if name not in ("session.allow", "session.allow_always", "session.dismiss_denials"):
        return None
    _merge()
    sid = p.get("id")
    s = _session(sid)
    if name == "session.dismiss_denials":
        DENIALS.pop(sid, None)
        if s:
            s.update({"state": "idle", "needsYou": False})
            s.pop("waitsFor", None)
            _f().broadcast("session.changed", _changed(sid))
        return {"status": "done", "speech": "Left it as it is.", "data": {}}
    if s:
        s.update({"state": "working", "busy": True, "needsYou": False})
        _f().broadcast("session.changed", _changed(sid))
    if name == "session.allow_always":
        for d in DENIALS.get(sid, []):
            if d not in ALWAYS:
                ALWAYS.append(d)
        return {"status": "done", "speech": "Always allowed. It carries on.", "data": {}}
    return {"status": "done", "speech": "Allowed for this session. It carries on.", "data": {}}
