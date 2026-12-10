"""Made-up answers for the dashboards: facts waiting for approval in every scope, and pull requests to review."""

PENDING = [
    {"id": "acme/inbox/2026-12-08-fact-postgres", "title": "Orders are stored in Postgres 16", "scope": "acme", "kind": "new",
     "text": "The order service writes to **Postgres 16**; the cache is Redis.", "reason": "Said in the checkout sync on Monday.",
     "proposedBy": "Session “Plan the checkout redesign”"},
    {"id": "acme-ios/inbox/2026-12-07-fact-ios17", "title": "The iOS app supports iOS 18 and later", "scope": "acme-ios", "kind": "change",
     "text": "Raise the minimum to iOS 18.", "reason": "The release notes for 3.2 say so.",
     "updates": "acme-ios/facts/2026-10-02-ios-17", "updatesTitle": "The iOS app supports iOS 17 and later",
     "question": "Is iOS 18 the new minimum?"},
    {"id": "home/inbox/2026-12-06-fact-boiler", "title": "The boiler is serviced every October", "scope": "home", "kind": "new"},
]

REVIEWS = [
    {"id": 812, "title": "Add order history filters", "repo": "shop-web", "url": "https://example.com/pr/812", "author": "Sam Hill",
     "draft": False, "required": True, "project": "Acme"},
]


def answer(method, p):
    if method == "facts.pending":
        return {"entries": PENDING}, []
    if method == "facts.decide":
        fact = next((f for f in PENDING if f["id"] == p.get("id")), None)
        if fact is None:
            return None, []
        PENDING.remove(fact)
        approve = p.get("decision") == "approve"
        if fact["kind"] == "change":
            message = f"Updated “{fact['updatesTitle']}”." if approve else f"Kept “{fact['updatesTitle']}” as it was."
        else:
            message = f"Added “{fact['title']}” to the facts." if approve else f"Dropped “{fact['title']}”."
        return {"done": True, "message": message}, [(0.2, "index.changed", {})]
    return None, []


def run_action(name, p):
    if name == "prs.reviews":
        return {"status": "done", "speech": "One pull request waits for your review.", "data": {"reviews": REVIEWS}}
    return None
