orchestrator: inherit-parent
default: inherit-parent
minimum_effort: medium
effort_decision: orchestrator

targets:
  astra: {providerInstanceId: codex, model: gpt-6.3-astra, options: {reasoningEffort: medium}}
  neon: {providerInstanceId: antigravity, model: gemini-4-neon, options: {thought_level: medium}}
  opus: {providerInstanceId: claudeAgent, model: claude-opus-5-5, options: {effort: medium}}

roles:
  implementation: astra
  feature: astra
  refactoring: astra
  bug-fix: astra
  UI design: astra
  UI implementation: astra
  optimization: neon
  perf-issue: neon
  profiling: neon
  benchmarking: neon
  hillclimb: neon
  hardest tasks: astra
  investigation: astra
  verification: astra
  code review: opus
  architecture review: opus
  judgment and prose: opus
  how explorer: astra
  how explainer: opus
  why investigators: astra
  why synthesizer: opus
  reflect tooling: astra
  reflect judgment: opus
  reflect divergent: neon
  reflect synthesizer: opus
  swarm workers: astra

panels:
  architect runners: [astra, opus]
  arena runners: [astra, neon]
  arena cross-judge pool: [opus, neon, astra]
  interrogate reviewers: [astra, opus, neon]
