"""Fake Mac answers for the Test screen: targets, builds, their logs and fixes, and preview files (invented)."""
import base64
import os
import subprocess
import tempfile
import time

_PNG = {}
_NOW = time.time()


def _png(color):
    if color not in _PNG:
        path = os.path.join(tempfile.gettempdir(), f"fake-mac-{color}.png")
        if not os.path.exists(path):
            subprocess.run(["magick", "-size", "390x240", f"xc:{color}", "-fill", "white", "-pointsize", "28",
                            "-gravity", "center", "-annotate", "0", "Checkout", path], capture_output=True)
        _PNG[color] = base64.b64encode(open(path, "rb").read()).decode() if os.path.exists(path) else ""
    return _PNG[color]


_LINK = "itms-services://?action=download-manifest&url=https://mac.example.ts.net/mindwheel/{}/manifest.plist"

DELIVERIES = [
    {"id": "d5", "scope": "acme-ios", "target": "ios", "kind": "url", "title": "Acme iOS (ad hoc)", "platform": "ios", "state": "failed",
     "message": "The build failed. CheckoutView.swift:88: Cannot find 'ApplePayButton' in scope", "hasLog": True, "session": "b1",
     "number": 5, "created": _NOW - 600,
     "diagnosis": {"title": "The code doesn't compile", "detail": "CheckoutView.swift uses ApplePayButton, which isn't in the project yet.",
                   "fixes": ["retry"]}},
    {"id": "d1", "scope": "acme-ios", "target": "ios", "kind": "url", "title": "Acme iOS (ad hoc)", "platform": "ios", "state": "sent",
     "url": _LINK.format("d1"), "hasLog": True, "number": 4, "created": _NOW - 86400 * 2, "versionName": "1.4.0", "versionCode": "52"},
    {"id": "d0", "scope": "acme-ios", "target": "ios", "kind": "url", "title": "Acme iOS (ad hoc)", "platform": "ios", "state": "failed",
     "message": "xcodebuild stopped answering.", "hasLog": True, "number": 3, "created": _NOW - 86400 * 3,
     "fix": {"session": "b7", "title": "Fix the iOS build", "state": "fixed", "next": "d1"},
     "diagnosis": {"title": "Another build is in the way", "detail": "An Xcode build from earlier still holds the build folder.",
                   "fixes": ["repair", "retry", "restart"]}},
    {"id": "d2", "scope": "acme-ios", "target": "testflight", "kind": "testflight", "title": "Acme iOS 1.4 (TestFlight)", "platform": "ios",
     "state": "building", "step": "Uploading to App Store Connect", "hasLog": True, "number": 2, "created": _NOW - 240},
    {"id": "d3", "scope": "acme-web", "target": "web", "kind": "preview", "title": "Acme web preview", "state": "sent", "number": 7,
     "created": _NOW - 3600, "hasLog": True},
    {"id": "d4", "scope": "acme", "target": "android", "kind": "apk", "title": "Acme Android", "platform": "android", "state": "sent"},
]

TARGETS = [
    {"id": "ios", "type": "ios", "kind": "url", "title": "Acme iOS", "method": "iosLink", "methodTitle": "Install link over Tailscale", "ready": True,
     "checklist": [{"id": "xcode", "title": "Xcode 26", "status": "ok"}, {"id": "ts", "title": "Tailscale HTTPS", "status": "ok"}]},
    {"id": "testflight", "type": "ios", "kind": "testflight", "title": "Acme iOS for TestFlight", "method": "testflight",
     "methodTitle": "TestFlight", "ready": True, "working": {"step": "Uploading to App Store Connect", "since": _NOW - 240},
     "checklist": [{"id": "asc", "title": "App Store Connect key", "status": "ok"}]},
    {"id": "web", "type": "web", "kind": "preview", "title": "Acme web", "method": "preview", "methodTitle": "Preview page", "ready": True,
     "checklist": []},
    {"id": "site", "type": "web", "kind": "url", "title": "Acme web on the Mac", "method": "devServer", "methodTitle": "Dev server", "ready": False,
     "checklist": [{"id": "node", "title": "Node 22", "status": "missing", "help": "Install it with Homebrew: brew install node."},
                   {"id": "ts", "title": "Tailscale HTTPS", "status": "missing", "required": False}]},
    {"id": "android", "type": "android", "kind": "apk", "title": "Acme Android", "ready": True, "checklist": []},
]

LOG = """** BUILD START **
CompileSwift normal arm64 Checkout/CheckoutView.swift
Checkout/CheckoutView.swift:88:13: error: cannot find 'ApplePayButton' in scope
            ApplePayButton(action: pay)
            ^~~~~~~~~~~~~~
CompileSwift normal arm64 Checkout/CartView.swift
** BUILD FAILED **

The following build commands failed:
	CompileSwift normal arm64 Checkout/CheckoutView.swift (in target 'Acme' from project 'Acme')
(1 failure)"""


def _find(did):
    return next((d for d in DELIVERIES if d["id"] == did), None)


def _test_action(name, p):
    if name == "test.deliver":
        target = next((t for t in TARGETS if t["id"] == p.get("target")), None)
        if target is None:
            return {"status": "failed", "speech": "There's nothing to build by that name."}, []
        number = 1 + max((d.get("number", 0) for d in DELIVERIES if d["target"] == target["id"]), default=0)
        did = f"d{int(time.time())}"
        d = {"id": did, "scope": p.get("scope") or "acme-ios", "target": target["id"], "kind": target["kind"], "title": target["title"],
             "platform": "ios" if target["type"] == "ios" else None, "state": "building", "step": "Compiling", "hasLog": True,
             "number": number, "created": time.time(), "session": p.get("session")}
        DELIVERIES.insert(0, d)

        def ready():
            d["state"], d["step"] = "sent", None
            if target["kind"] == "url":
                d["url"] = _LINK.format(did)
            return {k: v for k, v in d.items() if v is not None}
        return {"status": "done", "speech": f"Building {target['title']}. Test shows it when it's ready.", "data": {"id": did, "kind": target["kind"]}}, \
            [(8.0, "test.delivery", ready)]
    if name == "test.stop":
        building = next((d for d in DELIVERIES if d["target"] == p.get("target") and d.get("state") == "building"), None)
        for t in TARGETS:
            if t["id"] == p.get("target"):
                t.pop("working", None)
        if building:
            building.update(state="failed", message="You stopped it.", step=None)
        return {"status": "done", "speech": "Stopped the build.", "data": {}}, []
    if name == "test.repair":
        return {"status": "done", "speech": "Stopped one build that hung and read the Mac's tools again. Build again.", "data": {}}, []
    if name == "test.check":
        return {"status": "done", "speech": "Checked the Mac again.", "data": {}}, []
    if name == "test.detect":
        return {"status": "done", "speech": "Found 3 things to test.", "data": {}}, []
    return None


def answer(method, p):
    if method == "action.run" and str(p.get("name", "")).startswith("test."):
        return _test_action(p.get("name"), p.get("params") or {})
    if method == "review.list":
        return {"cards": []}, []
    if method == "test.status":
        return {"targets": TARGETS, "compatibility": {"checked": True, "good": False,
                                                      "findings": [{"title": "Node isn't installed", "detail": "The web dev server needs Node 22.",
                                                                    "canStill": "previews", "cannot": "run the dev server"}]},
                "deliveries": [{k: v for k, v in d.items() if v is not None} for d in DELIVERIES]}, []
    if method == "test.sources":
        return {"local": {"branch": "main", "latest": True, "title": "The latest main"},
                "sessions": [{"id": "b1", "title": "#4211 Apple Pay in checkout", "branch": "feature/4211-apple-pay"},
                             {"id": "b3", "title": "#4198 Cart badge shows the wrong count after removing an item from a long cart",
                              "branch": "feature/team/4198-cart-badge-wrong-count"}]}, []
    if method == "test.log":
        d = _find(p.get("delivery"))
        if d is None:
            return {"log": "", "live": False}, []
        if d.get("state") == "building":
            return {"log": "** BUILD START **\nCompileSwift normal arm64 Checkout/CheckoutView.swift\n", "live": True}, []
        if d.get("state") == "failed":
            return {"log": LOG, "firstError": "CheckoutView.swift:88:13: error: cannot find 'ApplePayButton' in scope", "live": False}, []
        return {"log": "** BUILD SUCCEEDED **", "live": False}, []
    if method == "test.fix":
        d = _find(p.get("delivery"))
        if d is None:
            return {"session": "", "speech": "That build is gone."}, []
        new = bool(p.get("new")) or not d.get("session")
        sid = "b9" if new else d["session"]
        d["fix"] = {"session": sid, "title": "Fix the iOS build" if new else "#4211 Apple Pay in checkout", "state": "working"}
        return {"session": sid, "title": d["fix"]["title"], "continued": not new,
                "speech": f"Asked “{d['fix']['title']}” to fix it. When it's done, the new version comes here."}, []
    if method == "test.remove":
        d = _find(p.get("delivery"))
        if d:
            DELIVERIES.remove(d)
        return {"removed": True}, [(0.2, "test.removed", {"id": p.get("delivery")})]
    if method == "preview.get":
        path = p.get("path", "")
        if path.endswith(".png"):
            return {"mime": "image/png", "base64": _png("#1F3A6E" if "after" in path else "#888888")}, []
        html = "<html><head><meta name=viewport content='width=device-width'></head><body style='font-family:-apple-system;padding:20px'><h1>Acme preview</h1><p>Served by the Mac through preview.get.</p><img src='after.png' width=300></body></html>"
        return {"mime": "text/html", "base64": base64.b64encode(html.encode()).decode()}, []
    return None
