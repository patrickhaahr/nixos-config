import argparse
import base64
import hashlib
import json
import os
import pathlib
import sys


def password_hash(password, salt):
    digest = hashlib.pbkdf2_hmac("sha512", password.encode(), salt, 100000, 64)
    return f'"@ByteArray({base64.b64encode(salt).decode()}:{base64.b64encode(digest).decode()})"'


def merge_categories(existing, declared):
    return {
        **existing,
        **{name: {**existing.get(name, {}), "save_path": path} for name, path in declared.items()},
    }


def main(arguments):
    parser = argparse.ArgumentParser(
        description="Put the web UI password's PBKDF2 hash and the declared categories into a qBittorrent profile."
    )
    parser.add_argument("config", type=pathlib.Path, help="the profile's config directory")
    parser.add_argument("--password-file", type=pathlib.Path, required=True, help="the plaintext web UI password")
    parser.add_argument("--placeholder", required=True, help="the string standing for the hash in qBittorrent.conf")
    parser.add_argument("--categories", type=pathlib.Path, required=True, help="JSON mapping category to save path")
    options = parser.parse_args(arguments)

    conf = options.config / "qBittorrent.conf"
    hashed = password_hash(options.password_file.read_text().rstrip("\r\n"), os.urandom(16))
    conf.write_text(conf.read_text().replace(options.placeholder, hashed))

    categories = options.config / "categories.json"
    existing = json.loads(categories.read_text()) if categories.exists() else {}
    staged = categories.with_suffix(".json.new")
    staged.write_text(json.dumps(merge_categories(existing, json.loads(options.categories.read_text())), indent=4))
    staged.replace(categories)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
