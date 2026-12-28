#!/usr/bin/env python3
"""Rewrite the channel-level <title> of a Sparkle appcast to the product name.

`generate_appcast` fills the channel `<title>` with the app's bundle name. The
installed app is displayed as LightCMUX, so the feed title should read LightCMUX
(keeping any suffix such as " Changelog" that the generator appended).

The item `<title>` carries the update version and is handled separately by
set-appcast-version.py; `<sparkle:shortVersionString>` is left untouched.

Usage:
    set-appcast-name.py <appcast.xml> <product-name>
"""

import re
import sys

def main() -> int:
    if len(sys.argv) != 3:
        print("usage: set-appcast-name.py <appcast.xml> <product-name>", file=sys.stderr)
        return 2

    path, product_name = sys.argv[1], sys.argv[2]
    if not product_name:
        print("error: product name must not be empty", file=sys.stderr)
        return 2

    with open(path, encoding="utf-8") as handle:
        xml = handle.read()

    item_start = xml.find("<item>")
    head = xml if item_start == -1 else xml[:item_start]
    match = re.search(r"<title>([^<]*)</title>", head)
    if match is None:
        print(f"error: no channel-level <title> found in {path}", file=sys.stderr)
        return 1

    current = match.group(1)
    if current == product_name or current.startswith(f"{product_name} "):
        print(f"appcast channel title already {current!r}")
        return 0
    if current == "cmux":
        updated = product_name
    elif current.startswith("cmux "):
        updated = product_name + current[len("cmux"):]
    else:
        updated = product_name

    new_head = head[: match.start(1)] + updated + head[match.end(1) :]
    xml = new_head + xml[len(head) :]

    with open(path, "w", encoding="utf-8") as handle:
        handle.write(xml)

    print(f"appcast channel title set to {updated!r}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
