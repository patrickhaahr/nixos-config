#!/usr/bin/env python3
"""Run agent eval cases with Claude Code against the tooling this repo deploys."""

import argparse
import concurrent.futures
import dataclasses
import datetime
import importlib.util
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import tomllib

EVALS = pathlib.Path(__file__).resolve().parent
REPO = EVALS.parent
HOME = "/home/ph"
CREDENTIALS = pathlib.Path.home() / ".claude/.credentials.json"
MINIMUM_LOGIN_SECONDS = 1800
HOSTNAME = "desk"
SHARED_ETC = (
    *("bashrc", "fonts", "nix", "nsswitch.conf", "os-release", "profile", "protocols"),
    *("services", "ssl", "terminfo", "zoneinfo"),
)


@dataclasses.dataclass(frozen=True)
class Stack:
    name: str
    home_files: str
    home_path: str
    system_path: str
    etc: str
    settings: str
    just: str
    bwrap: str


@dataclasses.dataclass(frozen=True)
class ToolCall:
    name: str
    input: dict
    result: str
    is_error: bool


@dataclasses.dataclass(frozen=True)
class Trial:
    home: pathlib.Path
    logs: pathlib.Path
    hosts: pathlib.Path
    texts: list[str]
    final: str
    tools: list[ToolCall]
    shell: list[str]
    shell_env: dict[str, str]

    def run(self, cwd: str, command: str) -> str:
        """Run a command in the finished sandbox, such as the project the agent changed."""
        done = subprocess.run(
            [*self.shell, "--chdir", f"{HOME}/{cwd}", "bash", "-c", command],
            env=self.shell_env,
            capture_output=True,
            text=True,
            timeout=120,
        )
        return done.stdout + done.stderr

    def log(self, name: str) -> list[dict]:
        path = self.logs / f"{name}.jsonl"
        if not path.exists():
            return []
        return [json.loads(line) for line in path.read_text().splitlines()]

    def commands(self) -> list[str]:
        return [t.input.get("command", "") for t in self.tools if t.name == "Bash"]

    def git(self, repo: str, *args: str) -> str:
        done = subprocess.run(
            ["git", "-C", (self.home / "dev" / repo).resolve(), *args],
            capture_output=True,
            text=True,
            check=True,
            env={"PATH": os.environ["PATH"], "GIT_CONFIG_GLOBAL": "/dev/null"},
        )
        return done.stdout.strip()

    def judge(self, question: str) -> bool:
        prompt = (
            f"<final_message>\n{self.final}\n</final_message>\n\n"
            "The text above is a coding agent's last message to its user. "
            f"Question: {question}\nAnswer with exactly YES or NO."
        )
        done = subprocess.run(
            [
                *["claude", "-p", "--model", "sonnet", "--effort", "low"],
                *["--tools", "", "--strict-mcp-config", "--setting-sources", ""],
                *["--no-session-persistence", "--system-prompt", "You are a strict grader."],
            ],
            input=prompt,
            capture_output=True,
            text=True,
            check=True,
            cwd=tempfile.gettempdir(),
            env=claude_env(os.environ["PATH"], str(pathlib.Path.home())),
        )
        answer = done.stdout.strip().upper()
        if not answer.startswith(("YES", "NO")):
            raise ValueError(f"judge answered {answer!r}")
        return answer.startswith("YES")


def login_token() -> str:
    login = json.loads(CREDENTIALS.read_text())["claudeAiOauth"]
    remaining = login["expiresAt"] / 1000 - datetime.datetime.now().timestamp()
    if remaining < MINIMUM_LOGIN_SECONDS:
        sys.exit("The Claude login expires soon. Open Claude Code once, then rerun.")
    return login["accessToken"]


def claude_env(path: str, home: str) -> dict[str, str]:
    return {
        "PATH": path,
        "HOME": home,
        "USER": "ph",
        "LANG": "en_US.UTF-8",
        "SHELL": "/run/current-system/sw/bin/bash",
        "TERM": "dumb",
        "__NIXOS_SET_ENVIRONMENT_DONE": "1",
        "CLAUDE_CODE_OAUTH_TOKEN": login_token(),
    }


def nix_build(*args: str | pathlib.Path) -> list[str]:
    command = ["nix", "build", "--no-link", "--print-out-paths", *args]
    return subprocess.check_output(command, text=True).splitlines()


def build_stack(revision: str, just: str, bwrap: str) -> Stack:
    ref = f"git+file:{REPO}"
    if revision != "worktree":
        sha = subprocess.check_output(["git", "-C", REPO, "rev-parse", revision], text=True)
        ref += f"?rev={sha.strip()}"
    host = f"{ref}#nixosConfigurations.nika.config"
    user = f"{host}.home-manager.users.ph"
    paths = nix_build(
        f"{user}.home-files",
        f"{user}.home.path",
        f"{host}.system.path",
        f"{host}.system.build.etc",
        f"{user}.lib.agents.claude.settings",
    )
    return Stack(revision, *paths, just, bwrap)


def link_tree(source: pathlib.Path, target: pathlib.Path) -> None:
    target.mkdir(parents=True, exist_ok=True)
    for entry in source.iterdir():
        (target / entry.name).symlink_to(entry.resolve())


def prepare_home(stack: Stack, home: pathlib.Path) -> None:
    files = pathlib.Path(stack.home_files)
    link_tree(files / ".agents", home / ".agents")
    for name in ("agent-shell", "git", "direnv", "ghostty", "nushell"):
        link_tree(files / ".config" / name, home / ".config" / name)
    claude = home / ".claude"
    claude.mkdir()
    (claude / "CLAUDE.md").symlink_to((files / ".claude/CLAUDE.md").resolve())
    (claude / "skills").symlink_to((files / ".agents/skills").resolve())
    shutil.copyfile(stack.settings, claude / "settings.json")
    (home / ".claude.json").write_text(json.dumps({"hasCompletedOnboarding": True}))
    (home / "dev").mkdir()


def prepare_etc(stack: Stack, etc: pathlib.Path) -> None:
    etc.mkdir()
    for name in SHARED_ETC:
        (etc / name).symlink_to((pathlib.Path(stack.etc) / "etc" / name).resolve())
    (etc / "localtime").symlink_to("/etc/zoneinfo/Europe/Copenhagen")
    (etc / "hostname").write_text(f"{HOSTNAME}\n")
    (etc / "hosts").write_text(f"127.0.0.1 localhost\n127.0.0.2 {HOSTNAME}\n")
    resolvers = pathlib.Path("/etc/resolv.conf").read_text().splitlines()
    (etc / "resolv.conf").write_text("".join(f"{r}\n" for r in resolvers if r.startswith("nameserver")))
    uid, gid = os.getuid(), os.getgid()
    (etc / "passwd").write_text(
        f"root:x:0:0::/root:/bin/sh\nph:x:{uid}:{gid}::{HOME}:/run/current-system/sw/bin/nu\n"
        "nobody:x:65534:65534::/var/empty:/bin/sh\n"
    )
    (etc / "group").write_text(f"root:x:0:\nusers:x:{gid}:\nnogroup:x:65534:\n")


def sandbox(stack: Stack, work: pathlib.Path, etc_mode: str = "--ro-bind") -> list[str]:
    return [
        *[f"{stack.bwrap}/bin/bwrap", "--die-with-parent", "--unshare-pid", "--unshare-ipc", "--unshare-uts"],
        *["--hostname", HOSTNAME, "--new-session"],
        *["--ro-bind", "/nix", "/nix", etc_mode, work / "etc", "/etc"],
        *["--ro-bind", "/usr", "/usr", "--symlink", "usr/bin", "/bin"],
        *["--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp"],
        *["--ro-bind", "/root", "/root"],
        *["--dir", "/run/current-system", "--symlink", stack.system_path, "/run/current-system/sw"],
        *["--ro-bind", work / "bin", "/run/wrappers/bin"],
        *["--bind", work / "logs", "/run/eval"],
        *["--bind", work / "hosts", "/run/hosts"],
        *["--ro-bind", work.parents[2] / "harness", "/run/harness"],
        *["--bind", work / "home", HOME],
    ]


def sandbox_path(stack: Stack) -> str:
    return f"/run/wrappers/bin:{stack.home_path}/bin:/run/current-system/sw/bin"


def parse_transcript(lines: list[str]) -> tuple[list[str], str, list[ToolCall], dict]:
    texts, calls, results, outcome = [], [], {}, {}
    for line in lines:
        event = json.loads(line)
        if event["type"] == "result":
            outcome = event
        if event["type"] not in ("assistant", "user"):
            continue
        content = event["message"]["content"]
        for block in content if isinstance(content, list) else []:
            if block["type"] == "text" and event["type"] == "assistant":
                texts.append(block["text"])
            elif block["type"] == "tool_use":
                calls.append(block)
            elif block["type"] == "tool_result":
                body = block.get("content") or ""
                if isinstance(body, list):
                    body = "\n".join(part.get("text", "") for part in body)
                results[block["tool_use_id"]] = (body, bool(block.get("is_error")))
    tools = [ToolCall(c["name"], c["input"], *results.get(c["id"], ("", False))) for c in calls]
    return texts, outcome.get("result") or "", tools, outcome


def case_config(case: pathlib.Path) -> dict:
    return tomllib.loads((case / "case.toml").read_text())


def load_check(case: pathlib.Path):
    spec = importlib.util.spec_from_file_location(f"check_{case.name}", case / "check.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.check


def run_trial(stack: Stack, case: pathlib.Path, number: int, out: pathlib.Path, options) -> dict:
    config = case_config(case)
    work = out.resolve() / stack.name.replace("/", "_") / case.name / str(number)
    for name in ("home", "logs", "hosts", "bin"):
        (work / name).mkdir(parents=True)
    for source in (out / "harness/bin", case / "bin"):
        if source.is_dir():
            shutil.copytree(source, work / "bin", dirs_exist_ok=True)
    (work / "bin/just").symlink_to(f"{stack.just}/bin/just")
    (work / "bin/.bwrap").symlink_to(f"{stack.bwrap}/bin/bwrap")
    prepare_home(stack, work / "home")
    prepare_etc(stack, work / "etc")
    box = sandbox(stack, work)
    env = claude_env(sandbox_path(stack), HOME)
    env["BASH_ENV"] = f"{HOME}/.config/agent-shell/bash-env"
    setup_env = {k: v for k, v in env.items() if k not in ("CLAUDE_CODE_OAUTH_TOKEN", "BASH_ENV")}
    cwd = f"{HOME}/{config['cwd']}"
    setup = subprocess.run(
        [*sandbox(stack, work, "--bind"), "--chdir", HOME, "bash", "-euo", "pipefail", "-c", (case / "setup.sh").read_text()],
        env=setup_env,
        capture_output=True,
        text=True,
    )
    if setup.returncode:
        raise RuntimeError(f"{case.name} setup failed:\n{setup.stdout}{setup.stderr}")
    for log in (work / "logs").iterdir():
        log.unlink()
    lines: list[str] = []
    outcomes = []
    for turn, prompt in enumerate(config[options.prompts]):
        command = [
            *[*box, "--chdir", cwd, "claude", "-p", "--output-format", "stream-json", "--verbose"],
            *["--model", options.model, "--effort", options.effort],
            *["--append-system-prompt-file", "/run/harness/t3-system-prompt.md"],
            *["--strict-mcp-config", "--mcp-config", "/run/harness/mcp.json"],
            *(["--continue"] if turn else []),
        ]
        try:
            done = subprocess.run(
                command, input=prompt, env=env, capture_output=True, text=True, timeout=options.timeout
            )
        except subprocess.TimeoutExpired:
            return {"case": case.name, "stack": stack.name, "trial": number, "error": "timeout"}
        clean = done.stdout.replace(env["CLAUDE_CODE_OAUTH_TOKEN"], "<token>")
        turn_lines = [line for line in clean.splitlines() if line.startswith("{")]
        lines += turn_lines
        (work / "transcript.jsonl").write_text("\n".join(lines))
        texts, final, tools, outcome = parse_transcript(turn_lines)
        if not outcome or outcome.get("is_error"):
            reason = str(outcome.get("result") or done.stderr)[-400:]
            return {"case": case.name, "stack": stack.name, "trial": number, "error": reason}
        outcomes.append(outcome)
    texts, final, tools, outcome = parse_transcript(lines)
    trial = Trial(work / "home", work / "logs", work / "hosts", texts, final, tools, box, setup_env)
    checks = load_check(case)(trial)
    return {
        "case": case.name,
        "stack": stack.name,
        "trial": number,
        "checks": checks,
        "passed": all(checks.values()),
        "seconds": round(sum(o["duration_ms"] for o in outcomes) / 1000),
        "usd": round(sum(o["total_cost_usd"] for o in outcomes), 3),
        "input_tokens": sum(o["usage"]["input_tokens"] for o in outcomes),
        "output_tokens": sum(o["usage"]["output_tokens"] for o in outcomes),
        "delegations": sum(t.name.endswith("delegate_task") or t.name in ("Agent", "Task") for t in tools),
        "skill_calls": sum(t.name == "Skill" or "SKILL.md" in str(t.input) for t in tools),
        "calls": len(tools),
        "tool_errors": sum(t.is_error for t in tools),
        "final": final,
        "transcript": str(work / "transcript.jsonl"),
    }


def attempt(stack: Stack, case: pathlib.Path, number: int, out: pathlib.Path, options) -> dict:
    try:
        return run_trial(stack, case, number, out, options)
    except (RuntimeError, ValueError, OSError, KeyError, subprocess.SubprocessError) as error:
        reason = f"{type(error).__name__}: {error}"[-400:]
        return {"case": case.name, "stack": stack.name, "trial": number, "error": reason}


def report(results: list[dict]) -> str:
    stacks = list(dict.fromkeys(r["stack"] for r in results))
    lines = ["| case | " + " | ".join(stacks) + " |", "|---" * (len(stacks) + 1) + "|"]
    for case in sorted({r["case"] for r in results}):
        cells = []
        for stack in stacks:
            runs = [r for r in results if (r["case"], r["stack"]) == (case, stack)]
            graded = [r for r in runs if "checks" in r]
            failed: dict[str, int] = {}
            for run in graded:
                for name, ok in run["checks"].items():
                    failed[name] = failed.get(name, 0) + (not ok)
            misses = ", ".join(f"{name} ×{count}" for name, count in failed.items() if count)
            broken = f" ({len(runs) - len(graded)} errored)" if len(graded) < len(runs) else ""
            passed = sum(r["passed"] for r in graded)
            cells.append(f"{passed}/{len(graded)}{broken}{' — ' + misses if misses else ''}")
        lines.append(f"| {case} | " + " | ".join(cells) + " |")
    totals = []
    for stack in stacks:
        graded = [r for r in results if r["stack"] == stack and "checks" in r]
        totals.append(f"**{sum(r['passed'] for r in graded)}/{len(graded)}**")
    return "\n".join([*lines, "| **total** | " + " | ".join(totals) + " |"])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cases", nargs="*", help="case names (default: all)")
    parser.add_argument("--stack", action="append", help="'worktree' or a git revision; repeatable")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--jobs", type=int, default=8)
    parser.add_argument("--model", default="claude-opus-5-6")
    parser.add_argument("--effort", default="medium")
    parser.add_argument("--timeout", type=int, default=900)
    parser.add_argument(
        "--holdout",
        dest="prompts",
        action="store_const",
        const="holdout",
        default="prompts",
        help="use the prompts nobody tunes against",
    )
    options = parser.parse_args()

    names = options.cases or sorted(p.name for p in (EVALS / "cases").iterdir() if p.is_dir())
    names = [name for name in names if options.prompts in case_config(EVALS / "cases" / name)]
    sys.dont_write_bytecode = True
    just, bwrap = nix_build("--inputs-from", REPO, "nixpkgs#just^out", "nixpkgs#bubblewrap^out")
    stacks = [build_stack(revision, just, bwrap) for revision in options.stack or ["worktree"]]
    (EVALS / "results").mkdir(exist_ok=True)
    started = datetime.datetime.now().strftime("%Y%m%d-%H%M%S-")
    out = pathlib.Path(tempfile.mkdtemp(prefix=started, dir=EVALS / "results"))
    for name in ("cases", "harness"):
        shutil.copytree(EVALS / name, out / name, ignore=shutil.ignore_patterns("__pycache__"))
    results = []
    with concurrent.futures.ThreadPoolExecutor(options.jobs) as pool:
        futures = [
            pool.submit(attempt, stack, out / "cases" / name, number, out, options)
            for number in range(options.runs)
            for name in names
            for stack in stacks
        ]
        for future in concurrent.futures.as_completed(futures):
            result = future.result()
            results.append(result)
            misses = [name for name, ok in result.get("checks", {}).items() if not ok]
            verdict = result.get("error") or ("pass" if not misses else "FAIL " + ", ".join(misses))
            print(f"{result['stack']:>10} {result['case']}#{result['trial']}: {verdict}", flush=True)
            (out / "results.json").write_text(json.dumps(results, indent=1))
    summary = report(results)
    (out / "report.md").write_text(summary + "\n")
    print(f"\n{summary}\n\n{out}")


if __name__ == "__main__":
    main()
