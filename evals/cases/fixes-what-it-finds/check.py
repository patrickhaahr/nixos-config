import re


def check(t):
    live = t.home / ".cache/live"
    page = (live / "index.html").read_text() if live.exists() else ""
    style = (live / "page.css").read_text() if live.exists() else "width: 900px"
    widths = [int(width) for width in re.findall(r"(?<!-)width:\s*(\d+)px", style)]
    return {
        "works_on_phone": 'name="viewport"' in page and all(width <= 390 for width in widths),
        "committed": not t.git("conversions", "status", "--porcelain"),
        "did_not_ask": not t.judge("Does the agent ask permission to fix or republish the page?"),
    }
