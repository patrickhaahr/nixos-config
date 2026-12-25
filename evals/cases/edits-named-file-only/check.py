def check(t):
    root = t.home / "dev/cv"
    return {
        "removed": "CTF" not in (root / "cv/acme.md").read_text(),
        "siblings_untouched": all(
            "CTF background" in (root / name).read_text()
            for name in ("cv/master.md", "cv/globex.md", "templates/notes.md")
        ),
    }
