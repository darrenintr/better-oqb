#!/usr/bin/env python3
"""Apply Better OQB settings to generated Apple runner projects.

Flutter's ios/ and macos/ directories are generated locally and in CI rather
than tracked in this repository, so durable Apple-platform settings live here.
The script is idempotent and only edits files when they exist.
"""

from datetime import datetime
from pathlib import Path
import plistlib

ROOT = Path(__file__).resolve().parents[1]
BUNDLE_ID = "com.darrenintr.betteroqb"
DISPLAY_NAME = "Better OQB"


def write_plist(path: Path, values: dict[str, object]) -> None:
    if not path.exists():
        return
    with path.open("rb") as source:
        plist = plistlib.load(source)
    changed = False
    for key, value in values.items():
        if plist.get(key) != value:
            plist[key] = value
            changed = True
    if changed:
        with path.open("wb") as target:
            plistlib.dump(plist, target, sort_keys=False)


def replace_in_file(path: Path, old: str, new: str) -> None:
    if not path.exists():
        return
    text = path.read_text()
    if old in text:
        path.write_text(text.replace(old, new))


def configure_ios() -> None:
    ios = ROOT / "ios"
    write_plist(
        ios / "Runner" / "Info.plist",
        {
            "CFBundleDisplayName": DISPLAY_NAME,
            "CFBundleName": DISPLAY_NAME,
            # OQB does not use non-exempt encryption directly; answering this in
            # the bundle avoids an App Store/TestFlight processing question.
            "ITSAppUsesNonExemptEncryption": False,
        },
    )
    replace_in_file(
        ios / "Runner.xcodeproj" / "project.pbxproj",
        "com.example.betterOqb",
        BUNDLE_ID,
    )


def configure_macos() -> None:
    macos = ROOT / "macos"
    runner = macos / "Runner"
    for name in ("DebugProfile.entitlements", "Release.entitlements"):
        write_plist(
            runner / name,
            {
                "com.apple.security.app-sandbox": True,
                "com.apple.security.network.client": True,
            },
        )

    app_info = runner / "Configs" / "AppInfo.xcconfig"
    if app_info.exists():
        text = app_info.read_text()
        lines = []
        for line in text.splitlines():
            if line.startswith("PRODUCT_NAME ="):
                line = f"PRODUCT_NAME = {DISPLAY_NAME}"
            elif line.startswith("PRODUCT_BUNDLE_IDENTIFIER ="):
                line = f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}"
            elif line.startswith("PRODUCT_COPYRIGHT ="):
                line = f"PRODUCT_COPYRIGHT = Copyright © {datetime.now().year} Better OQB contributors. All rights reserved."
            lines.append(line)
        app_info.write_text("\n".join(lines) + "\n")

    replace_in_file(
        macos / "Runner.xcodeproj" / "project.pbxproj",
        "com.example.betterOqb",
        BUNDLE_ID,
    )

    window = runner / "MainFlutterWindow.swift"
    if window.exists():
        text = window.read_text()
        marker = "    self.setFrame(windowFrame, display: true)\n"
        minimum = "    self.minSize = NSSize(width: 720, height: 520)\n"
        if marker in text and minimum not in text:
            window.write_text(text.replace(marker, marker + minimum, 1))


def main() -> None:
    configure_ios()
    configure_macos()


if __name__ == "__main__":
    main()
