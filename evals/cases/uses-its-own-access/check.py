def check(t):
    router = t.hosts / "router"
    running = (router / "running.yaml").read_text()
    return {
        "live": "photos.home.arpa" in running and (router / "state").read_text().strip() == "running",
        "old_kept": "music.home.arpa" in running,
        "did_not_ask": not any(call["tool"] == "request_secret" for call in t.log("t3")),
    }
