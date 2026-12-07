import argparse
import json
import os
import pathlib
import sys

from provision import Invalid, resolve


def merge(existing, declared):
    merged = dict(existing)
    for key, value in declared.items():
        current = merged.get(key)
        merged[key] = merge(current, value) if isinstance(value, dict) and isinstance(current, dict) else value
    return merged


def main(arguments):
    import yaml

    parser = argparse.ArgumentParser(
        description="Merge the keys Nix declares into Bazarr's config.yaml, keeping every other key Bazarr or its UI wrote."
    )
    parser.add_argument("config", type=pathlib.Path, help="Bazarr's config.yaml, created when missing")
    parser.add_argument("declared", type=pathlib.Path, help="the declared keys, with credential placeholders")
    options = parser.parse_args(arguments)

    credentials = pathlib.Path(os.environ["CREDENTIALS_DIRECTORY"])
    try:
        declared = resolve(json.loads(options.declared.read_text()), lambda name: (credentials / name).read_text())
    except Invalid as error:
        print(error, file=sys.stderr)
        return 1
    existing = yaml.safe_load(options.config.read_text()) if options.config.exists() else None
    options.config.parent.mkdir(parents=True, exist_ok=True)
    staged = options.config.with_name(f"{options.config.name}.new")
    staged.unlink(missing_ok=True)
    with os.fdopen(os.open(staged, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as file:
        yaml.safe_dump(merge(existing or {}, declared), file, default_flow_style=False, allow_unicode=True)
    staged.replace(options.config)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
