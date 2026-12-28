"""Regenerate in-app previews with the selected Xcode's iOS 27 icon renderer."""
import json
from pathlib import Path
import struct
import subprocess
from tempfile import TemporaryDirectory

developer = Path(subprocess.check_output(["xcode-select", "--print-path"], text=True).strip())
tool = developer.parent / "Applications/Icon Composer.app/Contents/Executables/ictool"
catalog = Path("Kazumi/Assets.xcassets/HomeIcons")
icons = {
    "Amber": Path("Kazumi/Kazumi.icon"),
    "Ocean": Path("Kazumi/AlternateIcons/KazumiOcean.icon"),
    "Teal": Path("Kazumi/AlternateIcons/KazumiTeal.icon"),
    "Indigo": Path("Kazumi/AlternateIcons/KazumiIndigo.icon"),
}


def contents(root, **data):
    root.mkdir(parents=True, exist_ok=True)
    metadata = {"info": {"author": "xcode", "version": 1}, **data}
    (root / "Contents.json").write_text(json.dumps(metadata, indent=2) + "\n")


def export_image(icon, rendition, png, pixels):
    size = str(pixels)
    subprocess.run([
        tool, icon, "--export-image", "--output-file", png,
        "--platform", "iOS", "--rendition", rendition,
        "--width", size, "--height", size, "--scale", "1", "--design-generation", "27",
    ], check=True, stdout=subprocess.DEVNULL)
    with png.open("rb") as source:
        dimensions = struct.unpack(">II", source.read(64).split(b"IHDR", 1)[1][:8])
        if dimensions != (pixels, pixels):
            raise ValueError(png.name)


def render_launch(name, icon, temporary, missing_only=False):
    """Use native point sizes so the system and the first SwiftUI frame line up."""
    asset = "Launch" + name
    folder = catalog / (asset + ".imageset")
    images = []
    for idiom, scale, points in (("iphone", 2, 92), ("iphone", 3, 92), ("ipad", 2, 116)):
        for rendition in ("Default", "Dark"):
            filename = f"{asset}{rendition}@{scale}x~{idiom}.png"
            spec = {"idiom": idiom, "scale": f"{scale}x", "filename": filename}
            if rendition == "Dark":
                spec["appearances"] = [{"appearance": "luminosity", "value": "dark"}]
            images.append(spec)
            if missing_only and (folder / filename).exists():
                continue
            png = Path(temporary) / filename
            export_image(icon, rendition, png, points * scale)
            folder.mkdir(parents=True, exist_ok=True)
            (folder / filename).write_bytes(png.read_bytes())
    # Keep SpringBoard's launch image and the SwiftUI foreground identical.
    cutter = Path(temporary) / "FacetMask"
    if not cutter.is_file():
        subprocess.run(["xcrun", "swiftc", "-O", "Scripts/FacetMask.swift", "-o", cutter], check=True)
    subprocess.run([cutter, "launch", *(folder / row["filename"] for row in images)], check=True)
    if not missing_only or not (folder / "Contents.json").exists():
        contents(folder, images=images)


def render(name, icon, rendition, temporary, missing_only=False):
    asset = "Preview" + name + rendition
    folder = catalog / (asset + ".imageset")
    images = [{"idiom": "universal", "scale": "1x"}]
    for scale in (2, 3):
        filename = f"{asset}@{scale}x.png"
        png = Path(temporary) / filename
        export_image(icon, rendition, png, scale * 60)
        images.append({"idiom": "universal", "filename": filename, "scale": f"{scale}x"})
    if not missing_only or not (folder / 'Contents.json').exists():
        contents(folder, images=images)
    for image in images[1:]:
        path = image["filename"]
        if not missing_only or not (folder / path).exists():
            (folder / path).write_bytes((Path(temporary) / path).read_bytes())
    print(asset, "2x and 3x")


if __name__ == "__main__":
    with TemporaryDirectory() as temporary:
        contents(catalog)
        for color, file in icons.items():
            render_launch(color, file, temporary)
            for mode in ("Default", "Dark"):
                render(color, file, mode, temporary)
