#!/usr/bin/env python3
"""Point deploy/live at exact images. Used by .github/workflows/promote.yml.

    scripts/set-live-images.py web=web-hardened-latest@sha256:...  quote-api=...@sha256:...
    scripts/set-live-images.py --show

Rewrites only the `images:` block at the end of deploy/live/kustomization.yaml and
leaves everything above it (comments included) untouched. Prints one line per
service that changed; prints nothing if every service is already live.

Standard library only, so it runs on any CI runner without installing anything.
"""
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

LIVE = Path(__file__).resolve().parent.parent / "deploy" / "live" / "kustomization.yaml"
REPO = "quay.io/ryan_nix/acme-insurance"
SERVICES = ("web", "quote-api")


def parse(block):
    """Current image per service: {'web': {'digest': ..., 'tag': ...}}."""
    current, name = {}, None
    for line in block.splitlines():
        m = re.match(r"\s*-\s*name:\s*acme-(\S+)", line)
        if m:
            name = m.group(1)
            current[name] = {}
            continue
        m = re.match(r"\s*(digest|newTag):\s*(\S+)(?:\s*#\s*(\S+))?", line)
        if m and name:
            key = "digest" if m.group(1) == "digest" else "tag"
            current[name][key] = m.group(2)
            if m.group(3):
                current[name]["tag"] = m.group(3)
    return current


def render(images):
    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    out = ["images:"]
    for svc in SERVICES:
        img = images[svc]
        out += [f"  - name: acme-{svc}", f"    newName: {REPO}"]
        if img.get("digest"):
            note = img.get("tag", "")
            stamp = img.get("stamp") or today
            out.append(f"    digest: {img['digest']}  # {note} promoted {stamp}".rstrip())
        else:
            out.append(f"    newTag: {img['tag']}")
    return "\n".join(out) + "\n"


def main(args):
    text = LIVE.read_text()
    head, sep, block = text.partition("\nimages:\n")
    if not sep:
        sys.exit(f"{LIVE}: no 'images:' block found")
    images = parse(block)
    for svc in SERVICES:
        images.setdefault(svc, {"tag": f"{svc}-hardened-latest"})
        m = re.search(r"promoted (\S+)", next((l for l in block.splitlines()
                                              if l.strip().startswith("digest:") and images[svc].get("digest", "?") in l), ""))
        if m:
            images[svc]["stamp"] = m.group(1)

    if args == ["--show"]:
        for svc in SERVICES:
            i = images[svc]
            print(f"{svc}: {i.get('tag', '?')} {i.get('digest', '(by tag)')}")
        return

    if not args:
        sys.exit(__doc__)
    for arg in args:
        m = re.fullmatch(r"([a-z-]+)=([\w.-]+)@(sha256:[0-9a-f]{64})", arg)
        if not m or m.group(1) not in SERVICES:
            sys.exit(f"bad argument: {arg} (expected <service>=<tag>@sha256:<64 hex>)")
        svc, tag, digest = m.groups()
        if images[svc].get("digest") == digest:
            continue
        images[svc] = {"tag": tag, "digest": digest}
        print(f"{tag} {digest[:19]}")
    LIVE.write_text(head + "\n" + render(images))


if __name__ == "__main__":
    main(sys.argv[1:])
