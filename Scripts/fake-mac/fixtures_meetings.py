"""Meetings for the fake Mac: meetings by day, the calendar, a meeting running on the Mac (live, then summarising and
ready to review after Stop), a meeting recorded on the phone, every meeting's notes (`meetings.notes`) and reviewing a
stopped meeting's suggestions. All invented."""
import time

import fixtures


def _day(offset):
    return time.strftime("%Y-%m-%d", time.localtime(time.time() + offset * 86400))


def _iso(minutes_ago):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - minutes_ago * 60))


SYNC = f"acme/meetings/{_day(0)}-checkout-sync"
STANDUP = f"acme/meetings/{_day(0)}-checkout-standup"
RETRO = f"acme/meetings/{_day(-1)}-sprint-retro"
DESIGN = "acme/meetings/design-review"

DAYS = {
    0: [
        {"id": STANDUP, "section": "meetings", "scope": "acme", "title": "Checkout standup",
         "summary": "Apple Pay ships first; passkeys wait for the next sprint.", "tags": ["checkout"],
         "fields": {"start": "09:15", "end": "09:30", "status": "filed"}},
        {"id": DESIGN, "section": "meetings", "scope": "acme", "title": "Design review: the new cart",
         "summary": "", "tags": [], "fields": {"start": "11:00", "end": "12:00", "status": "review"}},
    ],
    -1: [
        {"id": RETRO, "section": "meetings", "scope": "acme", "title": "Sprint retro",
         "summary": "Fewer meetings on Wednesdays, and a shared bug board.", "tags": [],
         "fields": {"start": "15:00", "end": "16:00", "status": "filed"}},
    ],
}

DETAILS = {
    STANDUP: {
        "title": "Checkout standup", "state": "done", "stage": "filed",
        "summary": "Apple Pay ships first. **Passkeys** wait for the next sprint. Kim checks the cart bug on iPad.",
        "notes": "- Apple Pay first\n- Passkeys next sprint\n- Kim: cart bug on iPad",
        "transcript": [{"speaker": "Room", "text": "Morning everyone, let's keep it short."},
                       {"speaker": "Room", "text": "Apple Pay is ready for review."},
                       {"speaker": "Room", "text": "Then passkeys can wait a sprint."}],
    },
    DESIGN: {
        "title": "Design review: the new cart", "state": "done", "stage": "review", "summary": "",
        "notes": "Cart drawer instead of a page.",
        "transcript": [{"time": "11:02", "speaker": "Room", "text": "Should the cart be a drawer?"},
                       {"time": "11:03", "speaker": "Room", "text": "Yes, on iPad at least. On the phone a full page is fine."},
                       {"time": "11:09", "speaker": "Room", "text": "Pricing for the gift wrap option needs a decision from finance."},
                       {"time": "11:15", "speaker": "Room", "text": "Kim will mock up the drawer by Thursday."}],
    },
    RETRO: {
        "title": "Sprint retro", "state": "done", "stage": "filed",
        "summary": "Fewer meetings on Wednesdays, and a shared bug board.",
        "notes": "## Went well\n- Apple Pay beta\n## To change\n- Too many syncs on Wednesdays", "transcript": [],
    },
}

REVIEWS = {
    DESIGN: {
        "summary": {"id": "summary", "text": "**Cart:** a drawer on iPad, a full page on the phone.\n\n**Next:** Kim mocks up the drawer.",
                    "accepted": True},
        "parts": [{"id": "part:0", "title": "Gift wrap pricing", "text": "Finance has to decide the price of gift wrap before it ships.",
                   "accepted": True},
                  {"id": "part:1", "title": "Phone layout", "text": "The phone keeps the full cart page for now.", "accepted": False}],
        "proposals": [
            {"id": "acme/inbox/cart-drawer", "project": "acme", "section": "decisions", "title": "The cart is a drawer on iPad",
             "summary": "A full page stays on the phone.", "reason": "Agreed near the start of the meeting.", "fromTranscript": False,
             "accepted": True},
            {"id": "acme/inbox/drawer-mockup", "project": "acme", "section": "followups", "title": "Kim mocks up the cart drawer",
             "summary": "By Thursday.", "reason": "From the transcript: Kim said so at 11:15.", "fromTranscript": True, "accepted": True},
            {"id": "acme/inbox/gift-wrap-bug", "project": "acme", "section": "backlog", "kind": "pbi", "title": "Gift wrap option in the cart",
             "summary": "Once finance has set the price.", "fromTranscript": True, "accepted": False},
        ],
        "keepTranscript": True, "looking": False,
    },
}

NOTES = [
    {"id": STANDUP, "title": "Checkout standup", "date": _day(0), "start": "09:15", "scope": "acme", "kind": "standup",
     "summary": "Apple Pay ships first. **Passkeys** wait for the next sprint.", "notes": "- Apple Pay first\n- Passkeys next sprint\n- Kim: cart bug on iPad"},
    {"id": RETRO, "title": "Sprint retro", "date": _day(-1), "start": "15:00", "scope": "acme", "kind": "retrospective",
     "summary": "Fewer meetings on Wednesdays, and a shared bug board.", "notes": "## Went well\n- Apple Pay beta\n## To change\n- Too many syncs on Wednesdays"},
    {"id": f"acme-ios/meetings/{_day(-2)}-backlog-refinement", "title": "Backlog refinement", "date": _day(-2), "start": "13:00",
     "scope": "acme-ios", "kind": "refinement", "summary": "Split the Apple Pay PBI in two: the sheet and the receipts.",
     "notes": "- #4211 split\n- Estimate receipts next time"},
    {"id": f"acme-web/meetings/{_day(-2)}-checkout-standup", "title": "Checkout standup", "date": _day(-2), "start": "09:15",
     "scope": "acme-web", "kind": "standup", "summary": "", "notes": "- Cart badge bug reproduced\n- Waiting on design for the drawer"},
    {"id": f"acme/meetings/{_day(-3)}-sprint-planning", "title": "Sprint 48 planning", "date": _day(-3), "start": "10:00",
     "scope": "acme", "kind": "planning", "summary": "Sprint 48 takes Apple Pay, the cart badge bug and order history filters.",
     "notes": "## Goal\nShip Apple Pay to everyone\n## Capacity\n- Sam half the sprint"},
    {"id": f"home/meetings/{_day(-6)}-one-on-one", "title": "1:1 with Sam", "date": _day(-6), "start": "16:00", "scope": "home",
     "kind": "oneOnOne", "summary": "Sam wants to lead the passkeys work.", "notes": "- Career: more backend\n- Holiday in January"},
    {"id": f"acme/meetings/{_day(-9)}-design-alignment", "title": "Alignment with the brand agency", "date": _day(-9), "start": "14:00",
     "scope": "acme", "kind": "alignment", "summary": "The new colours land with the cart redesign, not before.", "notes": ""},
    {"id": f"acme/meetings/{_day(-15)}-sprint-review", "title": "Sprint 47 review", "date": _day(-15), "start": "11:00",
     "scope": "acme", "kind": "review", "summary": "Demoed the new search. Stakeholders want filters next.", "notes": "- Search demo went well"},
    {"id": f"acme/meetings/{_day(-22)}-vendor-call", "title": "Call with the payment provider", "date": _day(-22), "start": "08:30",
     "scope": "acme", "kind": "other", "summary": "", "notes": "- Fees drop at 10k transactions a month\n- Sandbox keys by email"},
]

KIND_TITLES = {"standup": "Stand-up", "refinement": "Refinement", "planning": "Planning", "retrospective": "Retrospective",
               "review": "Review", "alignment": "Alignment", "oneOnOne": "1:1", "other": "Other"}

TRANSCRIPT = [
    ("14:02", "Mads", "Okay, let's start with the checkout numbers."),
    ("14:02", "Sam", "Conversion is up four percent since Apple Pay went to beta."),
    ("14:03", "Kim", "The iPad cart still jumps when you rotate it."),
    ("14:03", "Mads", "Let's make that a bug for this sprint."),
    ("14:04", "Sam", "And passkeys?"),
    ("14:04", "Mads", "Next sprint. We need the backend first."),
    ("14:05", "Kim", "I'll write up the rotation steps after this."),
    ("14:05", "Sam", "Can someone check the receipts email too? It still says Beta in the subject."),
    ("14:06", "Mads", "Good catch. Add it to the list."),
]

MAC = {
    "meeting": SYNC, "title": "Checkout sync", "stage": "live", "transcribing": True,
    "notes": "## Notes\n- Conversion **up 4%** since Apple Pay beta\n- iPad cart jumps on rotation: bug this sprint\n- Passkeys next sprint",
    "started": _iso(6),
}

PROPOSALS = [
    {"id": "followups/ipad-rotation", "section": "followups", "title": "Write up the iPad cart rotation bug",
     "summary": "Kim, by Friday", "tags": [], "fields": {"owner": "Kim", "due": _day(4)}},
    {"id": "decisions/passkeys-next", "section": "decisions", "title": "Passkeys move to the next sprint",
     "summary": "The backend comes first.", "tags": ["checkout"], "fields": {}},
]

PHONE = {}


def _mac_status():
    if not MAC:
        return {}
    out = dict(MAC)
    out["lines"] = len(TRANSCRIPT)
    out["transcript"] = [{"time": t, "speaker": s, "text": x} for t, s, x in TRANSCRIPT[-40:]]
    if MAC.get("stage") == "review":
        out["proposals"] = PROPOSALS
    return out


def _events():
    today, tomorrow = _day(0), _day(1)
    live = MAC.get("stage") == "live" and MAC.get("meeting") == SYNC
    return [
        {"id": SYNC, "title": "Checkout sync", "scope": "acme", "date": today, "start": "14:00",
         "end": "14:30", "attendees": ["Mads", "Sam", "Kim", "Ana", "Jonas", "Priya", "Lee", "Noor"], "online": True,
         "status": "live" if live else "review" if MAC.get("stage") == "review" else "scheduled", "open": bool(MAC)},
        {"id": "e-design", "title": "Design review with the brand agency about the new cart and checkout flow",
         "scope": "acme", "date": today, "start": "16:00", "end": "17:00", "attendees": ["Sam"], "online": False,
         "status": "prepared", "open": False},
        {"id": "e-planning", "title": "Sprint planning", "scope": "acme", "date": tomorrow, "start": "10:00", "end": "11:30",
         "attendees": [], "online": True, "status": "scheduled", "open": False},
    ]


def _preview(n):
    text = n.get("summary") or n.get("notes") or ""
    lines = [l.strip().lstrip("#-* ").replace("**", "") for l in text.splitlines()]
    return " · ".join([l for l in lines if l][:3])[:240]


def _note(n):
    return {**n, "kindTitle": KIND_TITLES.get(n["kind"], n["kind"]), "preview": _preview(n)}


def _notes(p):
    scope, q = p.get("scope"), (p.get("query") or "").lower()
    frm = p.get("from")
    to = p.get("to") or frm
    found = [n for n in NOTES if (n.get("summary") or n.get("notes"))
             and (not scope or n["scope"].startswith(scope))
             and (not frm or frm <= n["date"] <= to)
             and (not q or q in (n["title"] + n["summary"] + n["notes"]).lower())]
    found.sort(key=lambda n: (n["date"], n.get("start", "")), reverse=True)
    kinds = [{"key": k, "title": t, "count": sum(1 for n in found if n["kind"] == k)} for k, t in KIND_TITLES.items()]
    kinds = [k for k in kinds if k["count"]]
    if p.get("kind"):
        found = [n for n in found if n["kind"] == p["kind"]]
    limit = int(p.get("limit") or 300)
    return {"kinds": kinds, "notes": [_note(n) for n in found[:limit]], "total": len(found)}


def _review_for(mid):
    if mid == MAC.get("meeting") and MAC.get("stage") == "review" and mid not in REVIEWS:
        REVIEWS[mid] = {
            "summary": {"id": "summary", "text": "Conversion is up 4% since the Apple Pay beta. The iPad cart bug goes in this sprint; passkeys next.",
                        "accepted": True},
            "parts": [{"id": "part:0", "title": "Receipts email", "text": "The receipts email still says Beta in its subject.", "accepted": True}],
            "proposals": [dict(p, project="acme", reason="From the meeting's notes.", fromTranscript=False, accepted=True) for p in PROPOSALS],
            "keepTranscript": True, "looking": False}
    return REVIEWS.get(mid)


def _meeting(mid):
    if mid == MAC.get("meeting") and mid not in DETAILS:
        stage = MAC.get("stage", "live")
        return {"title": MAC["title"], "state": "live" if stage == "live" else "summarising" if stage == "summarizing" else "done",
                "stage": stage, "summary": "", "notes": MAC.get("notes", ""),
                "transcript": [{"time": t, "speaker": s, "text": x} for t, s, x in TRANSCRIPT], "review": _review_for(mid)}
    d = DETAILS.get(mid)
    if d is None:
        return None
    out = dict(d)
    if d.get("stage") == "review":
        out["review"] = _review_for(mid)
    return out


def _review_item(r, item):
    if r.get("summary") and r["summary"]["id"] == item:
        return r["summary"]
    return next((x for x in r["parts"] + r["proposals"] if x["id"] == item), None)


def _file(mid, keep):
    r = _review_for(mid) or {}
    summary = "\n\n".join(([r["summary"]["text"]] if r.get("summary", {}).get("accepted") else [])
                           + [f"**{x['title']}:** {x['text']}" for x in r.get("parts", []) if x["accepted"]])
    kept = sum(1 for x in r.get("proposals", []) if x["accepted"])
    title = (DETAILS.get(mid) or {}).get("title") or MAC.get("title", "Meeting")
    d = DETAILS.setdefault(mid, {"title": title, "notes": MAC.get("notes", ""),
                                 "transcript": [{"time": t, "speaker": s, "text": x} for t, s, x in TRANSCRIPT]})
    d.update({"state": "done", "stage": "filed", "summary": summary})
    if not keep:
        d["transcript"] = []
    REVIEWS.pop(mid, None)
    if mid == MAC.get("meeting") or not any(e["id"] == mid for e in DAYS.get(0, [])):
        if mid not in [e["id"] for es in DAYS.values() for e in es]:
            DAYS.setdefault(0, []).append({"id": mid, "section": "meetings", "scope": "acme", "title": title, "summary": "", "tags": [],
                                           "fields": {"start": "14:00", "end": "14:30", "status": "filed"}})
    date = mid.split("/")[-1][:10]
    if not any(n["id"] == mid for n in NOTES):
        NOTES.insert(0, {"id": mid, "title": title, "date": date if date[:4].isdigit() else _day(0), "start": "11:00",
                         "scope": mid.split("/")[0], "kind": "review" if "review" in mid else "other", "summary": summary, "notes": d.get("notes", "")})
    for e in DAYS.get(0, []):
        if e["id"] == mid:
            e["fields"]["status"] = "filed"
            e["summary"] = summary[:120]
    if mid == MAC.get("meeting"):
        MAC.clear()
    return kept


def _changed(meeting, state):
    return lambda: {"meeting": meeting, "state": state}


def _act(name, p):
    """(result, events) for a meeting action, or None."""
    if name == "meetings.list":
        try:
            y, m, d = (int(x) for x in (p.get("day") or _day(0)).split("-"))
            offset = round((time.mktime((y, m, d, 12, 0, 0, 0, 0, -1)) - time.mktime(time.strptime(_day(0) + " 12", "%Y-%m-%d %H"))) / 86400)
        except ValueError:
            return {"status": "failed", "speech": "That isn't a day."}, []
        entries = DAYS.get(offset, [])
        return {"status": "done", "speech": f"{len(entries)} meetings.", "data": {"entries": entries}}, []
    if name == "calendar.upcoming":
        ev = _events()
        return {"status": "done", "speech": "", "data": {"events": ev, "next": ev[0]["id"]}}, []
    if name == "meeting.mac.status":
        return {"status": "done", "speech": "" if MAC else "No meeting is open on the Mac.", "data": _mac_status()}, []
    if name == "meeting.mac.start":
        if MAC.get("stage") == "live":
            return {"status": "failed", "speech": "A meeting is already running on the Mac."}, []
        ev = next((e for e in _events() if e["id"] == p.get("event")), None)
        title = ev["title"] if ev else (p.get("title") or time.strftime("Quick chat %H:%M"))
        mid = ev["id"] if ev else "meetings/quick-" + time.strftime("%H%M")
        MAC.clear()
        MAC.update({"meeting": mid, "title": title, "stage": "live", "transcribing": p.get("transcribe", True) is not False,
                    "notes": "", "started": _iso(0)})
        return ({"status": "done", "speech": f"Started {title} on the Mac. Tell everyone it's being transcribed.",
                 "data": {"meeting": mid, "title": title, "transcribing": MAC["transcribing"]}},
                [(0.3, "meeting.changed", _changed(mid, "live"))])
    if name == "meeting.mac.note":
        if not MAC:
            return {"status": "failed", "speech": "No meeting is open on the Mac."}, []
        MAC["notes"] = (MAC.get("notes", "") + "\n- " + p.get("text", "")).strip()
        return {"status": "done", "speech": "Added the note.", "data": {"meeting": MAC["meeting"]}}, [(0.2, "meeting.changed", _changed(MAC["meeting"], "live"))]
    if name == "meeting.mac.transcribe":
        if not MAC:
            return {"status": "failed", "speech": "No meeting is open on the Mac."}, []
        MAC["transcribing"] = bool(p.get("on"))
        return ({"status": "done", "speech": "Transcribing." if MAC["transcribing"] else "Paused the transcription.",
                 "data": {"transcribing": MAC["transcribing"]}}, [(0.2, "meeting.changed", _changed(MAC["meeting"], "live"))])
    if name == "meeting.mac.stop":
        if not p.get("_confirmed"):
            return {"status": "needs_confirmation", "speech": f"End {MAC.get('title', 'the meeting')} on the Mac and write its summary?",
                    "token": "tok-meeting.mac.stop"}, []
        if not MAC:
            return {"status": "failed", "speech": "No meeting is open on the Mac."}, []
        MAC["stage"] = "summarizing"
        MAC["transcribing"] = False
        mid = MAC["meeting"]

        def ready():
            MAC["stage"] = "review"
            return {"meeting": mid, "state": "review"}
        return ({"status": "done", "speech": "Stopped. The Mac is writing the summary.", "data": {"meeting": mid, "stage": "summarizing"}},
                [(0.2, "meeting.changed", _changed(mid, "summarizing")), (4, "meeting.changed", ready)])
    if name == "meeting.mac.file":
        if MAC.get("stage") != "review":
            return {"status": "failed", "speech": "There's nothing to file yet."}, []
        mid, title = MAC["meeting"], MAC["title"]
        DAYS.setdefault(0, []).append({"id": mid, "section": "meetings", "scope": "acme", "title": title,
                                       "summary": "Conversion up; iPad bug this sprint; passkeys next.", "tags": [],
                                       "fields": {"start": "14:00", "end": "14:30", "status": "filed"}})
        DETAILS[mid] = {"title": title, "state": "done", "summary": "Conversion is up 4% since the Apple Pay beta. The iPad cart bug goes in this sprint; passkeys next.",
                        "notes": MAC.get("notes", ""), "transcript": [{"speaker": s, "text": x} for _, s, x in TRANSCRIPT]}
        MAC.clear()
        return ({"status": "done", "speech": f"Filed {title}: the summary and 2 proposals.", "data": {"meeting": mid}},
                [(0.2, "meeting.changed", _changed(mid, "filed")), (0.3, "index.changed", {})])
    if name == "app.show":
        return {"status": "done", "speech": "Showing it on the Mac.", "data": {}}, []
    return None


def answer(method, p):
    if method == "action.run":
        return _act(p.get("name"), p.get("params") or {})
    if method == "action.confirm" and p.get("token") == "tok-meeting.mac.stop":
        return _act("meeting.mac.stop", {"_confirmed": True})
    if method == "meeting.start":
        mid = "meetings/phone-" + time.strftime("%H%M%S")
        PHONE.clear()
        PHONE.update({"meeting": mid, "title": p.get("title") or time.strftime("Meeting %H:%M"), "lines": [], "notes": []})
        DETAILS[mid] = {"title": PHONE["title"], "state": "live", "summary": "", "notes": "", "transcript": []}
        return {"meeting": mid}, []
    if method in ("meeting.line", "meeting.note"):
        mid = p.get("meeting")
        if mid not in DETAILS:
            raise fixtures.Failure("not_found", "That meeting isn't open on the Mac.")
        d = DETAILS[mid]
        if method == "meeting.line":
            d["transcript"].append({"speaker": p.get("speaker", "Room"), "text": p.get("text", "")})
        else:
            d["notes"] = (d["notes"] + "\n- " + p.get("text", "")).strip()
        return {"added": True}, [(0.1, "meeting.changed", _changed(mid, "live"))]
    if method == "meeting.stop":
        mid = p.get("meeting")
        if mid not in DETAILS:
            raise fixtures.Failure("not_found", "That meeting isn't open on the Mac.")
        DETAILS[mid]["state"] = "summarising"

        def done():
            DETAILS[mid]["state"] = "done"
            DETAILS[mid]["summary"] = "A pretend summary of what the room said."
            return {"meeting": mid, "state": "done"}
        return {"stopped": True}, [(3, "meeting.changed", done)]
    if method == "meeting.get":
        d = _meeting(p.get("meeting"))
        if d is None:
            raise fixtures.Failure("not_found", "No such meeting.")
        return d, []
    if method == "meetings.notes":
        return _notes(p), []
    if method == "meeting.notes.save":
        n = next((x for x in NOTES if x["id"] == p.get("id")), None)
        if n is None:
            d = DETAILS.get(p.get("id"))
            if d is None:
                raise fixtures.Failure("not_found", "No such meeting.")
            n = {"id": p["id"], "title": d["title"], "date": _day(0), "scope": p["id"].split("/")[0], "kind": "other", "summary": "", "notes": ""}
            NOTES.insert(0, n)
        if p.get("summary") is None and p.get("notes") is None:
            raise fixtures.Failure("bad_params", "Send a summary or notes.")
        for k in ("summary", "notes"):
            if p.get(k) is not None:
                n[k] = p[k]
                if n["id"] in DETAILS:
                    DETAILS[n["id"]][k] = p[k]
        return {"saved": True, "note": _note(n)}, [(0.2, "index.changed", {})]
    if method in ("meeting.review.set", "meeting.review.edit", "meeting.review.ask", "meeting.file"):
        mid = p.get("meeting")
        r = _review_for(mid)
        if r is None:
            raise fixtures.Failure("not_found", "That meeting isn't waiting for review.")
        if method == "meeting.review.set":
            x = _review_item(r, p.get("item"))
            if x is None:
                raise fixtures.Failure("not_found", "No such suggestion.")
            x["accepted"] = bool(p.get("accept"))
            return {"accepted": x["accepted"]}, [(0.1, "meeting.changed", _changed(mid, "review"))]
        if method == "meeting.review.edit":
            x = _review_item(r, p.get("item"))
            if x is None:
                raise fixtures.Failure("not_found", "No such suggestion.")
            for k in ("title", "summary"):
                if p.get(k) is not None:
                    x[k] = p[k]
            if p.get("text") is not None:
                x["text" if "text" in x else "summary"] = p["text"]
            return {"saved": True}, [(0.1, "meeting.changed", _changed(mid, "review"))]
        if method == "meeting.review.ask":
            r["looking"] = True

            def found():
                r["looking"] = False
                r["proposals"].append({"id": f"acme/inbox/look-{len(r['proposals'])}", "project": "acme", "section": "followups",
                                       "title": "Ask finance about " + (p.get("text") or "it")[:60], "summary": "Raised near the end.",
                                       "reason": "From the transcript.", "fromTranscript": True, "accepted": True})
                r["reply"] = "1 new suggestion: a follow-up."
                return {"meeting": mid, "state": "review"}
            return {"asked": True}, [(0.1, "meeting.changed", _changed(mid, "review")), (3, "meeting.changed", found)]
        kept = _file(mid, p.get("keepTranscript", True) is not False)
        return {"filing": True}, [(1, "meeting.changed", _changed(mid, "filed")), (1.2, "index.changed", {})]
    if method == "entry.get" and ("/meetings/" in str(p.get("id", "")) or str(p.get("id", "")).startswith("e-")):
        title = next((e["title"] for e in _events() if e["id"] == p.get("id")), "Meeting")
        return {"id": p["id"], "frontmatter": {"title": title}, "body": "**Agenda**\n- Walk through the new cart\n- Agree on the drawer on iPad"}, []
    return None
