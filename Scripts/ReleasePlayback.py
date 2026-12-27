"""Point a separate XCUITest runner at the unmodified simulator app from the ZIP."""
import argparse
from pathlib import Path
import plistlib


def playback_plan(original, app):
    original = original.resolve(strict=True)
    app = app.resolve(strict=True)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if (
        app.name != "Kazumi.app"
        or info.get("CFBundleIdentifier") != "app.kazuminative.viewer"
        or info.get("DTPlatformName") != "iphonesimulator"
        or not (app / "Kazumi").is_file()
        or not (app / "Dusk.mp4").is_file()
        or (app / "PlugIns").exists()
        or (app / "Kazumi.debug.dylib").exists()
    ):
        raise ValueError("Select the extracted Kazumi simulator Release app")

    plan = plistlib.loads(original.read_bytes())
    metadata = plan["__xctestrun_metadata__"]
    if metadata["FormatVersion"] != 1 or not plan.get("KazumiUITests", {}).get("IsUITestBundle"):
        raise ValueError("Expected the Kazumi scheme's simulator build-for-testing file")
    target = plan["KazumiUITests"]
    if target["TestBundlePath"] != "__TESTHOST__/PlugIns/KazumiUITests.xctest":
        raise ValueError("Unexpected UI test bundle")

    # Resolve the runner's dependencies before moving the plan outside its build
    # directory. The app under test should not load frameworks from the Debug build.
    def expanded(value):
        return value.replace("__TESTROOT__", str(original.parent))

    host = Path(expanded(target["TestHostPath"]))
    bundle = host / "PlugIns" / "KazumiUITests.xctest"
    if host.name != "KazumiUITests-Runner.app" or not bundle.is_dir() or "iphonesimulator" not in host.parent.name:
        raise ValueError("Missing simulator UI test runner")
    target["TestHostPath"] = str(host)
    target["TestingEnvironmentVariables"] = {
        key: expanded(value) for key, value in target["TestingEnvironmentVariables"].items()
    }
    target["UITargetAppPath"] = str(app)
    target["UITargetAppEnvironmentVariables"] = {}
    target["DependentProductPaths"] = [str(app), str(host), str(bundle)]
    target["OnlyTestIdentifiers"] = ["KazumiUITests/testPlayer"]
    return {"__xctestrun_metadata__": metadata, "KazumiUITests": target}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path, help="Kazumi_iphonesimulator*.xctestrun from build-for-testing")
    parser.add_argument("app", type=Path, help="Extracted Kazumi.app")
    parser.add_argument("output", type=Path, help="Path for a new .xctestrun file")
    args = parser.parse_args()
    if args.output.suffix != ".xctestrun":
        parser.error("Output must be a new .xctestrun file")
    data = plistlib.dumps(playback_plan(args.original, args.app))
    with args.output.open("xb") as stream:
        stream.write(data)


if __name__ == "__main__":
    main()
