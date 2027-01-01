#!/usr/bin/env python3
"""Ensure an exported Godot HTML page uses the current Curious Eyes favicon.

Run after Godot export, before uploading GitHub Pages. No shell/loader logic is
rewritten. Relative, content-versioned PNG names work on project Pages URLs.
"""
import argparse
import hashlib
from html.parser import HTMLParser
from pathlib import Path
from configure_branding import atomic_replace

BRAND = Path("assets/ui/icons")
FAVICON_RELS = {"icon", "apple-touch-icon", "apple-touch-icon-precomposed", "mask-icon"}


class HeadIcons(HTMLParser):
    def __init__(self, source):
        super().__init__(convert_charrefs=False)
        self.offsets = [0]
        self.offsets.extend(i + 1 for i, char in enumerate(source) if char == "\n")
        self.in_head = False
        self.head_end = None
        self.head_count = 0
        self.icons = []
        self.feed(source)
        self.close()

    def source_offset(self):
        line, column = self.getpos()
        return self.offsets[line - 1] + column

    def handle_starttag(self, tag, attrs):
        if tag == "head":
            self.head_count += 1
            self.in_head = True
        if tag == "link" and self.in_head:
            attrs = dict(attrs)
            rel = set((attrs.get("rel") or "").lower().split())
            if rel & FAVICON_RELS:
                start = self.source_offset()
                self.icons.append((start, start + len(self.get_starttag_text()), attrs))

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)

    def handle_endtag(self, tag):
        if tag == "head" and self.in_head:
            if self.head_end is not None:
                raise ValueError("Export HTML contains multiple head endings.")
            self.head_end = self.source_offset()
            self.in_head = False


def rewrite_head(source, favicon, touch):
    head = HeadIcons(source)
    if head.head_count != 1 or head.head_end is None:
        raise ValueError("Export HTML must have one complete head element.")
    # Remove only real favicon-related link tags, not comments, JavaScript,
    # stylesheets, manifests, or metadata. Use raw offsets to preserve the
    # existing Godot shell byte-for-byte elsewhere.
    links = (
        f'<link id="-gd-engine-icon" rel="icon" type="image/png" href="{favicon}"/>'
        f'\n<link rel="apple-touch-icon" sizes="180x180" href="{touch}"/>'
    )
    if len(head.icons) == 2:
        (start, end, _), (start2, end2, _) = head.icons
        if source[start:end2] == links:
            return source
    updated = source[:head.head_end] + links + "\n" + source[head.head_end:]
    for start, end, _ in reversed(head.icons):
        updated = updated[:start] + updated[end:]
    # Verify that no old active icon link remains and links point to the
    # supplied local filenames.
    found = HeadIcons(updated)
    if [attrs.get("href") for _, _, attrs in found.icons] != [favicon, touch]:
        raise ValueError("Could not establish the two brand links.")
    return updated


def finalize(root, output_html):
    root, output_html = Path(root).resolve(), Path(output_html).resolve()
    if not output_html.is_file() or output_html.suffix.lower() != ".html":
        raise ValueError(f"Exported HTML not found: {output_html}")
    source = output_html.read_text(encoding="utf-8")
    icon = (root / BRAND / "brand_app_icon.png").read_bytes()
    touch = (root / BRAND / "brand_web_180.png").read_bytes()
    for data in (icon, touch):
        if not data.startswith(b"\x89PNG\r\n\x1a\n"):
            raise ValueError("Brand asset is not a PNG.")
    # New names prevent old browser favicon-cache entries from applying.
    icon_name = "curious-eyes-icon-" + hashlib.sha256(icon).hexdigest()[:16] + ".png"
    touch_name = "curious-eyes-touch-" + hashlib.sha256(touch).hexdigest()[:16] + ".png"
    updated = rewrite_head(source, icon_name, touch_name)
    parent = output_html.parent
    for name, data in [(icon_name, icon), (touch_name, touch)]:
        (parent / name).write_bytes(data)
    # Keep the conventional Godot-generated icons branded as well, for
    # any custom loader that explicitly references them.
    (parent / f"{output_html.stem}.icon.png").write_bytes(icon)
    (parent / f"{output_html.stem}.apple-touch-icon.png").write_bytes(touch)
    if updated != source:
        # Temporary/backup files remain outside the published directory.
        atomic_replace(output_html, updated, root / ".godot" / "branding" / "web")
    for name, expected in [(icon_name, icon), (touch_name, touch)]:
        if (parent / name).read_bytes() != expected:
            raise ValueError(f"Incorrect exported icon: {name}")
    print(f"Web branding verified: {icon_name}, {touch_name}")
    return icon_name, touch_name


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("html", type=Path, help="Path to exported index.html")
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    try:
        finalize(args.project, args.html)
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Web branding failed: {exc}\n")


if __name__ == "__main__":
    main()
