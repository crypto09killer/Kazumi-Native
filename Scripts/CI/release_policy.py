"""Release invariants shared by local rehearsals, tag builds and artifact checks."""
from dataclasses import dataclass
import hashlib
from pathlib import Path, PurePosixPath
import re
import stat
import zipfile

NUMBER = r"(?:0|[1-9][0-9]*)"
VERSION = rf"{NUMBER}\.{NUMBER}\.{NUMBER}"
PLATFORMS = {
    "ios": ("iOS-iPadOS", "app.kazuminative.viewer", "iphoneos", "27.0", ("arm64",), "Unsigned"),
    "macos": ("macOS", "app.kazuminative.viewer.mac", "macosx", "26.0", ("arm64",), "AdHoc"),
}


def parse_tag(tag, version):
    match = re.fullmatch(rf"(?:(ios|macos)-)?v({VERSION})", tag)
    if not match or match[2] != version:
        raise ValueError(f"标签 {tag!r} 与版本 {version!r} 不匹配")
    return (match[1],) if match[1] else ("ios", "macos")


def read_version(path):
    """Require one literal declaration per setting, regardless of other xcconfig syntax."""
    text = Path(path).read_text(encoding="utf-8")
    values = {}
    for key, pattern in (("MARKETING_VERSION", VERSION), ("CURRENT_PROJECT_VERSION", "[1-9][0-9]*")):
        lines = [line.strip() for line in text.splitlines() if line.lstrip().startswith(key)]
        if len(lines) != 1 or not (match := re.fullmatch(rf"{key}\s*=\s*({pattern})", lines[0])):
            raise ValueError(f"版本配置缺少唯一且有效的 {key}")
        values[key] = match[1]
    return values["MARKETING_VERSION"], values["CURRENT_PROJECT_VERSION"]


def validate_previous(version, build, next_version, next_build):
    if not re.fullmatch(VERSION, version) or not re.fullmatch(r"[1-9][0-9]*", build):
        raise ValueError("升级基线需要三段版本和正整数构建号")
    if tuple(map(int, version.split("."))) > tuple(map(int, next_version.split("."))) or int(build) >= int(next_build):
        raise ValueError("升级检查需要不高于当前版本且构建号更小的基线")


def digest(path):
    sha = hashlib.sha256()
    with Path(path).open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            sha.update(chunk)
    return sha.hexdigest()


@dataclass(frozen=True)
class Plan:
    tag: str
    version: str
    build: str
    commit: str
    rehearsal: bool

    def __post_init__(self):
        parse_tag(self.tag, self.version)
        if not re.fullmatch(r"[1-9][0-9]*", self.build) or not re.fullmatch(r"[a-f0-9]{40}", self.commit):
            raise ValueError("需要正整数构建号和完整的小写 Git 提交 SHA")

    @property
    def platforms(self):
        return parse_tag(self.tag, self.version)

    @property
    def source(self):
        return f"Kazumi-Apple-{self.version}-build{self.build}-{self.commit[:12]}-Source.zip"

    def filename(self, platform, extension):
        if platform not in self.platforms or extension not in {"ios": ("ipa",), "macos": ("zip", "dmg")}[platform]:
            raise ValueError(f"标签 {self.tag} 不包含 {platform} {extension}")
        name, _, _, _, architectures, signing = PLATFORMS[platform]
        if platform == "macos":
            name += "-" + "-".join(architectures)
        return f"Kazumi-{name}-{self.version}-build{self.build}-{self.commit[:12]}-{signing}.{extension}"

    def packages(self):
        if "ios" in self.platforms:
            yield "ios", self.filename("ios", "ipa")
        if "macos" in self.platforms:
            yield "macos", self.filename("macos", "zip")
            yield "macos", self.filename("macos", "dmg")

    def validate_info(self, platform, info):
        _, identifier, sdk, minimum, _, _ = PLATFORMS[platform]
        required = {
            "CFBundleIdentifier": identifier,
            "CFBundleShortVersionString": self.version,
            "CFBundleVersion": self.build,
            "CFBundleExecutable": "Kazumi",
            "KazumiSourceCommit": self.commit,
            "DTPlatformName": sdk,
            "MinimumOSVersion" if platform == "ios" else "LSMinimumSystemVersion": minimum,
        }
        if platform == "ios":
            required["UIDeviceFamily"] = [1, 2]
        for key, expected in required.items():
            if info.get(key) != expected:
                raise ValueError(f"{platform} {key} 应为 {expected!r}，实际为 {info.get(key)!r}")

    def metadata(self, folder):
        common = {"version": self.version, "build": self.build, "commit": self.commit}
        packages = []
        for platform, name in self.packages():
            label, identifier, _, minimum, architectures, signing = PLATFORMS[platform]
            packages.append({
                **common, "file": name, "platform": label, "bundleID": identifier,
                "minimumOS": minimum, "architectures": list(architectures), "signing": signing,
                "notarized": False, "sha256": digest(folder / name), "bytes": (folder / name).stat().st_size,
            })
        return {**common, "tag": self.tag, "rehearsal": self.rehearsal, "packages": packages,
                "source": {"file": self.source, "sha256": digest(folder / self.source),
                           "url": f"https://github.com/styxyyc/Kazumi-Native/tree/{self.commit}"}}


def validate_zip(archive, root):
    """Only relative regular files below one requested prefix may be extracted."""
    seen = set()
    content = []
    with zipfile.ZipFile(archive) as package:
        for entry in package.infolist():
            path = PurePosixPath(entry.filename)
            name = entry.filename.removesuffix("/")
            mode = stat.S_IFMT(entry.external_attr >> 16)
            if (str(path) != name or path.is_absolute() or ".." in path.parts or "\\" in name
                    or not (path == PurePosixPath(root) or PurePosixPath(root) in path.parents)
                    or name.casefold() in seen or mode not in (0, stat.S_IFREG, stat.S_IFDIR)
                    or entry.flag_bits & 1):
                raise ValueError(f"压缩包内有异常或重复路径 {entry.filename!r}")
            seen.add(name.casefold())
            if not entry.is_dir():
                content.append(name)
        if not content or package.testzip() is not None:
            raise ValueError(f"{archive} 为空或已损坏")
    return content
