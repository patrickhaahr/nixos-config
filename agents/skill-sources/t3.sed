/^- Shipping UI .*cursor-team-kit/c\- For UI and CLI changes, verify the affected flow with the project harness or T3 tools.
s|Run `/deslop` from `cursor-team-kit` over the diff before commit\.|Review the diff for unnecessary changes before committing.|
s|the slop-strip (the `deslop` skill from the `cursor-team-kit` plugin (`/deslop`))|a cleanup pass over the diff|
s| (such as `control-ui` or `control-cli` from `cursor-team-kit`)||g
s|through its control skill or a named driver|with the project harness or T3 tools|
s|with the matching control skill|with the project harness or T3 tools|
/^1\. Use the \*\*create-skill\*\*/c\1. Read ~/.agents/skills/writing-for-agents/SKILL.md and its skill mechanics guide.
/^1\. Locate the prior trail\./c\1. Locate the prior conversation using T3 thread history. Read the relevant messages and check the current workspace before resuming.
/^Never edit a skill under/c\After approval, edit the source of the skill in the project or the Nix configuration. Leave installed copies untouched.
/^3\. Pick the runners from the `arena runners`/c\3. Use two distinct general providers in ~/.agents/models.md. Assign each runner an independent design direction. Keep at least two runners.
/^After all Phase B candidates complete, spawn one readonly judge/c\After Phase B, choose a read-only judge from the general pool in ~/.agents/models.md. Exclude the candidates' authors. During Phase D, the judge scores each candidate by path label on every rubric criterion and recommends a base.
/^3\. Pick the worker model from the `swarm workers`/c\3. Use the pools in ~/.agents/models.md according to the work. Name each model in a race up front.
s/ (default `claude-opus-5-5-xhigh-fast`)//g
s/ Pick each subagent's reasoning level for the job, per the Subagents section\.//g
s/ An agent that only dispatches, polls, or packs results runs on `claude-opus-5-5-medium-fast`\.//g
s| and the `/no-comments` pass| and project checks|
s|a Cursor cloud agent|an independent worker from the general pool|
s|Read the `interrogate reviewers` line in place of `arena runners`.|Use distinct general providers from ~/.agents/models.md.|
