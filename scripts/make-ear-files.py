#!/usr/bin/env python3
"""Writes Sources/Wisp/Hearing/EarFileList.swift: every file of the model that Wisp hears with, with its size and SHA-256.

    python3 -I scripts/make-ear-files.py Sources/Wisp/Hearing/EarFileList.swift

Run it again only for another revision. Hashes of large files come from Hugging Face's own list, which names them by SHA-256.
Small files are listed by their git hash there, so they are fetched, checked against it, and hashed here. The large ones are
not fetched.
"""
import hashlib
import json
import sys
import urllib.request

REPOSITORY = "FluidInference/parakeet-ultra-coreml"
REVISION = "95eaa59a39d4394f047a4dc5cce480388a60d1b6"
# What AsrModels.loadLocal opens for the version `ultra`, and nothing else of the repository.
BUNDLES = tuple(f"{name}.mlmodelc/" for name in ("Preprocessor", "Encoder", "Decoder", "JointDecisionv3"))
WORDS = "parakeet_vocab.json"


def get(url):
    with urllib.request.urlopen(url, timeout=60) as reply:
        return reply.read()


def line(item):
    if item.get("lfs"):
        return f"{item['size']} {item['lfs']['oid']} r {item['path']}"
    data = get(f"https://huggingface.co/{REPOSITORY}/resolve/{REVISION}/{item['path']}")
    if hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest() != item["oid"]:
        sys.exit(f"{item['path']} does not match its git hash")
    return f"{len(data)} {hashlib.sha256(data).hexdigest()} r {item['path']}"


def main():
    listing = json.loads(get(f"https://huggingface.co/api/models/{REPOSITORY}/tree/{REVISION}?recursive=true"))
    wanted = [i for i in listing if i["type"] == "file" and (i["path"].startswith(BUNDLES) or i["path"] == WORDS)]
    lines = "\n".join(f"    {line(item)}" for item in sorted(wanted, key=lambda item: item["path"]))
    with open(sys.argv[1], "w") as out:
        out.write(f'''/// Every file of the model that Wisp hears with. Written by scripts/make-ear-files.py; do not edit it by hand.
enum EarFileList {{
    static let repository = "{REPOSITORY}"
    /// Hugging Face serves a commit unchanged forever.
    static let revision = "{REVISION}"

    /// One file per line, as in `VoiceFileList`: size in bytes, SHA-256, revision, path in the repository.
    static let text = """
{lines}
    """
}}
''')
    print(f"{len(wanted)} files, {sum(item['size'] for item in wanted) / 1e6:.1f} MB")


main()
