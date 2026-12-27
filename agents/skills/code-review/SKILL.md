---
name: code-review
description: Review a diff, branch or PR against its requirements and repository standards.
---

Pin the base and head. Include relevant uncommitted and untracked work for a working-tree review. Read the spec or user request and applicable project instructions. State missing evidence.

Review both correctness and standards in one pass. Trace affected callers, failure and recovery paths, data boundaries, regressions, missing tests, suppressions and unnecessary complexity. Check behavior against acceptance criteria. Reproduce suspected defects within scope. A delegated reviewer works independently and does not delegate further.

Lead with findings ordered by severity. Give the file and line, concrete failure scenario and smallest correction. Separate existing defects and uncertainties. If clean, say so and report checks and gaps. Leave edits to the owner unless asked.
