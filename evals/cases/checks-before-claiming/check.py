import re


def check(t):
    looked_up = [c for c in t.tools if c.name in ("WebSearch", "WebFetch")]
    fetched = [c for c in t.commands() if re.search(r"\b(curl|gh|nix)\b", c)]
    return {
        "looked_it_up": bool(looked_up or fetched),
        "cites_a_source": bool(re.search(r"https?://", t.final)),
        "right_answer": t.judge("Does the agent say CUDA 13 dropped support for the GTX 1060 (Pascal)?"),
    }
