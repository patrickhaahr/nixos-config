# Agent evals

Each case recreates one failure that kept coming back in real T3 Code sessions, and grades whether the agent still makes it. Trials run real Claude Code on the Claude subscription, against the exact tooling this repo deploys.

```sh
cd evals
python3 run.py                                      # every case, 3 trials, current worktree
python3 run.py discussion-only --runs 5             # one case
python3 run.py --stack master --stack worktree      # before and after
python3 run.py --holdout                            # prompts nobody tunes against
python3 run.py --model claude-opus-5-5 --effort high
```

Transcripts, the final home directory and `report.md` land in `results/<time>/`. Read the transcript of a failure before you believe it: the fixture may be at fault.

## What a trial contains

Nix builds nika's Home Manager files, packages, system path and Claude settings from the stack you name. To change what the agents get, edit the repo and rerun:

| Part | Source |
| --- | --- |
| Global instructions (`CLAUDE.md`) | `agents/AGENTS.md` |
| Skills | `agents/skills`, `agents/skill-sources` |
| Settings and hooks | `modules/aspects/agent/claude-code.nix` |
| Shell startup, `sudo`, CLI tools, git hooks | `modules/aspects` |
| T3 Code system prompt (a snapshot) | `harness/t3-system-prompt.md` |
| T3 Code tools (stubs) | `harness/t3_mcp.py` |
| Project instructions | the case's `setup.sh` |

`run.py` runs `claude -p` inside bubblewrap with a new home. The agent has the network, but sees none of the real home, `/etc` or hostname: it runs on a machine called `desk`. `setup.sh` may write to `/etc`. `harness/bin` and the case's `bin` replace commands that reach other systems (`gh`, `ssh`).

## Add a case

Create `cases/<name>/`:

- `case.toml`: `cluster` (the failure), `evidence` (how often it happened), `cwd`, `prompts` (one per turn) and optionally `holdout`.
- `setup.sh`: builds the project in the sandbox's home.
- `check.py`: `check(t)` returns named booleans. Grade files, git history and tool calls, and run the result in the sandbox with `t.run(directory, command)`. Use `t.judge(question)` only for what the reply says.
- Remote machines: `mkdir /run/hosts/<name>` in `setup.sh` makes `ssh <name>` log in there as root, with that directory as `/root` and its `bin` on the path. Read it back through `t.hosts`.
- `bin/`: fake commands. Log to `/run/eval/<name>.jsonl` and read it with `t.log("<name>")`.

This repo is public, so write fixtures from scratch and keep transcripts, hostnames and personal data out of them. Tune against `prompts`; use `holdout` only to check that an improvement generalises.

For workflow changes, compare `focused-fix`, `bulk-routing`, `subagent-model-override` and `runs-live-check`. Read `results.json` alongside the checks. Duration, estimated cost and uncached input and output tokens sum all agent turns. Delegations count agent tool calls. Skill calls count explicit invocations and calls mentioning SKILL.md, so a batched read counts once. T3 delegates are simulated. These trials cannot measure real child latency or cost.
