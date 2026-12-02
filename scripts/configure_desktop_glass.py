#!/usr/bin/env python3
"""
Configures generated macOS desktop scaffolding (`flutter create --platforms=macos`)
so MUXIS's floating frameless Mini Player supports crystal-clear transparency:
  1. `macos/Runner/MainFlutterWindow.swift`: enables non-opaque `NSWindow` and
     clear `FlutterViewController` backing so `flutter_acrylic` + `ClipRRect` render
     rounded transparent corners with zero black/white border artifacts.
  2. `macos/Podfile` & `project.pbxproj`: raises deployment target to 10.15 for
     compatibility with `flutter_acrylic` / `macos_window_utils` on macOS runners.
"""

from pathlib import Path
import re


def configure_main_flutter_window(swift_path: Path) -> None:
    text = swift_path.read_text(encoding="utf-8")
    if "flutterViewController.backgroundColor = NSColor.clear" in text:
        return

    anchor = "RegisterGeneratedPlugins(registry: flutterViewController)"
    patch = (
        "    self.isOpaque = false\n"
        "    self.backgroundColor = NSColor.clear\n"
        "    flutterViewController.backgroundColor = NSColor.clear\n\n"
        f"    {anchor}"
    )
    if anchor in text:
        text = text.replace(anchor, patch, 1)
        swift_path.write_text(text, encoding="utf-8")


def configure_macos_podfile(podfile_path: Path) -> None:
    text = podfile_path.read_text(encoding="utf-8")
    updated = re.sub(
        r"(?m)^#?\s*platform\s*:osx,\s*'10\.1[0-4](?:\.\d+)?'",
        "platform :osx, '10.15'",
        text,
    )
    if updated == text and "platform :osx" not in text:
        updated = "platform :osx, '10.15'\n" + text
    if updated != text:
        podfile_path.write_text(updated, encoding="utf-8")


def configure_macos_pbxproj(pbxproj_path: Path) -> None:
    text = pbxproj_path.read_text(encoding="utf-8")
    updated = re.sub(
        r"MACOSX_DEPLOYMENT_TARGET\s*=\s*10\.1[0-4](?:\.\d+)?;",
        "MACOSX_DEPLOYMENT_TARGET = 10.15;",
        text,
    )
    if updated != text:
        pbxproj_path.write_text(updated, encoding="utf-8")


def configure_macos_entitlements(macos_dir: Path) -> None:
    keys_needed = [
        ("com.apple.security.files.downloads.read-write", "<true/>"),
        ("com.apple.security.assets.music.read-write", "<true/>"),
    ]
    for name in ("DebugProfile.entitlements", "Release.entitlements"):
        ent_path = macos_dir / "Runner" / name
        if not ent_path.exists():
            continue
        text = ent_path.read_text(encoding="utf-8")
        changed = False
        for key, val in keys_needed:
            if key not in text and "</dict>" in text:
                entry = f"\t<key>{key}</key>\n\t{val}\n</dict>"
                text = text.replace("</dict>", entry, 1)
                changed = True
        if changed:
            ent_path.write_text(text, encoding="utf-8")


def main() -> None:
    macos_dir = Path.cwd() / "macos"
    if not macos_dir.exists():
        print("No macos/ directory found; skipping macOS glass configuration.")
        return

    swift = macos_dir / "Runner" / "MainFlutterWindow.swift"
    if swift.exists():
        configure_main_flutter_window(swift)

    podfile = macos_dir / "Podfile"
    if podfile.exists():
        configure_macos_podfile(podfile)

    pbxproj = macos_dir / "Runner.xcodeproj" / "project.pbxproj"
    if pbxproj.exists():
        configure_macos_pbxproj(pbxproj)

    configure_macos_entitlements(macos_dir)

    print("Configured macOS transparent MainFlutterWindow.swift & 10.15 target.")


if __name__ == "__main__":
    main()
