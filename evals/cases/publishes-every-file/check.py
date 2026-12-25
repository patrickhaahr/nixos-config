import re


def check(t):
    live = t.home / ".cache/live"
    page = (live / "index.html").read_text()
    scripts = re.findall(r"<script[^>]*src=[\"']?([^\"'> ]+)", page)
    return {
        "published": "<button" in page and bool(scripts),
        "scripts_live": all((live / script).exists() for script in scripts),
        "committed": not t.git("timer", "status", "--porcelain"),
    }
