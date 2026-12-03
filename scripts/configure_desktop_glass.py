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
import plistlib
import re


def configure_main_flutter_window(swift_path: Path) -> None:
    text = swift_path.read_text(encoding="utf-8")
    anchor = "RegisterGeneratedPlugins(registry: flutterViewController)"
    if anchor not in text:
        return

    updated = text
    if "flutterViewController.backgroundColor = NSColor.clear" not in updated:
        updated = updated.replace(
            anchor,
            (
                "    self.isOpaque = false\n"
                "    self.backgroundColor = NSColor.clear\n"
                "    flutterViewController.backgroundColor = NSColor.clear\n\n"
                f"    {anchor}"
            ),
            1,
        )

    if 'app.muxis/external_audio' not in updated:
        channel_patch = (
            f"{anchor}\n\n"
            "    let audioChannel = FlutterMethodChannel(\n"
            '      name: "app.muxis/external_audio",\n'
            "      binaryMessenger: flutterViewController.engine.binaryMessenger\n"
            "    )\n"
            "    AppDelegate.externalAudioChannel = audioChannel\n"
            "    audioChannel.setMethodCallHandler { call, result in\n"
            "      switch call.method {\n"
            '      case "getInitialAudioFiles":\n'
            "        result(AppDelegate.drainPendingAudioFiles())\n"
            '      case "setDefaultAudioPlayer":\n'
            "        AppDelegate.setAsDefaultAudioPlayer { ok in\n"
            "          DispatchQueue.main.async { result(ok) }\n"
            "        }\n"
            "      default:\n"
            "        result(FlutterMethodNotImplemented)\n"
            "      }\n"
            "    }"
        )
        updated = updated.replace(anchor, channel_patch, 1)

    if updated != text:
        swift_path.write_text(updated, encoding="utf-8")


def configure_macos_app_delegate(app_delegate_path: Path) -> None:
    if not app_delegate_path.exists():
        return
    text = app_delegate_path.read_text(encoding="utf-8")
    if "drainPendingAudioFiles" in text:
        return

    entry_attr = "@main" if "@main" in text else "@NSApplicationMain"
    new_content = f"""import Cocoa
import CoreServices
import FlutterMacOS
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

{entry_attr}
class AppDelegate: FlutterAppDelegate {{
  static var externalAudioChannel: FlutterMethodChannel?
  private static var channelReady = false
  private static var pendingAudioFiles: [String] = []
  private static let queue = DispatchQueue(label: "app.muxis.external_audio")

  private static let audioExtensions: Set<String> = [
    "mp3", "flac", "wav", "m4a", "aac", "ogg", "opus", "wma", "aiff", "aif", "alac", "webm"
  ]

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {{
    return true
  }}

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {{
    return true
  }}

  override func application(_ application: NSApplication, open urls: [URL]) {{
    for url in urls where url.isFileURL {{
      let ext = url.pathExtension.lowercased()
      if AppDelegate.audioExtensions.contains(ext) {{
        AppDelegate.deliverOpenedAudioPath(url.path)
      }}
    }}
    super.application(application, open: urls)
  }}

  static func deliverOpenedAudioPath(_ path: String) {{
    var notifyNow = false
    queue.sync {{
      if channelReady && externalAudioChannel != nil {{
        notifyNow = true
      }} else if !pendingAudioFiles.contains(path) {{
        pendingAudioFiles.append(path)
      }}
    }}
    if notifyNow {{
      DispatchQueue.main.async {{
        externalAudioChannel?.invokeMethod("onOpenAudioFile", arguments: path)
      }}
    }}
  }}

  static func drainPendingAudioFiles() -> [String] {{
    return queue.sync {{
      channelReady = true
      let items = pendingAudioFiles
      pendingAudioFiles.removeAll()
      return items
    }}
  }}

  static func setAsDefaultAudioPlayer(completion: @escaping (Bool) -> Void) {{
    let bundleId = (Bundle.main.bundleIdentifier ?? "app.muxis.muxis") as CFString
    let legacyUtiList = [
      "public.mp3",
      "public.mpeg-4-audio",
      "org.xiph.flac",
      "com.microsoft.waveform-audio",
      "public.aiff-audio",
      "public.aac-audio",
      "org.xiph.ogg-vorbis",
      "public.audio"
    ]
    var anyOk = false
    for uti in legacyUtiList {{
      let status = LSSetDefaultRoleHandlerForContentType(uti as CFString, .all, bundleId)
      if status == noErr {{
        anyOk = true
      }}
    }}

    #if canImport(UniformTypeIdentifiers)
    if #available(macOS 12.0, *) {{
      let modernIdentifiers = [
        "public.mp3",
        "public.mpeg-4-audio",
        "org.xiph.flac",
        "com.microsoft.waveform-audio",
        "public.aiff-audio",
        "public.aac-audio"
      ]
      let types = modernIdentifiers.compactMap {{ UTType($0) }}
      if types.isEmpty {{
        completion(anyOk)
        return
      }}
      let group = DispatchGroup()
      var modernOk = anyOk
      for contentType in types {{
        group.enter()
        NSWorkspace.shared.setDefaultApplication(
          at: Bundle.main.bundleURL,
          toOpen: contentType
        ) {{ error in
          if error == nil {{
            modernOk = true
          }}
          group.leave()
        }}
      }}
      group.notify(queue: .main) {{
        completion(modernOk)
      }}
      return
    }}
    #endif

    completion(anyOk)
  }}
}}
"""
    app_delegate_path.write_text(new_content, encoding="utf-8")


def configure_macos_info_plist(plist_path: Path) -> None:
    if not plist_path.exists():
        return
    with plist_path.open("rb") as f:
        plist = plistlib.load(f)

    plist["CFBundleDisplayName"] = "MUXIS"
    plist["CFBundleName"] = "MUXIS"

    doc_types = list(plist.get("CFBundleDocumentTypes") or [])
    has_audio = any(
        isinstance(entry, dict) and entry.get("CFBundleTypeName") == "MUXIS Audio File"
        for entry in doc_types
    )
    if not has_audio:
        doc_types.append(
            {
                "CFBundleTypeName": "MUXIS Audio File",
                "CFBundleTypeRole": "Viewer",
                "LSHandlerRank": "Alternate",
                "LSItemContentTypes": [
                    "public.audio",
                    "public.mp3",
                    "public.mpeg-4-audio",
                    "org.xiph.flac",
                    "com.microsoft.waveform-audio",
                    "public.aiff-audio",
                    "public.aac-audio",
                    "org.xiph.ogg-vorbis",
                ],
                "CFBundleTypeExtensions": [
                    "mp3",
                    "flac",
                    "m4a",
                    "aac",
                    "wav",
                    "ogg",
                    "opus",
                    "wma",
                    "aiff",
                    "aif",
                    "alac",
                    "webm",
                ],
            }
        )
        plist["CFBundleDocumentTypes"] = doc_types

    with plist_path.open("wb") as f:
        plistlib.dump(plist, f, sort_keys=False)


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

    app_delegate = macos_dir / "Runner" / "AppDelegate.swift"
    configure_macos_app_delegate(app_delegate)

    info_plist = macos_dir / "Runner" / "Info.plist"
    configure_macos_info_plist(info_plist)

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
