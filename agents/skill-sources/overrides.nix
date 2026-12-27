let
  manual = description: {
    inherit description;
    disable-model-invocation = true;
  };
in
{
  tdd = manual "Plan a test-first development cycle.";
  diagnosing-bugs = manual "Investigate a stubborn failure or performance regression.";
  codebase-design = manual "Explore module boundaries and interfaces.";
  domain-modeling = manual "Model a domain and record decisions.";
  grill-with-docs.replace."Call the Skill tool twice, for \"grilling\" and \"domain-modeling\"." =
    "Invoke grilling and read ~/.agents/skills/domain-modeling/SKILL.md.";
  improve-codebase-architecture.replace = {
    "Call the Skill tool with \"codebase-design\" for the architecture vocabulary" =
      "Read ~/.agents/skills/codebase-design/SKILL.md for the architecture vocabulary";
    "call the Skill tool twice, for \"grilling\" and \"domain-modeling\"." =
      "invoke grilling and read ~/.agents/skills/domain-modeling/SKILL.md.";
    "Call the Skill tool with \"codebase-design\" and use" =
      "Read ~/.agents/skills/codebase-design/SKILL.md and use";
  };

  install-anti-slop.disable-model-invocation = true;

  ai-seo = manual "Optimize content to be cited in AI answers such as ChatGPT, Perplexity and AI Overviews.";
  effect = manual "Write or review TypeScript that uses Effect.";
  diagram-design = manual "Create architecture, flow, sequence and data diagrams as HTML or SVG.";
  frontend-slides = manual "Build an animated HTML slide deck, or convert a PPTX to web slides.";
  security-audit = manual "Security review or audit of a codebase, API or service.";
  seo-audit = manual "Audit a site's technical and on-page SEO and diagnose ranking drops.";
  socratic-tutor = manual "Work through a topic with guided questions, spaced review and a final assessment.";
}
