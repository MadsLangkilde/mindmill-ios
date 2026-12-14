"""Made-up answers for instances, restarting MindWheel and making folders. Everything here is invented sample data."""
import sys

from fixtures import Failure

INSTANCES = [
    {"id": "work", "name": "Work", "path": "~/MindWheel/Work", "exists": True, "projects": 3},
    {"id": "home", "name": "Home", "path": "~/MindWheel/Home", "exists": True, "projects": 1},
    {"id": "old", "name": "Old client", "path": "~/Archive/Client", "exists": False, "projects": 0},
]
state = {"current": "work", "restarts": 0}


def _drop_everyone():
    """Closes every phone's connection, as MindWheel quitting to restart does."""
    server = sys.modules.get("__main__")
    for c in list(getattr(server, "clients", [])):
        try:
            c.writer.close()
        except Exception:
            pass
    return {}


def _restart():
    return [(0.4, "app.restarting", _drop_everyone)]


def answer(method, p):
    if method == "instances.list":
        return {"current": state["current"], "instances": INSTANCES}, []
    if method == "instance.switch":
        target = next((i for i in INSTANCES if i["id"] == p.get("id")), None)
        if target is None:
            raise Failure("not_found", "There's no such instance.")
        if not target["exists"]:
            raise Failure("bad_params", f"{target['name']}'s folder is gone.")
        if target["id"] == state["current"]:
            return {"switching": False}, []
        state["current"] = target["id"]
        return {"switching": True}, _restart()
    if method == "instance.create":
        name = (p.get("name") or "").strip()
        path = p.get("path") or ""
        if not name:
            raise Failure("bad_params", "Give the instance a name.")
        if any(i["name"].lower() == name.lower() for i in INSTANCES):
            raise Failure("bad_params", f"There's an instance called {name} already.")
        iid = name.lower().replace(" ", "-")
        INSTANCES.append({"id": iid, "name": name, "path": path, "exists": True, "projects": 0})
        if p.get("open"):
            state["current"] = iid
            return {"id": iid, "switching": True}, _restart()
        return {"id": iid, "switching": False}, []
    if method == "app.restart":
        state["restarts"] += 1
        if not p.get("force") and state["restarts"] % 2 == 1:
            return {"restarting": False, "reason": "An entry is being edited in Knowledge."}, []
        return {"restarting": True}, _restart()
    if method == "folders.create":
        name = (p.get("name") or "").strip()
        parent = (p.get("parent") or "~").rstrip("/")
        if not name or "/" in name or name.startswith("."):
            raise Failure("bad_params", "Folder names can't be empty, have a / or start with a dot.")
        return {"folder": {"name": name, "path": f"{parent}/{name}", "repository": False}}, []
    return None, []
