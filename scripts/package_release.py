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
RELEASE_DOCS = ("QuestLoom.toc", "README.md", "LICENSE")
LUA_NAME = re.compile(r"[A-Za-z][A-Za-z0-9_]*\.lua\Z")


def scan_text(name: str, data: bytes) -> None:
    """Fail on common secret patterns without echoing the matched value."""
    text = data.decode("utf-8")
    for label, pattern in SECRET_PATTERNS.items():
        match = re.search(pattern, text)
        if match:
            line = text.count("\n", 0, match.start()) + 1
            raise ValueError(f"{name}:{line}: possible {label}")


def release_files(root: Path) -> tuple[str, dict[str, bytes]]:
    manifest = (root / "QuestLoom.toc").read_text(encoding="utf-8")
    version = re.search(r"(?m)^## Version: (\d+\.\d+\.\d+)[ \t]*$", manifest)
    if not version:
        raise ValueError("QuestLoom.toc must have a version in major.minor.patch form")
    entries = [line.strip() for line in manifest.splitlines() if line.strip() and not line.lstrip().startswith("#")]
    if not entries or any(not LUA_NAME.fullmatch(name) for name in entries):
        raise ValueError("The manifest may list only top-level addon Lua files")
    if len(entries) != len({name.lower() for name in entries}):
        raise ValueError("The manifest lists a Lua file more than once")

    # A bundled icon is TOC metadata rather than a Lua load-order entry.
    icon = re.search(r"(?im)^## IconTexture:[ \t]*Interface\\AddOns\\QuestLoom\\([^\r\n]*)$", manifest)
    icon_name = icon[1].strip() if icon else None
    if icon and not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*\.png", icon_name, re.IGNORECASE):
        raise ValueError("The bundled icon must be a top-level PNG")

    files = {}
    names = [*entries, *RELEASE_DOCS]
    if icon_name:
        names.append(icon_name)
    for name in names:
        path = root / name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"{name} must be a regular file in the source directory")
        files[name] = path.read_bytes()
        if name == icon_name:
            if not files[name].startswith(b"\x89PNG\r\n\x1a\n"):
                raise ValueError(f"{name} must be a PNG")
        else:
            scan_text(name, files[name])
    return version[1], files


def build(root: Path, output_dir: Path) -> tuple[Path, str]:
    version, files = release_files(root)
    output_dir.mkdir(parents=True, exist_ok=True)
    archive = output_dir / f"QuestLoom-{version}-forever.zip"
    expected = {f"QuestLoom/{name}": data for name, data in files.items()}
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for name, data in expected.items():
            # A fixed ZIP timestamp and permissions make the payload reproducible.
            entry = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            entry.external_attr = 0o100644 << 16
            output.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(archive) as package:
        if package.testzip() or {name: package.read(name) for name in package.namelist()} != expected:
            raise ValueError("The built ZIP does not match its source files")
    return archive, hashlib.sha256(archive.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path("dist"))
    args = parser.parse_args()
    try:
        archive, digest = build(Path(__file__).resolve().parents[1], args.output_dir)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Release package rejected: {error}\n")
    print(f"{digest}  {archive}")


if __name__ == "__main__":
    main()
