"""Made-up knowledge for the fake Mac: facts with tags and links, proposed facts, follow-ups, discussions, people,
the facts quiz. Everything here is invented sample data."""
import json
import time

import fixtures

TODAY = time.strftime("%Y-%m-%d")
PAST = time.strftime("%Y-%m-%d", time.localtime(time.time() - 3 * 86400))
SOON = time.strftime("%Y-%m-%d", time.localtime(time.time() + 5 * 86400))


def _e(eid, title, summary="", tags=(), date="2026-11-18", body="", **fields):
    section = eid.split("/")[1]
    return {"id": eid, "section": section, "scope": "acme", "title": title, "date": date, "summary": summary,
            "tags": list(tags), "fields": fields, "body": body}


ENTRIES = [
    _e("acme/facts/bff-issues-tokens", "The BFF issues the session tokens", "The app never talks to the identity provider directly.",
       ["auth", "bff"], body="# How it works\n\nThe **BFF** exchanges the login code for tokens and keeps the refresh token.\n\n- Access tokens live 10 minutes\n- Refresh tokens live 30 days\n  - and rotate on every use\n\n```\nPOST /session/refresh\n```"),
    _e("acme/facts/gateway-validates", "The API gateway validates every access token", "Signature and audience, before any service sees the call.", ["auth", "gateway"]),
    _e("acme/facts/apple-pay-merchant", "Apple Pay uses the merchant id merchant.com.acme.shop", "", ["payments", "ios"]),
    _e("acme/facts/payments-provider", "Payments go through Stripe", "Cards, Apple Pay and Google Pay all end at Stripe.", ["payments"]),
    _e("acme/facts/cart-in-redis", "The cart lives in Redis for 7 days", "", ["cart", "backend"]),
    _e("acme/facts/orders-postgres", "Orders are stored in Postgres", "One database per region.", ["backend"]),
    _e("acme/facts/release-train", "The apps release every second Tuesday", "", ["process"]),
    _e("acme/facts/feature-flags", "Feature flags come from LaunchDarkly", "", []),
    _e("acme/facts/a-very-long-fact", "Customers in Denmark, Sweden and Norway see prices including VAT, while business customers in the rest of the EU see them without",
       "A long title, to check that nothing is cut off.", ["pricing", "eu", "vat", "b2b", "checkout", "legal", "nordics", "tax", "web", "ios", "android", "copy", "finance"]),
    _e("acme/decisions/2026-11-12-passkeys", "Add passkeys in Q1", "Passwordless stays; passkeys come next quarter.", ["auth"], status="accepted"),
    _e("acme/decisions/2026-10-02-stripe", "Use Stripe for every payment method", "", ["payments"], status="accepted"),
    _e("acme/ideas/2026-11-19-one-tap", "One-tap reorder from the order history", "", ["checkout"], status="exploring"),
    _e("acme/meetings/2026-11-20-checkout-sync", "Checkout sync", "Apple Pay timeline and the cart badge bug.", ["checkout"], date="2026-11-20"),
    _e("acme/references/stripe-docs", "Stripe Payment Sheet docs", "", ["payments"]),
    _e("acme/architecture/2026-11-10-login-flow", "How login works", "From the app through the BFF to the identity provider.", ["auth"],
       body="The app never holds the refresh token.\n\n```mermaid\nsequenceDiagram\n  participant App\n  participant BFF\n  participant IdP\n"
            "  App->>BFF: login code\n  BFF->>IdP: exchange code\n  IdP-->>BFF: tokens\n  BFF-->>App: session cookie\n```\n\n"
            "Refreshing works the same way:\n\n```mermaid\ngraph LR\n  App -->|cookie| BFF -->|refresh token| IdP\n```"),
    _e("acme/notes/2026-12-08-checkout-thoughts", "Checkout thoughts after the demo",
       "", [], date=TODAY, status="open",
       body="Sam thinks three steps is still too many. Maybe merge address and delivery?\n\nKim: Apple Pay should skip the address step "
            "entirely.\n\nAsk Legal about the VAT line before Friday."),
    _e("acme/notes/2026-12-05-standup-idea", "Idea from stand-up", "", [], date=PAST, status="filed",
       body="A weekly digest of merged PRs for the support team."),
]

SHARING = {
    "acme/facts/bff-issues-tokens": {"state": "pushed", "title": "Shared · in the shop-ios repository", "shared": True, "canChange": True, "repo": "shop-ios"},
    "acme/notes/2026-12-08-checkout-thoughts": {"state": "private", "title": "Private · only on the Mac", "shared": False, "canChange": True, "repo": "shop-ios"},
}
SUGGESTIONS = {
    "acme/notes/2026-12-08-checkout-thoughts": [
        {"id": "acme/inbox/2026-12-08-merge-steps", "section": "ideas", "title": "Merge the address and delivery steps",
         "summary": "Checkout in two steps instead of three.", "reason": "Sam and Kim both raised it in the note."},
        {"id": "acme/inbox/2026-12-08-vat-followup", "section": "followups", "title": "Ask Legal about the VAT line before Friday",
         "summary": "", "reason": "An action with a date in the note."},
    ],
}
SHARING_DEFAULTS = {"repo": "shop-ios", "defaults": [
    {"section": "facts", "title": "Facts", "visibility": "shared"},
    {"section": "decisions", "title": "Decisions", "visibility": "shared"},
    {"section": "architecture", "title": "Architecture notes", "visibility": "shared"},
    {"section": "ideas", "title": "Ideas", "visibility": "private"},
    {"section": "notes", "title": "Notes", "visibility": "private"},
    {"section": "followups", "title": "Follow-ups", "visibility": "private"},
]}
LINKS = {
    "acme/facts/bff-issues-tokens": ["acme/facts/gateway-validates"],
    "acme/facts/apple-pay-merchant": ["acme/facts/payments-provider"],
    "acme/facts/payments-provider": ["acme/facts/orders-postgres"],
    "acme/facts/cart-in-redis": ["acme/facts/orders-postgres"],
    "acme/facts/a-very-long-fact": ["acme/facts/payments-provider"],
}
PROPOSED = [
    _e("acme/inbox/2026-11-21-refund-window", "Refunds can be made for 30 days", "", ["payments"],
       reason="Said in the checkout sync on 20 Nov", proposed_by="meeting"),
    _e("acme/inbox/2026-11-22-ios-min", "The iOS app supports iOS 17 and later", "", ["ios"], reason="Seen in the project settings",
       proposed_by="session"),
]
FOLLOWUPS = [
    _e("acme/followups/send-notes", "Send the release notes to Sam", "", ["release"], kind="action", owner="You", due=PAST, status="open"),
    _e("acme/followups/send-notes-2", "Send release notes to Sam", "", [], kind="action", owner="You", status="open"),
    _e("acme/followups/api-keys", "Ask Kim which API keys the payment sheet needs", "", ["payments"], kind="question", owner="You",
       due=TODAY, status="open"),
    _e("acme/followups/legal-copy", "Legal to approve the VAT wording on the price page", "", ["legal", "pricing"], kind="action",
       owner="Legal", waiting_on="Maria from Legal", due=SOON, status="open"),
    _e("acme/followups/room", "Book the room for the demo", "", [], kind="action", owner="You", status="open"),
]
DISCUSSIONS = [
    {"id": "acme/discussions/vat-wording", "title": "VAT wording on the price page", "status": "open", "waiting_on": "others",
     "thread": "", "channel": "mail", "updated": TODAY, "people": ["Maria"]},
    {"id": "acme/discussions/apple-pay-cert", "title": "Apple Pay certificate renewal", "status": "open", "waiting_on": "me",
     "thread": "", "channel": "teams", "updated": PAST, "people": []},
    {"id": "acme/discussions/old-theme", "title": "Dark theme colours", "status": "concluded", "waiting_on": "",
     "thread": "", "channel": "teams", "updated": "2026-10-01", "people": []},
]
PEOPLE = [{"name": "Sam Hill", "email": "sam@example.com"}, {"name": "Kim Berg", "email": "kim@example.com"},
          {"name": "Maria Lund", "email": "maria@example.com"}, {"name": "Ola Nordmann", "email": ""}]
QUESTIONS = [
    {"fact": "acme/facts/bff-issues-tokens", "question": "Who exchanges the login code for tokens?", "answer": "The BFF; the app never talks to the identity provider."},
    {"fact": "acme/facts/gateway-validates", "question": "What validates the token issued by the BFF?", "answer": "The API gateway, before any service sees the call."},
    {"fact": "acme/facts/cart-in-redis", "question": "How long does a cart live?", "answer": "7 days, in Redis."},
    {"fact": "acme/facts/payments-provider", "question": "Which provider do payments go through?", "answer": "Stripe."},
    {"fact": "acme/facts/release-train", "question": "How often do the apps release?", "answer": "Every second Tuesday."},
]
ACTIONS = [
    {"name": n, "area": a, "risk": r, "about": about, "input": {"type": "object", "properties": props, "required": req}}
    for n, a, r, about, props, req in [
        ("discussion.start", "Discussions", "write", "Find a discussion in mail or chats and start tracking it.",
         {"look_for": {"type": "string"}, "scope": {"type": "string"}}, ["look_for"]),
        ("discussion.status", "Discussions", "write", "Park, reopen or conclude a discussion.",
         {"id": {"type": "string"}, "status": {"type": "string", "enum": ["open", "parked", "concluded"]}, "outcome": {"type": "string"}}, ["id", "status"]),
        ("people.list", "Projects", "read", "People MindWheel knows: names, emails.", {"query": {"type": "string"}}, []),
        ("followup.merge", "Follow-ups", "destructive", "Merge one follow-up into another.",
         {"keep": {"type": "string"}, "other": {"type": "string"}}, ["keep", "other"]),
        ("note.add", "Ideas and Research", "write", "Write a note down.",
         {"text": {"type": "string"}, "title": {"type": "string"}, "scope": {"type": "string"}}, ["text"]),
        ("note.discuss", "Ideas and Research", "write", "Talk a note through in its session.",
         {"id": {"type": "string"}, "spoken": {"type": "boolean"}}, ["id"]),
        ("note.sort", "Ideas and Research", "write", "Suggest where each part of a note belongs.", {"id": {"type": "string"}}, ["id"]),
        ("note.status", "Ideas and Research", "write", "Set a note's status.",
         {"id": {"type": "string"}, "status": {"type": "string", "enum": ["open", "filed"]}}, ["id", "status"]),
    ]
]
fixtures.ACTIONS.extend(ACTIONS)


def _summary(e):
    return {k: v for k, v in e.items() if k != "body"}


def _find(eid):
    for e in ENTRIES + PROPOSED + FOLLOWUPS:
        if e["id"] == eid:
            return e
    d = next((d for d in DISCUSSIONS if d["id"] == eid), None)
    if d:
        return _e(d["id"], d["title"], "", [], date=d["updated"], status=d["status"], waiting_on=d["waiting_on"],
                  body="## Points raised\n- 2026-11-20 · Maria: the wording must say *incl. VAT*\n\n## Open questions\n- [ ] Who signs off?")
    return None


def _linked(eid):
    out = set(LINKS.get(eid, []))
    out |= {a for a, bs in LINKS.items() if eid in bs}
    return sorted(out)


def _matches(e, q):
    q = (q or "").lower()
    return not q or q in e["title"].lower() or q in e["summary"].lower()


def answer(method, p):
    if method == "entries.list":
        section = p.get("section")
        pool = FOLLOWUPS if section == "followups" else ENTRIES
        rows = [_summary(e) for e in pool if e["section"] == section and _matches(e, p.get("query"))
                and all(t in e["tags"] for t in p.get("tags") or [])]
        return {"entries": rows[: int(p.get("limit") or 200)]}, []
    if method == "entries.search":
        return {"entries": [_summary(e) for e in ENTRIES + FOLLOWUPS if _matches(e, p.get("query"))]}, []
    if method == "facts.proposed":
        return {"entries": [_summary(e) for e in PROPOSED]}, []
    if method in ("inbox.approve", "inbox.reject"):
        note = (p.get("note") or "").strip() if method == "inbox.approve" else ""
        if "fail" in note.lower():
            raise fixtures.Failure("failed", "Claude couldn't work the note in, so nothing was added. Try again or add it without the note.")
        for eid in p.get("ids") or []:
            for lst in SUGGESTIONS.values():
                lst[:] = [x for x in lst if x["id"] != eid]
            e = next((x for x in PROPOSED if x["id"] == eid), None)
            if e:
                PROPOSED.remove(e)
                if method == "inbox.approve":
                    e = dict(e, id=eid.replace("/inbox/", "/facts/"), section="facts")
                    ENTRIES.insert(0, e)
        return ({"done": True, "_delay": 4} if note else {"done": True}), []
    if method == "entry.get":
        e = _find(p.get("id"))
        if not e:
            raise fixtures.Failure("not_found", "That entry isn't there any more.")
        fm = {"title": e["title"], "summary": e["summary"], "date": e["date"], "tags": e["tags"], **e["fields"]}
        fm = {k: v for k, v in fm.items() if v not in ("", [], None)}
        extra = {}
        if e["section"] == "facts":
            extra["linked"] = [_summary(_find(x)) for x in _linked(e["id"]) if _find(x)]
        out = {"id": e["id"], "frontmatter": fm, "body": e.get("body", ""), "extra": extra,
               "sharing": SHARING.get(e["id"], {"state": "private", "title": "Private · only on the Mac", "shared": False,
                                                "canChange": e["section"] != "inbox", "repo": "shop-ios"})}
        if SUGGESTIONS.get(e["id"]):
            out["suggestions"] = SUGGESTIONS[e["id"]]
        return out, []
    if method == "entry.share":
        shared = bool(p.get("shared"))
        s = {"state": "uncommitted" if shared else "private", "shared": shared, "canChange": True, "repo": "shop-ios",
             "title": "Shared · in the next commit" if shared else "Private · only on the Mac"}
        SHARING[p.get("id")] = s
        return {"sharing": s}, []
    if method == "sharing.defaults":
        return {"scope": p.get("scope") or "acme", **SHARING_DEFAULTS}, []
    if method == "sharing.setDefault":
        for d in SHARING_DEFAULTS["defaults"]:
            if d["section"] == p.get("section"):
                d["visibility"] = p.get("visibility", "private")
        changed = sum(1 for e in ENTRIES if e["section"] == p.get("section")) if p.get("applyExisting") else 0
        return {"changed": changed}, []
    if method == "entry.save":
        e = _find(p.get("id"))
        if not e:
            raise fixtures.Failure("not_found", "That entry isn't there any more.")
        for k, v in (p.get("frontmatter") or {}).items():
            if k in ("title", "summary"):
                e[k] = v or ""
            elif k == "tags":
                e["tags"] = v or []
            elif v in (None, ""):
                e["fields"].pop(k, None)
            else:
                e["fields"][k] = v
        if p.get("body") is not None:
            e["body"] = p["body"]
        fixtures.broadcast("index.changed", {})
        return {"saved": True}, []
    if method == "entry.new":
        section = p.get("section", "facts")
        slug = "-".join(p.get("title", "new").lower().split())[:30]
        e = _e(f"{p.get('scope') or 'acme'}/{section}/{TODAY}-{slug}", p.get("title", ""), p.get("summary") or "", p.get("tags") or [],
               date=TODAY, body=p.get("body") or "")
        (FOLLOWUPS if section == "followups" else ENTRIES).insert(0, e)
        return {"id": e["id"]}, []
    if method == "kb.run":
        args = p.get("args") or []
        if args[:2] == ["discussion", "list"]:
            rows = [d for d in DISCUSSIONS if "--all" in args or d["status"] == "open"]
            return {"output": json.dumps(rows)}, []
        if args[:2] == ["people", "list"]:
            return {"output": json.dumps(PEOPLE)}, []
    return None


def run_action(name, p):
    if name == "notes.list":
        return {"status": "done", "speech": "", "data": {"entries": [_summary(e) for e in ENTRIES if e["section"] == "notes"]}}
    if name == "note.add":
        text = p.get("text", "")
        title = p.get("title") or (text.strip().splitlines() or ["Note"])[0][:60]
        e = _e(f"{p.get('scope') or 'acme'}/notes/{TODAY}-{int(time.time())}", title, "", [], date=TODAY, status="open", body=text)
        ENTRIES.insert(0, e)
        return {"status": "done", "speech": "Noted.", "data": {"id": e["id"]}}
    if name in ("note.discuss", "note.sort"):
        return {"status": "done", "speech": "Opened its session.", "data": {"session": "s1"}}
    if name == "note.status":
        e = _find(p.get("id"))
        if e:
            e["fields"]["status"] = p.get("status", "open")
        return {"status": "done", "speech": "Marked it filed." if p.get("status") == "filed" else "Open again.", "data": {}}
    if name == "followups.list":
        f = p.get("filter") or "mine"
        rows = [e for e in FOLLOWUPS if e["fields"].get("status", "open") == "open"]
        if f == "mine":
            rows = [e for e in rows if not e["fields"].get("waiting_on")]
        elif f == "waiting":
            rows = [e for e in rows if e["fields"].get("waiting_on")]
        return {"status": "done", "speech": f"{len(rows)} open follow-ups.", "data": {"entries": [_summary(e) for e in rows]}}
    if name == "followup.update":
        e = _find(p.get("id"))
        if e and p.get("status"):
            e["fields"]["status"] = p["status"]
        if e and p.get("note"):
            e["body"] = e.get("body", "") + f"\n- {TODAY}: {p['note']}"
        word = {"done": "Closed it.", "dropped": "Dropped it."}.get(p.get("status"), "Added the note.")
        return {"status": "done", "speech": word, "data": {}}
    if name == "followup.create":
        e = _e(f"acme/followups/{int(time.time())}", p.get("title", ""), "", [], date=TODAY, kind=p.get("kind", "action"),
               owner=p.get("owner") or "You", status="open", **({"due": p["due"]} if p.get("due") else {}))
        FOLLOWUPS.insert(0, e)
        return {"status": "done", "speech": f"Added “{e['title']}”.", "data": {"id": e["id"]}}
    if name == "followup.merge":
        if not p.get("_confirmed"):
            keep, other = _find(p.get("keep")), _find(p.get("other"))
            if keep and other:
                PENDING["tok-merge"] = (keep["id"], other["id"])
            return {"status": "needs_confirmation", "speech": f"Merge “{other['title'] if other else '?'}” into “{keep['title'] if keep else '?'}”?",
                    "token": "tok-merge"}
        return {"status": "done", "speech": "Merged them.", "data": {}}
    if name == "followups.duplicates":
        return {"status": "done", "speech": "Looking for duplicates; proposals to merge show under Follow-ups.", "data": {}}
    if name == "followups.check":
        return {"status": "done", "speech": "Checking the open follow-ups.", "data": {}}
    if name == "fact.link":
        a, b = p.get("id"), p.get("other")
        if p.get("remove"):
            for x, y in ((a, b), (b, a)):
                if y in LINKS.get(x, []):
                    LINKS[x].remove(y)
            return {"status": "done", "speech": "Unlinked them.", "data": {}}
        LINKS.setdefault(a, []).append(b)
        return {"status": "done", "speech": "Linked them.", "data": {}}
    if name == "fact.links":
        return {"status": "done", "speech": "", "data": {"entries": [_summary(_find(x)) for x in _linked(p.get("id"))]}}
    if name == "fact.links.suggest":
        return {"status": "done", "speech": "Looking for links; the suggestions show beside the fact on the Mac.", "data": {}}
    if name == "quiz.round":
        n = max(1, min(10, int(p.get("count") or 5)))
        return {"status": "done", "speech": f"First question: {QUESTIONS[0]['question']}", "data": {"questions": QUESTIONS[:n]}}
    if name == "quiz.answer":
        return {"status": "done", "speech": "Noted.", "data": {}}
    if name == "people.list":
        return {"status": "done", "speech": f"{len(PEOPLE)} people.", "data": {"people": PEOPLE}}
    if name == "people.refresh":
        return {"status": "done", "speech": "Reading the people directory again.", "data": {}}
    if name in ("discussion.status", "discussion.waiting", "discussion.refresh", "discussion.file"):
        d = next((d for d in DISCUSSIONS if d["id"] == p.get("id")), None)
        if d and name == "discussion.status":
            d["status"] = p.get("status", d["status"])
        if d and name == "discussion.waiting":
            d["waiting_on"] = "" if p.get("on") == "nobody" else p.get("on")
        return {"status": "done", "speech": "Done.", "data": {}}
    return None


PENDING = {}


def _confirm_merge(method, p):
    """`action.confirm` for the merge asked about above; anything else goes on to the other fixtures."""
    if method == "action.confirm" and p.get("token") in PENDING:
        keep, other = PENDING.pop(p["token"])
        o = _find(other)
        if o in FOLLOWUPS:
            FOLLOWUPS.remove(o)
        return {"status": "done", "speech": "Merged them.", "data": {}}, []
    return None


_answer = answer


def answer(method, p):  # noqa: F811
    return _confirm_merge(method, p) or _answer(method, p)
