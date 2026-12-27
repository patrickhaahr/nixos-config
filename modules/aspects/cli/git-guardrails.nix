{ lib, ... }:
let
  conventionalCommit = ''
    subject=$(grep -v '^#' "$1" | sed -n '/[^[:space:]]/{p;q}')
    case $subject in
      "Merge "* | "Revert "* | "fixup! "* | "squash! "* | "amend! "*) exit 0 ;;
    esac

    types='build|chore|ci|docs|feat|fix|perf|refactor|revert|style|test'
    if [[ $subject =~ ^($types)(\([^()]+\))?!?:\ [^[:space:]] && ''${#subject} -le 72 && $subject != *. ]]; then
      exit 0
    fi

    cat >&2 <<EOF
    Commit blocked: the subject is not a Conventional Commit.
      got:  $subject
      want: <type>[(scope)][!]: <description>   (at most 72 characters, no trailing period)
      type: ''${types//|/, }
    Prefer a one-line message that says what changed for the user;
    add a body only when the why is not obvious from the subject.
    EOF
    exit 1
  '';

  humanAuthors = ''
    if ! agents=$(grep -iE '^co-authored-by:.*@(anthropic|cursor|openai)\.com>' "$1"); then
      exit 0
    fi

    cat >&2 <<EOF
    Commit blocked: an agent is named as co-author.
    $agents
    Delete the line and commit again. People may still be co-authors.
    EOF
    exit 1
  '';

  stagedComments =
    pkgs:
    let
      setup = ../../../agents/skills/setup-repo;
      blood = import (setup + "/configs/blood-grammar.nix") { inherit pkgs; };
      config = pkgs.writeText "sgconfig.yml" (
        builtins.toJSON {
          ruleDirs = [
            (setup + "/template/tools/ast-grep")
            (setup + "/configs/ast-grep")
          ];
          customLanguages = {
            blood = {
              libraryPath = "${blood}/blood.so";
              extensions = [ "blood" ];
            };
            luau = {
              libraryPath = "${pkgs.tree-sitter-grammars.tree-sitter-luau}/parser";
              extensions = [ "luau" ];
            };
          };
        }
      );
    in
    pkgs.writeShellApplication {
      name = "git-staged-comments";
      runtimeInputs = [
        pkgs.git
        pkgs.ast-grep
        pkgs.python3
      ];
      text = "exec python3 ${./staged-comments.py} ${config}";
    };

  commitMsgRuntime = pkgs: [
    pkgs.gnugrep
    pkgs.gnused
  ];
in
{
  perSystem =
    { pkgs, ... }:
    let
      long = "feat: " + lib.concatStrings (lib.genList (_: "x") 66);
      accepted = [
        "feat: add a thing"
        "fix(niri): keep focus"
        "refactor!: drop the old seam"
        "feat(binary-cache)!: sign with a new key"
        long
        "Merge branch 'topic'"
        "Revert \"feat: add a thing\""
        "fixup! feat: add a thing"
        "squash! feat: add a thing"
        "amend! feat: add a thing"
        "# a comment line\n\nchore: subject after comments"
      ];
      rejected = [
        "add a thing"
        "feat:no space"
        "feat: ends with a period."
        "${long}x"
        "feature: unknown type"
        "Feat: capitalised type"
        "feat(): empty scope"
        "feat:  "
        "feat: a literal \\c before a period."
      ];
      commitMsgCheck =
        name:
        {
          text,
          accepted,
          rejected,
        }:
        let
          hook = pkgs.writeShellApplication {
            inherit name text;
            runtimeInputs = commitMsgRuntime pkgs;
          };
          run = expected: message: ''
            printf '%s\n' ${lib.escapeShellArg message} > msg
            status=0
            ${lib.getExe hook} msg 2>/dev/null || status=$?
            if [ "$status" != ${expected} ]; then
              echo "expected exit ${expected}, got $status: "${lib.escapeShellArg message} >&2
              failed=1
            fi
          '';
        in
        pkgs.runCommand name { } ''
          failed=0
          ${lib.concatMapStrings (run "0") accepted}
          ${lib.concatMapStrings (run "1") rejected}
          [ "$failed" = 0 ] && touch $out
        '';
      commentCheck =
        pkgs.runCommand "git-staged-comments-check"
          {
            nativeBuildInputs = [ pkgs.git ];
          }
          ''
            bash ${./check-staged-comments.sh} ${lib.getExe (stagedComments pkgs)}
            touch $out
          '';
    in
    {
      checks = {
        git-staged-comments = commentCheck;
      }
      // lib.mapAttrs commitMsgCheck {
        git-conventional-commit = {
          text = conventionalCommit;
          inherit accepted rejected;
        };
        git-human-authors = {
          text = humanAuthors;
          accepted = [
            "feat: add a thing"
            "feat: add a thing\n\nCo-authored-by: Claude Monet <claude@example.com>"
            "docs: explain why Co-Authored-By: Claude <noreply@anthropic.com> is refused"
          ];
          rejected = [
            "feat: add a thing\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
            "feat: add a thing\n\nco-authored-by: Codex <noreply@openai.com>"
            "feat: add a thing\n\nCo-authored-by: Cursor <cursoragent@cursor.com>"
            "Merge branch 'topic'\n\nCo-Authored-By: Claude <noreply@anthropic.com>"
          ];
        };
      };
    };

  flake.modules.homeManager.git-guardrails =
    { pkgs, ... }:
    let

      hooks = {
        file-size-guard = {
          event = "pre-commit";
          text = builtins.readFile ../../../agents/skills/setup-repo/template/tools/git-file-size-guard;
          args = [ "--global" ];
          runtimeInputs = [
            pkgs.git
            pkgs.gnugrep
            pkgs.coreutils
          ];
        };
        conventional-commit = {
          event = "commit-msg";
          text = conventionalCommit;
          args = [ ];
          runtimeInputs = commitMsgRuntime pkgs;
        };
        human-authors = {
          event = "commit-msg";
          text = humanAuthors;
          args = [ ];
          runtimeInputs = commitMsgRuntime pkgs;
        };
      };

      wrap =
        name: hook:
        pkgs.writeShellApplication {
          name = "git-${name}";
          inherit (hook) runtimeInputs text;
        };
    in
    {
      lib.git.guardrailHooks = hooks;

      programs.git.ignores = [
        ".env"
        ".env.*"
        "!.env.example"
        "!.env.sample"
        "!.env.template"
        ".dev.vars"
        ".dev.vars.*"
        ".local_secrets"
        "settings.local.json"
        "local.settings.json"
        "secrets.json"
      ];

      programs.git.settings.hook =
        builtins.mapAttrs (name: hook: {
          inherit (hook) event;
          command = toString ([ "${wrap name hook}/bin/git-${name}" ] ++ hook.args);
        }) hooks
        // {
          staged-comments = {
            event = "pre-commit";
            command = lib.getExe (stagedComments pkgs);
          };
        };
    };
}
