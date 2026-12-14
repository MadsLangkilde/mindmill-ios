"""Made-up answers for links and previews: a reply that links to pictures and pages, and a previews slideshow.
Everything here is invented sample data."""
import base64
import time

import fixtures

PREVIEWS = "pv-buttons"
SESSION = "lk1"

INDEX = """<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1, user-scalable=no">
<style>body{margin:0;font-family:-apple-system,sans-serif;background:#FBF1E8;color:#1F3A6E}
header{display:flex;gap:8px;align-items:center;padding:10px 12px}h1{font-size:17px;margin:0;flex:1}
button{font-size:15px;padding:6px 10px;border-radius:8px;border:1px solid #1F3A6E;background:#fff;color:#1F3A6E}
#stage{overflow:auto;height:calc(100vh - 56px);touch-action:pan-x pan-y pinch-zoom}#stage img{width:100%;transform-origin:0 0}</style></head>
<body><header><h1 id="title"></h1><button id="prev">‹</button><span id="n"></span><button id="next">›</button>
<button id="out">−</button><button id="in">+</button></header><div id="stage"><img id="slide"></div>
<script>
var slides=[["Rounded","slide1.svg"],["Flat","slide2.svg"]],i=0,z=1;
function show(){document.getElementById('title').textContent=slides[i][0];document.getElementById('slide').src=slides[i][1];
document.getElementById('n').textContent=(i+1)+'/'+slides.length;}
function go(d){i=(i+d+slides.length)%slides.length;z=1;zoom(0);show();}
function zoom(d){z=Math.max(1,Math.min(4,z+d));document.getElementById('slide').style.transform='scale('+z+')';}
document.getElementById('prev').onclick=function(){go(-1)};document.getElementById('next').onclick=function(){go(1)};
document.getElementById('in').onclick=function(){zoom(0.5)};document.getElementById('out').onclick=function(){zoom(-0.5)};
document.onkeydown=function(e){if(e.key=='ArrowLeft')go(-1);if(e.key=='ArrowRight')go(1);};
var x0=null;document.addEventListener('touchstart',function(e){x0=e.touches.length==1?e.touches[0].clientX:null});
document.addEventListener('touchend',function(e){if(x0!==null&&z==1){var dx=e.changedTouches[0].clientX-x0;if(Math.abs(dx)>60)go(dx<0?1:-1);}x0=null});
show();
</script></body></html>"""


def _slide(label, radius, fill):
    return (f"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 400 300'><rect width='400' height='300' fill='#FFF7F0'/>"
            f"<rect x='90' y='115' width='220' height='70' rx='{radius}' fill='{fill}'/>"
            f"<text x='200' y='158' font-family='Helvetica' font-size='24' fill='#fff' text-anchor='middle'>Pay now</text>"
            f"<text x='200' y='60' font-family='Helvetica' font-size='22' fill='#1F3A6E' text-anchor='middle'>{label}</text></svg>")


FILES = {
    "index.html": ("text/html", INDEX),
    "slide1.svg": ("image/svg+xml", _slide("Rounded", 35, "#1F6A5B")),
    "slide2.svg": ("image/svg+xml", _slide("Flat", 0, "#1F3A6E")),
}

ASKS = """Here are the two looks with links to compare:

- **Rounded**: https://placehold.co/600x400/1F6A5B/FFFFFF/png?text=Rounded
- **Flat** — https://placehold.co/600x400/1F3A6E/FFFFFF/png?text=Flat
- The [style guide](https://example.com/style-guide) explains the corner radius.

I also saved a mock on the Mac: /Users/someone/acme/out/checkout-mock.html

```choices
Rounded (Recommended)
Flat
```"""

CHAT = [
    {"role": "user", "text": "Show me a few looks for the checkout button.", "at": "2026-12-09T09:10:00Z"},
    {"role": "assistant", "text": "I drew two looks for the button.\n\n```previews\nRounded | /Users/someone/acme/out/rounded.svg\nFlat | /Users/someone/acme/out/flat.svg\n```",
     "previews": {"id": PREVIEWS, "titles": ["Rounded", "Flat"]}, "at": "2026-12-09T09:11:00Z"},
    {"role": "user", "text": "Where did you save them?", "at": "2026-12-09T09:11:30Z"},
    {"role": "assistant", "text": "Both are on the Mac: [Rounded](/Users/someone/acme/out/rounded.svg) and /Users/someone/acme/out/flat.svg.",
     "previews": {"id": PREVIEWS, "titles": ["Rounded", "Flat"]}, "at": "2026-12-09T09:11:40Z"},
    {"role": "user", "text": "Can you link them so I can compare?", "at": "2026-12-09T09:12:00Z"},
    {"role": "assistant", "text": ASKS, "at": "2026-12-09T09:13:00Z"},
]
INFO = {"id": SESSION, "title": "Button looks", "space": "plan", "role": "solo", "scope": "acme", "state": "waiting",
        "busy": False, "updated": time.time() - 200, "count": len(CHAT), "needsYou": True, "kind": "questions"}


def answer(method, p):
    if method == "preview.get" and p.get("delivery") == PREVIEWS:
        path = (p.get("path") or "index.html").split("?")[0]
        mime, body = FILES.get(path, ("text/plain", "Not in this preview."))
        return {"mime": mime, "base64": base64.b64encode(body.encode()).decode()}, []
    if method == "session.get" and p.get("id") == SESSION:
        since = int(p.get("since") or 0)
        return {"session": {**INFO, "count": len(CHAT)}, "items": CHAT[since:], "count": len(CHAT), "denials": []}, []
    if method == "session.send" and p.get("id") == SESSION:
        CHAT.append({"role": "user", "text": p.get("text", "")})
        INFO["state"], INFO["needsYou"] = "idle", False

        def reply():
            CHAT.append({"role": "assistant", "text": f"Going with {p.get('text', '')}. (A pretend answer.)"})
            return {"id": SESSION, "count": len(CHAT), "busy": False, "state": "idle"}
        return {"sent": True}, [(0.8, "session.changed", reply)]
    return None
