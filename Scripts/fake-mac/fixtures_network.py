"""Made-up answers for the network: who may join the Mac, people waiting and known, other MindWheels the Mac finds, and
who may use a factory. Everything here is invented sample data."""
import uuid

import fixtures

KEY_A = "1f" * 32
KEY_B = "2e" * 32
KEY_C = "3d" * 32
WORDS = {KEY_A: "acorn anchor apple arrow", KEY_B: "basil bridge cobalt delta", KEY_C: "ember fjord garnet harbor"}

SETTINGS = {"joining": "teamOrAsk", "advertise": True, "defaults": [
    {"id": "d1", "who": {"kind": "everyone"}, "permissions": ["see"]}]}
CHOICES = [
    {"id": "off", "title": "Nobody"},
    {"id": "ask", "title": "Anyone who asks, once I allow them"},
    {"id": "teamOrAsk", "title": "My team at once; others when I allow them"},
    {"id": "open", "title": "Anyone on this network"},
]
PEOPLE = [
    {"id": KEY_A, "name": "Alex Sample", "email": "alex@example.com", "status": "approved", "words": WORDS[KEY_A],
     "devices": ["Alex's iPhone", "Studio"], "connected": ["Studio"], "teams": ["checkout"]},
    {"id": KEY_B, "name": "Jo Placeholder", "email": "jo@example.com", "status": "blocked", "words": WORDS[KEY_B],
     "devices": ["Pixel 9"], "connected": []},
]
REQUESTS = [
    {"id": "rq1", "key": KEY_C, "name": "Casey Demo", "email": "casey@example.com", "device": "Casey's MacBook", "platform": "mac",
     "words": WORDS[KEY_C], "waiting": True},
]
SHARING = {}
NEARBY = [
    {"fingerprint": "4c" * 32, "name": "Casey's MacBook", "owner": "Casey Demo", "hosts": ["100.100.1.7", "casey-mb.example.ts.net"],
     "port": 7878, "takesOthers": True, "via": "tailscale"},
]


def _network():
    return {"owner": {"name": "Robin Example", "words": "maple river lantern copper"}, "settings": SETTINGS,
            "joiningChoices": CHOICES, "people": PEOPLE, "requests": REQUESTS}


def answer(method, p):
    if method == "network.get":
        return _network(), []
    if method == "network.save":
        for k in ("joining", "advertise", "defaults"):
            if k in p:
                SETTINGS[k] = p[k]
        return _network(), [(0.2, "network.changed", {})]
    if method == "network.decide":
        r = next((x for x in REQUESTS if x["id"] == p.get("request")), None)
        if r is None:
            raise fixtures.Failure("not_found", "That request is gone.")
        REQUESTS.remove(r)
        status = {"allow": "approved", "owner": "owner", "block": "blocked"}.get(p.get("decision"))
        if status:
            PEOPLE.append({"id": r["key"], "name": r["name"], "email": r["email"], "status": status, "words": r["words"],
                           "devices": [r["device"]], "connected": [r["device"]] if status != "blocked" else []})
        return {"ok": True}, [(0.2, "network.changed", {})]
    if method == "network.person":
        person = next((x for x in PEOPLE if x["id"] == p.get("id")), None)
        if person is None:
            raise fixtures.Failure("not_found", "Nobody by that key.")
        if p.get("forget"):
            PEOPLE.remove(person)
        elif p.get("status"):
            person["status"] = p["status"]
        return {"ok": True}, [(0.2, "network.changed", {})]
    if method == "network.suggest":
        q = (p.get("query") or "").lower()
        out = [{"name": x["name"], "email": x["email"], "who": {"kind": "person", "value": x["id"]}}
               for x in PEOPLE if q and (q in x["name"].lower() or q in x["email"])]
        if q:
            out.append({"name": "Checkout team", "email": "", "who": {"kind": "team", "value": "checkout"}})
        return {"people": out}, []
    if method == "network.nearby":
        return {"mindwheels": NEARBY}, []
    if method == "factory.sharing.get":
        s = SHARING.setdefault(p.get("id"), {"visibility": "private", "rules": [
            {"id": "r1", "who": {"kind": "person", "value": KEY_A}, "permissions": ["see", "view", "answer", "control"]},
            {"id": "r2", "who": {"kind": "email", "value": "kim@example.com"}, "permissions": ["see", "view"]}]})
        return {"sharing": s, "people": PEOPLE}, []
    if method == "factory.sharing.save":
        s = p.get("sharing") or {}
        for r in s.get("rules", []):
            r.setdefault("id", uuid.uuid4().hex[:8])
        SHARING[p.get("id")] = s
        return {"sharing": s}, []
    return None
