{ pkgs }:
let
  version = "0.0.23";
  grammarFile =
    path: sha256:
    pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/anomalyco/blood/v${version}/editors/tree-sitter/${path}";
      inherit sha256;
    };
  grammar =
    pkgs.runCommand "tree-sitter-blood-${version}"
      {
        nativeBuildInputs = [
          pkgs.tree-sitter
          pkgs.nodejs
          pkgs.stdenv.cc
        ];
      }
      ''
        mkdir -p $out src
        cp ${grammarFile "grammar.js" "1792cdb1db2dc0afef3741f0bc51abc34cf5a8d346ddc6511780e0123a85e8cd"} grammar.js
        cp ${grammarFile "src/scanner.c" "ae50c9e04f2b242f8e51e84c4a003c520b2a2bb9ff4fcb2e7985e4c2c0c3001f"} src/scanner.c
        tree-sitter generate --abi 14
        cc -O2 -shared -fPIC -Isrc src/parser.c src/scanner.c -o $out/blood.so
      '';
in
grammar
