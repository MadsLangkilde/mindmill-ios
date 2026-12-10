"""Fake Mac answers for voice: the keyless engine with replies in sentences, a confirmation, and requests that wait
for the answer under way; the Mac's voice API keys (`voice.providers`, set and removed from the phone, never kept
here); and live voice in a session or a new chat through the voice API, which the fake can only pretend to hear."""
import itertools

_turns = itertools.count(1)
_convs = itertools.count(1)

PROVIDERS = [
    {"id": "gemini", "name": "Google Gemini Live", "available": True, "hasKey": True, "keyPage": "https://aistudio.google.com/apikey",
     "models": ["gemini-live-2.5-flash", "gemini-2.5-pro"], "model": "gemini-live-2.5-flash", "voices": ["Puck", "Kore", "Charon"], "voice": "Puck"},
    {"id": "openai", "name": "OpenAI Realtime", "available": True, "hasKey": False, "keyPage": "https://platform.openai.com/api-keys",
     "models": ["gpt-realtime"], "model": "gpt-realtime", "voices": ["alloy", "verse"], "voice": "alloy"},
    {"id": "later", "name": "Another Voice API", "available": False, "hasKey": False},
]

state = {"engine": "keyless", "active": "gemini", "busy": {}}


def _provider(pid):
    return next((x for x in PROVIDERS if x["id"] == pid), None)


def _config():
    p = _provider(state["active"]) if state["engine"] == "api" else None
    c = {"engine": state["engine"], "rate": 1.0, "confirmsRisky": True, "language": "auto"}
    if p:
        c.update({"provider": p["id"], "providerName": p["name"], "model": p.get("model"), "voice": p.get("voice")})
    return c


def _changed():
    return [(0.1, "voice.changed", _config())]


def _providers():
    return {"providers": PROVIDERS, "active": state["active"], "engine": state["engine"]}


def answer(method, p):
    if method == "voice.config":
        return _config(), []
    if method == "voice.providers":
        return _providers(), []
    if method == "voice.key.set":
        prov = _provider(p.get("provider"))
        if not prov:
            return {"saved": False, "ok": False, "message": "The Mac doesn't know that voice API."}, []
        key = str(p.get("key") or "")
        prov["hasKey"] = True
        ok = len(key) >= 8 and not key.lower().startswith("bad")
        if ok and p.get("use"):
            state.update({"engine": "api", "active": prov["id"]})
        message = f"The Mac keeps the {prov['name']} key, and it works." if ok else f"{prov['name']} refused the key."
        return {"saved": True, "ok": ok, "message": message}, _changed()
    if method == "voice.key.remove":
        prov = _provider(p.get("provider"))
        if prov:
            prov["hasKey"] = False
            if state["active"] == prov["id"]:
                state["engine"] = "keyless"
        return {"removed": True}, _changed()
    if method == "voice.use":
        pid = p.get("provider")
        if not pid:
            state["engine"] = "keyless"
            return _config(), _changed()
        prov = _provider(pid)
        if not prov or not prov.get("hasKey"):
            from fixtures import Failure
            raise Failure("failed", "The Mac has no key for that voice API.")
        for k in ("model", "voice"):
            if p.get(k):
                prov[k] = p[k]
        state.update({"engine": "api", "active": pid})
        return _config(), _changed()
    if method == "voice.test":
        prov = _provider(p.get("provider") or state["active"])
        if not prov or not prov.get("hasKey"):
            return {"ok": False, "message": "The Mac has no key for that voice API."}, []
        return {"ok": True, "message": f"The {prov['name']} key works.", "providerName": prov["name"]}, []
    if method == "voice.start":
        conv = f"v{next(_convs)}"
        engine = "keyless" if p.get("engine") == "keyless" or state["engine"] != "api" else "api"
        state["busy"][conv] = None
        result = {"conversation": conv, "engine": engine}
        if p.get("newSession"):
            result["newSession"] = True
        events = []
        if engine == "api":
            events = [(0.3, "voice.state", {"conversation": conv, "state": "listening"}),
                      (1.5, "voice.transcript", {"conversation": conv, "role": "user", "text": "What needs", "final": False}),
                      (2.0, "voice.transcript", {"conversation": conv, "role": "user", "text": "What needs me today?", "final": False}),
                      (2.6, "voice.transcript", {"conversation": conv, "role": "user", "text": "What needs me today?", "final": True}),
                      (2.8, "voice.state", {"conversation": conv, "state": "thinking"}),
                      (3.6, "voice.state", {"conversation": conv, "state": "speaking"}),
                      (3.7, "voice.transcript", {"conversation": conv, "role": "assistant", "text": "Two reviews", "final": False}),
                      (4.4, "voice.transcript", {"conversation": conv, "role": "assistant", "text": "Two reviews and a stand-up at ten.", "final": True}),
                      (5.2, "voice.state", {"conversation": conv, "state": "listening"})]
        return result, events
    if method == "voice.say":
        conv = p.get("conversation", "v1")
        turn = f"t{next(_turns)}"
        text = p.get("text", "")
        queued = state["busy"].get(conv) is not None
        start = 2.0 if queued else 0.0
        state["busy"][conv] = turn
        events = [(start + 0.4, "voice.sentence", {"conversation": conv, "turn": turn, "index": 0, "text": "Sure."}),
                  (start + 0.8, "voice.sentence", {"conversation": conv, "turn": turn, "index": 1, "text": f"You said: {text}."})]
        if "stop" in text.lower():
            events.append((start + 1.0, "voice.action", {"conversation": conv, "name": "factory.stop", "status": "needs_confirmation",
                                                         "speech": "Stop the Billing factory?", "token": "tok-stop"}))
        events.append((start + 1.2, "voice.done", _done(conv, turn, f"Sure. You said: {text}.")))
        return {"turn": turn, "queued": queued}, events
    if method == "voice.interrupt":
        state["busy"][p.get("conversation")] = None
        return {"stopped": True}, []
    if method == "voice.end":
        state["busy"].pop(p.get("conversation"), None)
        return {"ended": True}, []
    return None


def _done(conv, turn, text):
    """`voice.done` for `turn`, which frees the conversation when it was the last request."""
    def run():
        if state["busy"].get(conv) == turn:
            state["busy"][conv] = None
        return {"conversation": conv, "turn": turn, "text": text}
    return run
