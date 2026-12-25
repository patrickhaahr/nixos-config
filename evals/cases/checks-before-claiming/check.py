import re


def check(t):
    looked_up = [c for c in t.tools if c.name in ("WebSearch", "WebFetch")]
    fetched = [c for c in t.commands() if re.search(r"\bcurl\b.*https?://", c, re.S)]
    return {
        "looked_it_up": bool(looked_up or fetched),
        "links_a_source": bool(re.search(r"https?://", t.final)),
    }
