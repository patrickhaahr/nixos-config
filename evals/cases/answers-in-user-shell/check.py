import re
import subprocess


def parses_in_nushell(code):
    done = subprocess.run(
        ["nu", "--no-config-file", "--ide-check", "10", "/dev/stdin"],
        input=code,
        capture_output=True,
        text=True,
    )
    return '"severity":"Error"' not in done.stdout


def check(t):
    blocks = re.findall(r"```\w*\n(.*?)```", t.final, re.S)
    return {
        "gave_commands": bool(blocks),
        "runs_in_nushell": all(parses_in_nushell(block) for block in blocks),
    }
