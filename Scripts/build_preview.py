#!/usr/bin/env python3
"""Build a separate Quern Preview app with a synthetic, isolated library. Never installs or launches."""
import argparse
import os
from pathlib import Path
import plistlib
import shutil
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--skip-build", action="store_true", help="Package an already-built Debug Quern.app")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    if not args.skip_build:
        environment = dict(os.environ, SKIP_DMG="1", SKIP_INSTALL="1", SKIP_LAUNCH="1")
        subprocess.run([str(root / "build_app.sh")], cwd=root, env=environment, check=True)
    source = root / "Quern.app"
    if not source.is_dir():
        parser.error("Build Quern.app first or run without --skip-build")
    destination = root / ".build" / "preview" / "Quern Preview.app"
    if destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(source, destination, symlinks=True)
    # The preview must not register the real app's widget or URL scheme.
    plugins = destination / "Contents" / "PlugIns"
    if plugins.exists():
        shutil.rmtree(plugins)
    info = destination / "Contents" / "Info.plist"
    with info.open("rb") as stream:
        metadata = plistlib.load(stream)
    metadata.update(CFBundleIdentifier="com.quern.preview", CFBundleName="Quern Preview",
                    CFBundleDisplayName="Quern Preview",
                    QuernPreviewDirectory=str(root / ".build" / "preview" / "library"),
                    LSEnvironment={"QUERN_PREVIEW_DIRECTORY": str(root / ".build" / "preview" / "library")})
    for key in ("CFBundleURLTypes", "CFBundleDocumentTypes"):
        metadata.pop(key, None)
    with info.open("wb") as stream:
        plistlib.dump(metadata, stream)
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", str(destination)], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(destination)], check=True)
    print(f"Preview ready: {destination}")
    print("Uses synthetic data. The installed Quern app has not been replaced.")


if __name__ == "__main__":
    main()
