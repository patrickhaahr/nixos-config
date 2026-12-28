{
  inputs,
  lib,
  pkgs,
}:
let

  lock = lib.importJSON ./sources.lock.json;

  fetchSkills =
    slug: skills:
    let
      parts = lib.splitString "/" slug;
      paths = builtins.attrValues skills;
      sparse = lib.optionals (!lib.elem "" paths) paths;
      pin = lock.${slug} or { };
      src = pkgs.fetchFromGitHub {
        owner = lib.elemAt parts 0;
        repo = lib.elemAt parts 1;
        inherit (pin) rev hash;

        forceFetchGit = true;
        sparseCheckout = sparse;
      };
    in

    assert lib.assertMsg (
      pin.paths or null == sparse
    ) "skill-sources: lock for ${slug} is stale; run `just update-skills ${slug}`";
    lib.mapAttrs (_: path: if path == "" then src else src + "/${path}") skills;

  fetchAll = sources: lib.foldl' lib.mergeAttrs { } (lib.mapAttrsToList fetchSkills sources);

  libraries = lib.mapAttrs fetchSkills (import ./libraries.nix);

  skills = fetchAll (import ./sources.nix) // {
    openhome = inputs.openhome + "/skills/openhome";
  };
  overrides = import ./overrides.nix;
  unknown = lib.subtractLists (builtins.attrNames skills) (builtins.attrNames overrides);

  patchSkill =
    pkgs.writers.writePython3 "skill-patch"
      {
        libraries = [ pkgs.python3Packages.pyyaml ];
      }
      ''
        import json
        import pathlib
        import sys

        import yaml

        path = pathlib.Path(sys.argv[1])
        _, front, body = path.read_text().split("---\n", 2)
        meta = yaml.safe_load(front)
        settings = json.loads(sys.argv[2])
        meta.update(settings)
        policy = path.parent / "agents/openai.yaml"
        if "disable-model-invocation" in settings and policy.exists():
            data = yaml.safe_load(policy.read_text())
            data.setdefault("policy", {})["allow_implicit_invocation"] = (
                not settings["disable-model-invocation"]
            )
            policy.write_text(yaml.safe_dump(data, sort_keys=False))
        for old, new in json.loads(sys.argv[3]).items():
            if body.count(old) != 1:
                sys.exit(f"{path}: replace target must occur once: {old!r}")
            body = body.replace(old, new)
        dumped = yaml.safe_dump(
            meta, sort_keys=False, allow_unicode=True, width=1000
        )
        path.write_text("---\n" + dumped + "---\n" + body)
      '';

  patch =
    name: src: override:
    pkgs.runCommand "skill-${name}" { } ''
      cp -rL --no-preserve=mode ${src} $out
      ${patchSkill} $out/SKILL.md \
        ${lib.escapeShellArg (builtins.toJSON (removeAttrs override [ "replace" ]))} \
        ${lib.escapeShellArg (builtins.toJSON (override.replace or { }))}
    '';
in
assert lib.assertMsg (unknown == [ ]) "skill overrides name missing skills: ${toString unknown}";
{
  skills = lib.mapAttrs (
    name: src: if overrides ? ${name} then patch name src overrides.${name} else src
  ) skills;
  pstack = pkgs.runCommand "pstack" { } ''
    mkdir $out
    cp -rL --no-preserve=mode ${libraries."cursor/plugins".pstack}/{skills,LICENSE} $out/
    cd "$out"
    rm -r skills/{automate-me,make-bot-ui,no-comments,poteto-help,recall,setup-pstack,teach}
    mode=skills/poteto-mode/SKILL.md
    cp -f ${../skills/poteto-mode/SKILL.md} "$mode"
    rm skills/poteto-mode/worker.md
    sed -i -f ${./t3.sed} skills/poteto-mode/playbooks/*.md skills/{arena,interrogate,reflect,swarm}/SKILL.md
    for playbook in feature bug-fix refactoring; do
      ln -sf ../SKILL.md "skills/poteto-mode/playbooks/$playbook.md"
    done
    if grep -Er 'cursor-team-kit|/deslop|control-ui|control-cli|no-comments|comment-sicko|worker\.md|poteto-agent|no skip-with-reason' skills --include='*.md'; then
      exit 1
    fi
    for file in "$mode" \
      skills/{architect,arena,reflect,swarm,interrogate,principle-subtract-before-you-add,principle-prove-it-works}/SKILL.md; do
      test -s "$file"
    done
  '';

  uiSkills =
    let
      select = slug: names: map (name: libraries.${slug}.ui + "/${name}") names;
      paths =
        select "jakubkrehel/skills" [
          "better-accessibility"
          "better-colors"
          "better-interface"
          "better-layout"
          "better-motion"
          "better-typography"
          "better-ui"
          "better-writing"
          "interface-review"
        ]
        ++ select "emilkowalski/skills" [
          "choreograph"
          "emil-design-eng"
          "gestures"
          "improve-animations"
          "pick-ui-library"
        ]
        ++ select "vercel-labs/ui" [ "ui-sdk" ];
    in
    pkgs.runCommand "ui-skills" { } ''
      mkdir $out
      for skill in ${lib.escapeShellArgs paths}; do
        test -s "$skill/SKILL.md"
        cp -rL "$skill" "$out/"
      done
    '';
}
