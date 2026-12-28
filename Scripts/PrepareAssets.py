"""Build the shared icon masks. Only iOS uses Xcode 27 to render launch and settings images."""
from pathlib import Path
import argparse
import os
import shutil
import subprocess
import tempfile

from IconPreviews import icons, catalog, render, render_launch


def install_missing(source, destination):
    if destination.exists():
        return
    destination.parent.mkdir(parents=True, exist_ok=True)
    with source.open("rb") as src, destination.open("xb") as dst:
        shutil.copyfileobj(src, dst)


def masks(variant, output):
    folder = output / variant
    if not folder.exists():
        folder.mkdir()
        subprocess.run([output / "FacetMask", variant, folder], check=True)
    return folder


def prepare(output, include_concepts, mac_only=False):
    subprocess.run(["xcrun", "swiftc", "-O", "Scripts/FacetMask.swift", "-o", output / "FacetMask"], check=True)
    day = masks("p", output)
    night = masks("f", output)
    destinations = [icons["Amber"]] if mac_only else list(icons.values())
    if include_concepts:
        concepts = Path("Documentation/IconConcepts")
        destinations.extend(concepts / f"P{i}.icon" for i in range(1, 5))
        base = concepts / "G7.icon/Assets/Light.png"
        if not base.exists():
            subprocess.run(["xcrun", "swift", "Scripts/FoldLight.swift", output / "G7.png"], check=True)
            install_missing(output / "G7.png", base)
        for variant in "abcdef":
            for name in ("Light.png", "Fold.png"):
                install_missing(masks(variant, output) / name, concepts / f"G7{variant}.icon/Assets" / name)
    for icon in destinations:
        for name in ("Fold.png", "Light.png"):
            install_missing(day / name, icon / "Assets" / name)
        install_missing(night / "Light.png", icon / "Assets/Glow.png")
    if mac_only:
        print("Mac icon masks ready.")
        return
    for color, icon in icons.items():
        render_launch(color, icon, output, missing_only=True)
        for mode in ("Default", "Dark"):
            key = f"Preview{color}{mode}"
            folder = catalog / (key + ".imageset")
            if not all((folder / f"{key}@{scale}x.png").exists() for scale in (2, 3)):
                render(color, icon, mode, output, missing_only=True)
    print("Icon resources ready.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    scope = parser.add_mutually_exclusive_group()
    scope.add_argument("--mac", action="store_true", help="Only prepare masks required by the Mac target")
    scope.add_argument("--concepts", action="store_true", help="Also prepare historical icon designs")
    args = parser.parse_args()
    os.chdir(Path(__file__).resolve().parents[1])
    with tempfile.TemporaryDirectory(prefix="KazumiIcons-") as scratch:
        prepare(Path(scratch), args.concepts, args.mac)
