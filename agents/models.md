orchestrator: inherit-parent
default: inherit-parent
minimum_effort: medium
effort_decision: orchestrator

targets:
  astra: {providerInstanceId: codex, model: gpt-6.3-astra, options: {reasoningEffort: medium}}
  neon: {providerInstanceId: antigravity, model: gemini-4-neon, options: {thought_level: medium}}
  opus: {providerInstanceId: claudeAgent, model: claude-opus-5-6, options: {effort: medium}}
  sonnet: {providerInstanceId: claudeAgent, model: claude-sonnet-5-6, options: {effort: medium}}
  helium: {providerInstanceId: antigravity, model: gemini-helium, options: {thought_level: medium}}
  deepseek: {providerInstanceId: opencode, model: opencode-go/deepseek-v4.1-flash}

fallbacks:
  astra: [opus, neon]

roles:
  implementation: astra
  feature: astra
  refactoring: astra
  bug-fix: astra
  UI design: opus
  UI implementation: opus
  3D modeling: opus
  optimization: neon
  perf-issue: neon
  profiling: neon
  benchmarking: neon
  hillclimb: neon
  hardest tasks: astra
  investigation: astra
  verification: sonnet
  code review: opus
  architecture review: opus
  judgment: opus
  copywriting and prose: neon
  how explorer: helium
  how explainer: sonnet
  why investigators: helium
  why synthesizer: opus
  reflect tooling: sonnet
  reflect judgment: opus
  reflect divergent: neon
  reflect synthesizer: opus
  swarm workers: deepseek

panels:
  architect runners: [astra, opus]
  arena runners: [astra, neon]
  arena cross-judge pool: [opus, neon, astra]
  interrogate reviewers: [astra, opus, neon]
