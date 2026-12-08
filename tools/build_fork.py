#!/usr/bin/env python3
"""Build an installable SkillUp Forever ZIP with the pinned ForeverCore."""

import argparse
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

from tools.check_package import POLICY
from tools.forever_tools import embed, package, toc_version
from tools.forever_tools.visual_proof import packaged_runtime_files

ROOT = Path(__file__).resolve().parents[1]
NAME = "SkillUpForever"


def build(version: str, core: Path, output: Path) -> Path:
    pin = (ROOT / "tools/forever-core.txt").read_text().strip()
    tag = subprocess.check_output(["git", "-C", str(core), "describe", "--tags", "--exact-match"], text=True).strip()
    if tag != pin:
        raise ValueError(f"Expected ForeverCore {pin}, got {tag}")
    output.mkdir(parents=True, exist_ok=True)
    target = output / f"{NAME}-{version}.zip"
    with tempfile.TemporaryDirectory(dir=output) as scratch:
        stage = Path(scratch)
        addon = stage / NAME
        for path, source in packaged_runtime_files(ROOT).items():
            destination = addon / path
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, destination)
        for name in ("LICENSE", "THIRD_PARTY.md", "README.md", "LIQUIDITY.md"):
            shutil.copyfile(ROOT / name, addon / name)
        # The embedder stages files for BigWigs when it finds a checkout. This
        # directory is a standalone package, even when it lives under .release.
        ceiling = os.environ.get("GIT_CEILING_DIRECTORIES")
        os.environ["GIT_CEILING_DIRECTORIES"] = str(stage)
        try:
            embed.transform(addon, core, pin.removeprefix("v"))
        finally:
            if ceiling is None:
                del os.environ["GIT_CEILING_DIRECTORIES"]
            else:
                os.environ["GIT_CEILING_DIRECTORIES"] = ceiling
        toc_version.stamp(addon, version)
        problems = package.check(stage, POLICY)
        if problems:
            raise ValueError("\n".join(problems))

        archive = stage / target.name
        with ZipFile(archive, "w", ZIP_DEFLATED) as zip_file:
            for path in sorted(addon.rglob("*")):
                if path.is_file():
                    zip_file.write(path, path.relative_to(stage).as_posix())
        archive.replace(target)
    return target


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", required=True)
    parser.add_argument("--core", type=Path, default=ROOT / "forever-core")
    parser.add_argument("--output", type=Path, default=ROOT / ".release")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-[a-zA-Z0-9]+(?:[.-][a-zA-Z0-9]+)*)?", args.version):
        parser.error("--version must be a version such as 1.21.1-liquidity.1")
    try:
        print(build(args.version, args.core.resolve(), args.output.resolve()))
    except (OSError, ValueError, embed.EmbedError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"build: {error}\n")


if __name__ == "__main__":
    main()
