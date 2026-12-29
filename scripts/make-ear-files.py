#!/usr/bin/env python3
"""Writes Sources/Wisp/Hearing/EarFileList.swift: every file of the models that Wisp hears with, with its size and SHA-256.

    python3 -I scripts/make-ear-files.py Sources/Wisp/Hearing/EarFileList.swift

Run it again only for another revision. Hashes of large files come from Hugging Face's own list, which names them by SHA-256.
Small files are listed by their git hash there, so they are fetched, checked against it, and hashed here. The large ones are
not fetched.
"""
import hashlib
import json
import sys
import urllib.request

# What AsrModels.loadLocal opens for each version, and nothing else of the repositories.
MODELS = [
    ("european", "FluidInference/parakeet-ultra-coreml", "95eaa59a39d4394f047a4dc5cce480388a60d1b6", ("Preprocessor", "Encoder", "Decoder", "JointDecisionv3")),
    ("english", "FluidInference/parakeet-tdt-0.6b-v2-coreml", "ee09c569f73759e6d44c9bd16766f477b2b36d39", ("Preprocessor", "Encoder", "Decoder", "JointDecision")),
]
WORDS = "parakeet_vocab.json"


def get(url):
    with urllib.request.urlopen(url, timeout=60) as reply:
        return reply.read()


def line(item, repository, revision):
    if item.get("lfs"):
        return f"{item['size']} {item['lfs']['oid']} r {item['path']}"
    data = get(f"https://huggingface.co/{repository}/resolve/{revision}/{item['path']}")
    if hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest() != item["oid"]:
        sys.exit(f"{item['path']} does not match its git hash")
    return f"{len(data)} {hashlib.sha256(data).hexdigest()} r {item['path']}"


def swift(name, repository, revision, bundles):
    listing = json.loads(get(f"https://huggingface.co/api/models/{repository}/tree/{revision}?recursive=true"))
    folders = tuple(f"{bundle}.mlmodelc/" for bundle in bundles)
    wanted = sorted((i for i in listing if i["type"] == "file" and (i["path"].startswith(folders) or i["path"] == WORDS)), key=lambda item: item["path"])
    print(f"{name}: {len(wanted)} files, {sum(item['size'] for item in wanted) / 1e6:.1f} MB")
    lines = "\n".join(f"    {line(item, repository, revision)}" for item in wanted)
    return f'''    static let {name} = EarFileList(repository: "{repository}", revision: "{revision}", text: """
{lines}
    """)
'''


def main():
    lists = "\n".join(swift(*model) for model in MODELS)
    with open(sys.argv[1], "w") as out:
        out.write(f'''/// Every file of a model that Wisp hears with. Written by scripts/make-ear-files.py; do not edit it by hand.
struct EarFileList {{
    let repository: String
    /// Hugging Face serves a commit unchanged forever.
    let revision: String
    /// One file per line, as in `VoiceFileList`: size in bytes, SHA-256, revision, path in the repository.
    let text: String

{lists}}}
''')


main()
