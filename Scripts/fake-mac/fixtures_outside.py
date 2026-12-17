"""Sessions started outside MindWheel (a terminal, Claude desktop), carried on or ignored; a session that only waits to be
archived; a session working in a folder that isn't a project. Everything here is invented sample data."""
import time

NOW = time.time()
_merged = []


def _at(ago):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - ago))


OUTSIDE = [
    {"id": "x1", "title": "Why does login crash on iOS 18.2?", "origin": "terminal", "originTitle": "Terminal", "scope": "acme-ios",
     "cwd": "~/src/acme-ios", "updated": NOW - 60, "activeNow": True, "ignored": False},
    {"id": "x2", "title": "Tidy the checkout CSS", "origin": "desktop", "originTitle": "Claude desktop", "scope": "acme-web",
     "cwd": "~/src/acme-web", "updated": NOW - 3 * 3600, "activeNow": False, "ignored": False},
    {"id": "x3", "title": "Try the new image cache", "origin": "terminal", "originTitle": "Terminal", "scope": "acme-ios",
     "cwd": "~/src/acme-ios", "updated": NOW - 4 * 86400, "activeNow": False, "ignored": True},
]
TRANSCRIPTS = {
    "x1": [
        {"role": "user", "text": "Login crashes on iOS 18.2 right after the passkey sheet closes. Why?", "at": NOW - 900},
        {"role": "tool", "text": "Grep\tASAuthorizationController"},
        {"role": "tool", "text": "Read\tLogin/PasskeyLogin.swift"},
        {"role": "assistant", "text": "The completion runs on a background queue and touches `LoginView.state`. "
                                      "On 18.2 that traps. Moving it to the main actor fixes it.", "at": NOW - 840},
        {"role": "user", "text": "Do it, and add a test.", "at": NOW - 120},
        {"role": "tool", "text": "Edit\tLogin/PasskeyLogin.swift"},
    ],
    "x2": [
        {"role": "user", "text": "The checkout CSS has three copies of the button styles. Can you merge them?", "at": NOW - 3 * 3600 - 300},
        {"role": "assistant", "text": "Merged into `buttons.css`; the three pages import it now.", "at": NOW - 3 * 3600},
    ],
    "x3": [
        {"role": "user", "text": "Try the new image cache on the product grid.", "at": NOW - 4 * 86400 - 600},
        {"role": "assistant", "text": "It loads the grid 30% faster on an iPhone 12, but uses twice the memory.", "at": NOW - 4 * 86400},
    ],
}
SESSIONS = [
    {"id": "b15", "title": "#4255 Product grid placeholders", "space": "build", "role": "solo", "scope": "acme-web", "state": "waiting",
     "busy": False, "updated": NOW - 1300, "count": 2, "needsYou": False, "offersArchive": True},
    {"id": "b16", "title": "Lint rules for the shared tools", "space": "build", "role": "solo", "scope": "acme-ios", "state": "idle",
     "busy": False, "updated": NOW - 1700, "count": 2, "foreignFolder": "~/src/acme-tools"},
]
CHATS = {
    "b15": [
        {"role": "user", "text": "Show grey placeholders while the product grid loads.", "at": _at(2000)},
        {"role": "assistant", "text": "Done: placeholders show while loading, and the tests pass. Shall I archive this session?\n\n"
                                      "```choices\nArchive it\nKeep it open\n```", "at": _at(1300)},
    ],
    "b16": [
        {"role": "user", "text": "Add a lint rule against force unwraps in the shared tools.", "at": _at(1900)},
        {"role": "tool", "text": "Edit\t~/src/acme-tools/.swiftlint.yml"},
        {"role": "assistant", "text": "Added `force_unwrapping` as an error in the shared tools' lint config.", "at": _at(1700)},
    ],
}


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


def _outside(oid):
    return next((o for o in OUTSIDE if o["id"] == oid), None)


def _done(speech, data=None, events=None):
    return {"status": "done", "speech": speech, "data": data or {}}, events or []


def _failed(speech):
    return {"status": "failed", "speech": speech}, []


def _changed(sid):
    s = next((x for x in _f().SESSIONS if x["id"] == sid), {}) or {}
    return {"id": sid, "count": len(_f().CHATS.get(sid, [])), "busy": bool(s.get("busy")), "state": s.get("state", "idle")}


def _continue(p):
    o = _outside(p.get("id"))
    if not o:
        return _failed("There's no such session.")
    carry = p.get("carry") or "together"
    F = _f()
    sid = f"c{len(F.SESSIONS)}"
    chat = [dict(i, at=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(i["at"]))) if "at" in i else dict(i)
            for i in TRANSCRIPTS.get(o["id"], [])]
    message = (p.get("message") or "").strip()
    events = [(0.2, "outside.changed", {}), (0.3, "session.changed", lambda: _changed(sid))]
    s = {"id": sid, "title": o["title"], "space": "build", "role": "solo", "scope": o["scope"], "state": "idle", "busy": False,
         "updated": time.time(), "count": len(chat), "carry": carry}
    if message:
        chat.append({"role": "user", "text": message, "at": _at(0)})
        s.update({"state": "working", "busy": True})

        def reply():
            chat.append({"role": "assistant", "text": f"Carrying on from {o['originTitle']}: on it.", "at": _at(0)})
            s.update({"state": "waiting", "busy": False, "count": len(chat), "updated": time.time()})
            return _changed(sid)
        events.append((1.5, "session.changed", reply))
    F.SESSIONS.insert(0, s)
    F.CHATS[sid] = chat
    if carry == "takeOver":
        o["ignored"] = True
    else:
        OUTSIDE.remove(o)
    return _done("It's shared with %s now." % o["originTitle"] if carry == "together" else "MindWheel took it over.", {"session": sid}, events)


_merge()


def answer(method, p):
    if method != "action.run":
        return None
    name, params = p.get("name"), p.get("params") or {}
    if name == "outside.list":
        return _done(f"{len([o for o in OUTSIDE if not o['ignored']])} sessions started outside MindWheel.",
                     {"sessions": OUTSIDE, "sources": ["desktop", "terminal"]})
    if name == "outside.get":
        o = _outside(params.get("id"))
        if not o:
            return _failed("There's no such session.")
        return _done(o["title"], {"session": o, "items": TRANSCRIPTS.get(o["id"], [])})
    if name == "outside.continue":
        return _continue(params)
    if name == "outside.ignore":
        o = _outside(params.get("id"))
        if not o:
            return _failed("There's no such session.")
        o["ignored"] = params.get("ignored") is not False
        return _done("Ignored." if o["ignored"] else "It shows again.", events=[(0.2, "outside.changed", {})])
    if name == "session.folder":
        s = next((x for x in _f().SESSIONS if x["id"] == params.get("id")), None)
        if not s or not s.get("foreignFolder"):
            return _done("It doesn't offer a folder now.")
        folder = s.pop("foreignFolder").rstrip("/").split("/")[-1]
        sid = s["id"]
        return _done(f"Added {folder} as a project." if params.get("add") else f"Left {folder} out.",
                     events=[(0.2, "session.changed", lambda: _changed(sid))])
    return None
