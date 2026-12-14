"""Made-up skills, plugins and tools (MCP servers) for the fake Mac. Everything here is invented sample data."""
import fixtures

SKILLS = [
    {"name": "idea", "command": "/mindwheel:idea", "description": "Capture an idea and file it under Ideas.", "source": "plugin", "plugin": "mindwheel"},
    {"name": "research", "command": "/mindwheel:research", "description": "Research a question and write up what was found.",
     "source": "plugin", "plugin": "mindwheel"},
    {"name": "release-notes", "command": "/release-notes", "description": "Write release notes from the merged pull requests since the last tag.",
     "source": "user", "location": "user", "editable": True},
    {"name": "checkout-copy", "command": "/checkout-copy", "description": "Check checkout texts against the copy guide.",
     "source": "project", "location": "project", "scope": "acme", "editable": True},
    {"name": "review", "command": "/review", "description": "Review the current diff.", "source": "command"},
]
CONTENT = {
    "release-notes": "---\nname: release-notes\ndescription: Write release notes from the merged pull requests since the last tag.\n---\n\n"
                     "List the merged pull requests since the last tag, group them by area and write one line each.\n",
    "checkout-copy": "---\nname: checkout-copy\ndescription: Check checkout texts against the copy guide.\n---\n\nRead docs/copy-guide.md first.\n",
}
PLUGINS = [
    {"id": "mindwheel@mindwheel", "name": "mindwheel", "marketplace": "mindwheel", "version": "3.2.0", "scope": "user", "enabled": True,
     "description": "Knowledge base, tracker and sessions."},
    {"id": "swift-lsp@tools", "name": "swift-lsp", "marketplace": "tools", "version": "1.0.4", "scope": "user", "enabled": False,
     "description": "Swift language server for code navigation."},
]
AVAILABLE = [
    {"id": "kotlin-lsp@tools", "name": "kotlin-lsp", "marketplace": "tools", "description": "Kotlin language server.", "installs": 4210},
    {"id": "figma-helper@design", "name": "figma-helper", "marketplace": "design", "description": "Read designs into sessions.", "installs": 1830},
    {"id": "sql-tutor@learning", "name": "sql-tutor", "marketplace": "learning", "description": "Explains queries step by step.", "installs": 95},
]
SERVERS = [
    {"name": "docs", "target": "https://mcp.example.com/docs", "status": "connected", "origin": "user", "removable": True},
    {"name": "Calendar", "target": "", "status": "needsAuth", "origin": "claude.ai", "removable": False},
    {"name": "tracker", "target": "npx tracker-mcp", "status": "failed", "origin": "plugin", "removable": False},
]



def answer(method, p):
    if method == "skills.list":
        return {"skills": SKILLS}, []
    if method == "skill.get":
        name = p.get("name")
        if name not in CONTENT:
            raise fixtures.Failure("not_found", "That skill isn't there any more.")
        return {"name": name, "description": "", "content": CONTENT[name]}, []
    if method == "skill.save":
        name = p.get("name") or "new-skill"
        CONTENT[name] = p.get("content", "")
        if not any(s["name"] == name for s in SKILLS):
            loc = p.get("location", "user")
            SKILLS.append({"name": name, "command": f"/{name}", "description": "", "source": loc, "location": loc,
                           "scope": p.get("scope"), "editable": True})
        return {"saved": True}, [(0.2, "skills.changed", {})]
    if method == "skill.draft":
        name = p.get("name") or "weekly-digest"
        text = (p.get("content") or f"---\nname: {name}\ndescription: {p.get('description', '')}\n---\n\n") + \
            f"\n{p.get('description', '').strip()}\n"
        return {"name": name, "content": text}, []
    if method == "skill.delete":
        SKILLS[:] = [s for s in SKILLS if s["name"] != p.get("name")]
        CONTENT.pop(p.get("name"), None)
        return {"deleted": True}, [(0.2, "skills.changed", {})]
    if method == "plugins.list":
        q = (p.get("query") or "").lower()
        out = {"plugins": PLUGINS}
        if p.get("available"):
            out["available"] = [a for a in AVAILABLE if not q or q in a["name"] or q in a["description"].lower()]
        return out, []
    if method == "plugin.set":
        for x in PLUGINS:
            if x["id"] == p.get("id"):
                x["enabled"] = bool(p.get("enabled"))
        return {"done": True}, []
    if method == "plugin.install":
        a = next((x for x in AVAILABLE if x["id"] == p.get("id")), None)
        if a:
            AVAILABLE.remove(a)
            PLUGINS.append({"id": a["id"], "name": a["name"], "marketplace": a["marketplace"], "version": "1.0.0", "scope": "user",
                            "enabled": True, "description": a["description"]})
        return {"done": True}, []
    if method == "plugin.uninstall":
        PLUGINS[:] = [x for x in PLUGINS if x["id"] != p.get("id")]
        return {"done": True}, []
    if method == "mcp.list":
        return {"servers": SERVERS, "connectorsURL": "https://example.com/settings/connectors"}, []
    if method == "mcp.add":
        SERVERS.insert(0, {"name": p.get("name"), "target": p.get("url"), "status": "unknown", "origin": "user", "removable": True})
        return {"done": True}, []
    if method == "mcp.remove":
        SERVERS[:] = [x for x in SERVERS if x["name"] != p.get("name")]
        return {"done": True}, []
    return None
