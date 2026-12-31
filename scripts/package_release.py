#!/usr/bin/env python3
"""Build the installable Forever archive from the addon's manifest."""

import argparse
import hashlib
from pathlib import Path
import re
import zipfile


SECRET_PATTERNS = {
    "private key": r"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----",
    "GitHub token": r"\b(?:gh[pousr]_[A-Za-z0-9]{30,255}|github_pat_[A-Za-z0-9_]{50,255})\b",
    "AWS access key": r"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b",
    "key or token assignment": r"(?im)^[ \t]*(?:local\s+)?(?:api[_-]?key|access[_-]?token|client[_-]?secret|password)\s*[:=]\s*['\"][^'\"\r\n]{12,}['\"]",
    "GitHub URL with embedded credentials": r"https?://[^/\s@]+@github\.com/",
    "local user path": r"(?i)(?:/(?:home|Users)/[^/\s\"']+/|\b[A-Z]:\\Users\\[^\\\s\"']+\\)",
    "character GUID": r"\bPlayer-\d+-[A-Fa-f0-9]{8}\b",
}
ADDONS = ("QuestLoom", "QuestLoomVoices")
LUA_NAME = re.compile(r"[A-Za-z][A-Za-z0-9_]*\.lua\Z")


def addon_source(root: Path, addon: str) -> Path:
    if addon not in ADDONS:
        raise ValueError(f"Unsupported addon: {addon}")
    return root if addon == "QuestLoom" else root / addon


def scan_text(name: str, data: bytes) -> None:
    """Fail on common secret patterns without echoing the matched value."""
    text = data.decode("utf-8")
    for label, pattern in SECRET_PATTERNS.items():
        match = re.search(pattern, text)
        if match:
            line = text.count("\n", 0, match.start()) + 1
            raise ValueError(f"{name}:{line}: possible {label}")


def release_files(root: Path, addon: str = "QuestLoom") -> tuple[str, dict[str, bytes]]:
    source = addon_source(root, addon)
    if source.is_symlink() or not source.is_dir():
        raise ValueError(f"{addon} must have a regular source directory")
    manifest_name = f"{addon}.toc"
    manifest_path = source / manifest_name
    if manifest_path.is_symlink() or not manifest_path.is_file():
        raise ValueError(f"{manifest_name} must be a regular file in the source directory")
    manifest = manifest_path.read_text(encoding="utf-8")
    version = re.search(r"(?m)^## Version: (\d+\.\d+\.\d+)[ \t]*$", manifest)
    if not version:
        raise ValueError(f"{manifest_name} must have a version in major.minor.patch form")
    entries = [line.strip() for line in manifest.splitlines() if line.strip() and not line.lstrip().startswith("#")]
    if not entries or any(not LUA_NAME.fullmatch(name) for name in entries):
        raise ValueError("The manifest may list only top-level addon Lua files")
    if len(entries) != len({name.lower() for name in entries}):
        raise ValueError("The manifest lists a Lua file more than once")

    # A bundled icon is TOC metadata rather than a Lua load-order entry.
    icon = re.search(rf"(?im)^## IconTexture:[ \t]*Interface\\AddOns\\{re.escape(addon)}\\([^\r\n]*)$", manifest)
    icon_name = icon[1].strip() if icon else None
    if icon and not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*\.png", icon_name, re.IGNORECASE):
        raise ValueError("The bundled icon must be a top-level PNG")

    files = {}
    names = [*entries, manifest_name, "README.md", "LICENSE"]
    if icon_name:
        names.append(icon_name)
    # The client discovers this file by name, outside the Lua load order.
    if "## X-Keybindings: Bindings.xml" in manifest.splitlines():
        names.append("Bindings.xml")
    textures = re.search(r"(?im)^## X-QuestAreaTextures:[ \t]*([^\r\n]*)$", manifest)
    swatches = textures[1].split() if textures else []
    if any(not re.fullmatch(r"Area[A-Za-z]+\.tga", name) for name in swatches):
        raise ValueError("Quest area textures must be top-level Area*.tga files")
    names.extend(swatches)
    if addon == "QuestLoomVoices":
        # Sound files are opened by path. Only bundle the named cast and scripts.
        races = "Dwarf Gnome Human NightElf Orc Skyborne Tauren Troll Undead".split()
        names.extend(f"{race}{sex}_{kind}{index}.ogg" for race in races for sex in "MF"
                     for kind in "fc" for index in range(1, 9))
    textures_by_key = {"StrategyIcon": ("Strategy.tga", 64), "RegionMask": ("RegionMask.tga", 128)}
    sizes = {}
    for key, (expected, size) in textures_by_key.items():
        match = re.search(rf"(?im)^## X-{key}:[ \t]*([^\r\n]*)$", manifest)
        if match:
            if match[1].strip() != expected:
                raise ValueError(f"X-{key} must be {expected}")
            names.append(expected)
            sizes[expected] = size
    for name in names:
        path = source / name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"{name} must be a regular file in the source directory")
        files[name] = path.read_bytes()
        if name == icon_name:
            if not files[name].startswith(b"\x89PNG\r\n\x1a\n"):
                raise ValueError(f"{name} must be a PNG")
        elif name.endswith(".ogg"):
            data = files[name]
            if not (4096 < len(data) < 256 * 1024 and data.startswith(b"OggS") and data[28:35] == b"\x01vorbis"):
                raise ValueError(f"{name} must be a short Ogg Vorbis clip")
        elif name in sizes:
            size = sizes[name]
            header = bytes.fromhex("000002000000000000000000") + bytes((size, 0, size, 0, 32, 8))
            if not files[name].startswith(header) or len(files[name]) != 18 + size * size * 4:
                raise ValueError(f"{name} must be an uncompressed {size}x{size} BGRA texture")
        elif name in swatches:
            # Only ship solid 8x8 BGRA swatches with no embedded metadata.
            header = bytes.fromhex("000002000000000000000000080008002008")
            pixel = files[name][18:21] + b"\xff"
            if len(pixel) != 4 or files[name] != header + pixel * 64:
                raise ValueError(f"{name} must be a solid 8x8 TGA")
        else:
            scan_text(name, files[name])
    if addon == "QuestLoomVoices":
        # Public QuestLoom snapshots omit the companion and its build tools.
        if __package__:
            from .narration import bundle
        else:
            from narration import bundle
        bundle(source, files)
    return version[1], files


def build(root: Path, output_dir: Path, addon: str = "QuestLoom") -> tuple[Path, str]:
    version, files = release_files(root, addon)
    output_dir.mkdir(parents=True, exist_ok=True)
    archive = output_dir / f"{addon}-{version}-forever.zip"
    expected = {f"{addon}/{name}": data for name, data in files.items()}
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for name, data in expected.items():
            # A fixed ZIP timestamp and permissions make the payload reproducible.
            entry = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            entry.external_attr = 0o100644 << 16
            if addon == "QuestLoomVoices":
                # File comments live in the central directory. The companion
                # updater can verify each changed member without the full ZIP.
                entry.comment = b"sha256:" + hashlib.sha256(data).hexdigest().encode("ascii")
            output.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(archive) as package:
        if package.testzip() or {name: package.read(name) for name in package.namelist()} != expected:
            raise ValueError("The built ZIP does not match its source files")
    return archive, hashlib.sha256(archive.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path("dist"))
    parser.add_argument("--addon", choices=ADDONS, default="QuestLoom")
    args = parser.parse_args()
    try:
        archive, digest = build(Path(__file__).resolve().parents[1], args.output_dir, args.addon)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Release package rejected: {error}\n")
    print(f"{digest}  {archive}")


if __name__ == "__main__":
    main()
