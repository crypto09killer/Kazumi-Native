"""Check the product documentation, including GitHub links and the offline gallery."""
from collections import Counter
from pathlib import Path
import base64
import json
import re
import sys
import xml.etree.ElementTree as XML
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "Documentation"
PREVIEW = DOCS / "Preview.html"
GALLERY = DOCS / "Screenshots"
LINK = re.compile(r'!?\[[^\]\n]*\]\(([^)\s]+)\)|(?:src|srcset|href)="([^"]+)"')
TITLE = re.compile(r"^#{1,6}\s+(.+)$", re.M)
CODE = re.compile(r"^[ \t]*\x60\x60\x60.*?^[ \t]*\x60\x60\x60\s*$|\x60[^\x60\n]+\x60", re.M | re.S)

def anchors(body):
    for title in TITLE.findall(body):
        yield "".join(ch for ch in title.lower().strip().replace(" ", "-") if ch.isalnum() or ch in "-_")


def check_device_art():
    """Reject mismatched captures and metadata in the static layouts."""
    for layout, expected in (
        ("AppleDevices.svg", ("Mac-Home", "Pad-Detail", "Phone-Detail")),
        ("FiveDevices.svg", ("Mac-Home", "Windows-Library", "Pad-Detail", "Phone-Detail", "Android-Home")),
        ("AllDevices.svg", ("Mac-Home", "Windows-Library", "Pad-Detail", "Phone-Detail")),
        ("WindowsDevice.svg", ("Windows-Library",)),
        ("Player.svg", ("Phone-Playback",)),
    ):
        root = XML.parse(DOCS / "Brand" / layout).getroot()
        images = root.findall(".//{http://www.w3.org/2000/svg}image")
        if len(images) != len(expected):
            raise ValueError(f"{layout} must contain {len(expected)} captures")
        for name, image in zip(expected, images):
            href = image.get("{http://www.w3.org/1999/xlink}href", "")
            prefix = "data:image/jpeg;base64,"
            if not href.startswith(prefix):
                raise ValueError(f"{name} should embed the reviewed JPEG")
            embedded = base64.b64decode(href[len(prefix):], validate=True)
            original = (GALLERY / f"{name}.jpg").read_bytes()
            # EXIF may be removed without changing the compressed scan.
            scan = b"\xff\xda"
            if b"Exif\x00\x00" in embedded or embedded[embedded.index(scan):] != original[original.index(scan):]:
                raise ValueError(f"Check {name} preview content and metadata")


def check():
    check_device_art()
    docs = sorted(ROOT.glob("*.md")) + sorted(DOCS.glob("*.md"))
    bodies = {p: CODE.sub("", p.read_text(encoding="utf-8")) for p in docs}
    ids = {p: set(anchors(body)) for p, body in bodies.items()}
    html = PREVIEW.read_text(encoding="utf-8")
    groups = json.JSONDecoder().raw_decode(html.split("const groups = ", 1)[1])[0]
    scenes = [scene for _, entries in groups for scene in entries]
    ids[PREVIEW] = {scene[0] for scene in scenes}
    if len(ids[PREVIEW]) != len(scenes):
        raise ValueError("Duplicate scene ID in Preview.html")
    errors, images = [], set()
    counts = Counter()

    def require(origin, url):
        parts = urlsplit(url)
        if parts.scheme in {"http", "https", "mailto"} or url.startswith("data:"):
            return
        relative = unquote(parts.path)
        dest = (origin.parent / relative).resolve() if relative else origin
        label = f"{origin.relative_to(ROOT)} → {url}"
        if parts.scheme or parts.netloc or not dest.is_relative_to(ROOT) or not dest.exists():
            errors.append(label)
            return
        # Case-insensitive filesystems can mask broken GitHub URLs.
        node = dest
        while node != ROOT:
            if not any(p.name == node.name for p in node.parent.iterdir()):
                errors.append(f"Case mismatch: {label}")
                return
            node = node.parent
        fragment = unquote(parts.fragment)
        if fragment and dest in ids and fragment not in ids[dest]:
            errors.append(f"Missing section: {label}")
        if dest.parent == GALLERY:
            images.add(dest)
        counts["links"] += 1

    for page, body in bodies.items():
        for md, inline in LINK.findall(body):
            require(page, md or inline)
    for _, inline in LINK.findall(html):
        if inline:
            require(PREVIEW, inline)
    extension = re.search(r'\+ key \+ "(\.[a-z]+)"', html).group(1)
    mac = {scene[0] for scene in scenes if scene[0].startswith("Mac-")}
    expected = {"Mac-Home", "Mac-Light", "Mac-Library", "Mac-Detail", "Mac-Playback", "Mac-Fullscreen"}
    if mac != expected:
        errors.append(f"Mac gallery mismatch: {mac ^ expected}")
    windows = {name.replace("Mac-", "Windows-") for name in expected}
    android = {"Android-Home", "Android-Search"}
    layouts = {"FiveDevices", "AllDevices", "AppleDevices", "WindowsDevice"}
    if ids[PREVIEW] != mac | android | windows | layouts | {"Home", "Detail", "Playback"}:
        errors.append("Unexpected or missing offline gallery scenes")
    filenames = {path.name for path in GALLERY.iterdir()}
    for asset in layouts | {"DownloadMobile", "DownloadMac", "DownloadWindows", "DownloadAndroid"}:
        svg = DOCS / "Brand" / (asset + ".svg")
        XML.parse(svg)
        if not any(svg.name in body for body in bodies.values()):
            errors.append(f"Unused asset: {asset}")
    for page in (ROOT / "README.md", DOCS / "Windows.md", DOCS / "Review.md", PREVIEW):
        content = page.read_text(encoding="utf-8")
        if re.search(r"暮色湖畔|归鸟|末班车|[A-Za-z]:[\\/]Users[\\/]|/Users/", content):
            errors.append(f"Review sample titles and local paths in {page.name}")
    for scene in scenes:
        if scene[0] in layouts:
            require(PREVIEW, f"Brand/{scene[0]}.svg")
            continue
        if scene[0] in mac | android | windows:
            name = scene[0] + extension
            require(PREVIEW, f"Screenshots/{name}")
            if name not in filenames:
                errors.append(f"Missing capture or case mismatch: {name}")
                continue
            data = (GALLERY / name).read_bytes()
            if scene[0] in android | windows:
                frame = re.search(rb"\xff[\xc0\xc1\xc2]..\x08(.{4})", data, re.S)
                if not frame:
                    raise ValueError(f"Missing JPEG frame: {name}")
                dims = frame.group(1)
                ratio = int.from_bytes(dims[2:], "big") / int.from_bytes(dims[:2], "big")
                target = 16/9 if scene[0].endswith(("Playback", "Fullscreen")) else 1180/780
                if scene[0] in android:
                    target = 390/844
                    if dims != bytes.fromhex("034c0186"):
                        errors.append(f"Unexpected Android dimensions: {name}")
                if abs(ratio - target) > .005 or any(mark in data for mark in (b"GPS", b"XMP", b"\\Users\\")):
                    errors.append(f"Check aspect ratio or metadata: {name}")
            if not (data.startswith(bytes.fromhex("ffd8")) and data.endswith(bytes.fromhex("ffd9"))):
                errors.append(f"Invalid JPEG: {name}")
            if any(tag in data for tag in (b"Exif", b"http://ns.adobe.com", b"/Users/", b"Photoshop 3.0")):
                errors.append(f"Check metadata: {name}")
            continue
        for device in ("Phone", "Pad"):
            variants = [scene[4] if device == "Pad" and len(scene) > 4 and scene[4] else scene[0]]
            if len(scene) > 3 and scene[3]:
                variants.append(scene[3])
            for name in variants:
                require(PREVIEW, f"Screenshots/{device}-{name}{extension}")
    extras = sorted(p.name for p in GALLERY.iterdir() if p.suffix.lower() in {".jpg", ".png"} and p not in images)
    print(f"{len(docs)} Markdown files, {counts['links']} links, {len(scenes)} scenes, {len(images)} images")
    if extras:
        errors.append("Unreferenced previews: " + ", ".join(extras))
    for error in errors:
        print(error, file=sys.stderr)
    return int(bool(errors))

if __name__ == "__main__":
    sys.exit(check())
