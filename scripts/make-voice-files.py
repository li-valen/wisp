#!/usr/bin/env python3
"""Writes Sources/Wisp/Voice/VoiceFileList.swift: every file of the natural voice, with its size and SHA-256.

    python3 -I scripts/make-voice-files.py Sources/Wisp/Voice/VoiceFileList.swift

Run it again only when FluidAudio is pinned to another version. The revisions below are the ones that version pins in
KokoroAneV3Assets.swift. Hashes of large files come from Hugging Face's own list, which names them by SHA-256. Small files
are listed by their git hash there, so they are fetched, checked against it, and hashed here.
"""
import hashlib
import json
import sys
import urllib.parse
import urllib.request

REPOSITORY = "FluidInference/kokoro-82m-coreml"
RELEASE = "8707eee7982d47e7d8010b20af482dff78ef3ca4"
BASE = "006395f65025af251858b1ab0a7178a6a1e73f9f"
FLOAT32 = "89102029b6d998c48a76a613805905a9704f1055"
MANIFEST_SHA256 = "8c832ff9daa04c638ec32e39a3edf795612a63e13ff102181e69a918a2551367"
BASE_BUNDLES = [
    "KokoroAlbert.mlpackage", "KokoroPostAlbert.mlpackage", "KokoroProsody_v2.mlmodelc", "KokoroNoise_v2.mlpackage",
    "KokoroVocoder.mlpackage", "KokoroTail_v2.mlmodelc",
]
JSON_VOICES = ["af_bella", "am_michael", "am_fenrir"]


def get(url):
    with urllib.request.urlopen(url, timeout=60) as reply:
        return reply.read()


def tree(revision, folder):
    query = urllib.parse.urlencode({"recursive": "true", "limit": 1000})
    listing = json.loads(get(f"https://huggingface.co/api/models/{REPOSITORY}/tree/{revision}/{folder}?{query}"))
    return [item for item in listing if item["type"] == "file"]


def entry(revision, item):
    if item.get("lfs"):
        return (item["size"], item["lfs"]["oid"], revision, item["path"])
    data = get(f"https://huggingface.co/{REPOSITORY}/resolve/{revision}/{item['path']}")
    blob = hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()
    if blob != item["oid"] or len(data) != item["size"]:
        sys.exit(f"{item['path']} does not match its git hash")
    return (len(data), hashlib.sha256(data).hexdigest(), revision, item["path"])


def release_files():
    path = "ANE-v3/manifest.json"
    data = get(f"https://huggingface.co/{REPOSITORY}/resolve/{RELEASE}/{path}")
    if hashlib.sha256(data).hexdigest() != MANIFEST_SHA256:
        sys.exit("the manifest is not the one that FluidAudio pins")
    wanted = [
        f for f in json.loads(data)["files"]
        if f["path"] == "fast/native-source.json"
        or (".mlpackage/" in f["path"] and f["path"].startswith(ROUTE_FOLDERS)
            and not f["path"].startswith(ROUTE_LEAVES_OUT))
    ]
    return [(len(data), MANIFEST_SHA256, RELEASE, path)] + [
        (f["bytes"], f["sha256"], RELEASE, "ANE-v3/" + f["path"]) for f in wanted
    ]


def base_files():
    wanted = tuple(f"ANE/{name}/" for name in BASE_BUNDLES)
    single = {"ANE/vocab.json", "ANE/af_heart.bin"}
    stages = [entry(BASE, i) for i in tree(BASE, "ANE") if i["path"].startswith(wanted) or i["path"] in single]
    return stages + [entry(FLOAT32, i) for i in tree(FLOAT32, "ANE/KokoroVocoder_v2.mlmodelc")]


def text_files():
    bundles = [i for name in ("G2PEncoder.mlmodelc", "G2PDecoder.mlmodelc") for i in tree(RELEASE, name)]
    top = json.loads(get(f"https://huggingface.co/api/models/{REPOSITORY}/tree/{RELEASE}"))
    single = [i for i in top if i["path"] in {"g2p_vocab.json", "us_lexicon_cache.json"}]
    voices = [i for i in tree(BASE, "voices") if i["path"] in {f"voices/{v}.json" for v in JSON_VOICES}]
    return [entry(RELEASE, i) for i in bundles + single] + [entry(BASE, i) for i in voices]


def main():
    files = release_files() + base_files() + text_files()
    letters = {RELEASE: "r", BASE: "b", FLOAT32: "f"}
    lines = "\n".join(f"    {size} {sha} {letters[revision]} {path}" for size, sha, revision, path in files)
    with open(sys.argv[1], "w") as out:
        out.write(f'''/// Every file of the natural voice. Written by scripts/make-voice-files.py; do not edit it by hand.
enum VoiceFileList {{
    static let repository = "{REPOSITORY}"
    /// The commits that the pinned FluidAudio version loads. Hugging Face serves a commit unchanged forever.
    static let revisions: [Substring: String] = [
        "r": release,
        "b": "{BASE}",
        "f": "{FLOAT32}",
    ]
    static let release = "{RELEASE}"

    /// One file per line: size in bytes, SHA-256, revision, path in the repository.
    static let text = """
{lines}
    """
}}
''')
    print(f"{len(files)} files, {sum(f[0] for f in files) / 1e6:.1f} MB")


ROUTE = sys.argv[2] if len(sys.argv) > 2 else "gpu"
ROUTE_FOLDERS = ("fast/", "decoder/", "fold/")
ROUTE_LEAVES_OUT = {"gpu": ("fold/",), "ane": ("fast/KokoroSourceGenerator",), "both": ("nothing",)}[ROUTE]
main()
