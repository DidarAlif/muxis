<div align="center">
  <img src="website/assets/muxis_app_icon.png" alt="MUXIS App Icon" width="112" />
  <h1>MUXIS — PRISMATIC AURA</h1>
  <p><strong>Cross-Platform Music Streaming, Global Radio &amp; Lossless Audio Player</strong></p>
  <p>
    <a href="https://github.com/DidarAlif/muxis/releases/latest">
      <img src="https://img.shields.io/github/v/release/DidarAlif/muxis?style=for-the-badge&color=00F2FE" alt="Latest Release" />
    </a>
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/license-Proprietary%20Freeware-blue.svg?style=for-the-badge" alt="License: Proprietary Freeware" />
    </a>
    <img src="https://img.shields.io/badge/platforms-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20Android%20%7C%20iOS%20%7C%20Web-4FACFE?style=for-the-badge" alt="Platforms" />
  </p>
  <p>
    <a href="https://muxis.pages.dev/">Official Website</a> •
    <a href="https://muxis.pages.dev/download.html">Download Installers</a> •
    <a href="https://muxis.pages.dev/app/">Launch Web / iOS PWA</a> •
    <a href="https://muxis.pages.dev/documentation.html">Documentation</a> •
    <a href="https://github.com/DidarAlif/muxis/releases">All Releases</a> •
    <a href="#2-screenshots">Screenshots</a>
  </p>
</div>

---

## 1. Overview

**MUXIS** by **A Leaf ORG** is a high-fidelity cross-platform music streaming, global live radio, and local lossless audio player application. Built around a liquid-glass visual design system (**Prismatic Aura**), MUXIS brings your local audio collection together with **YouTube Music**, **Spotify**, **SoundCloud**, and live **Global FM / Online Radio** stations in one cohesive desktop, mobile, and Web PWA experience.

### Key Capabilities:
- **Multi-Platform Streaming Integrations:** Interactive sign-in and library sync across **YouTube Music**, **Spotify**, and **SoundCloud**, bringing playlists, liked tracks, and personalized mixes alongside local files.
- **Unified Audio Core & Virtualized Library:** Gapless playback of local audio (`FLAC`, `ALAC`, `WAV`, `AIFF`, `MP3`, `AAC`, `M4A`, `OGG`, `OPUS`) with instant sorting (`A–Z`, Artist, Duration, Source), keyword preset chips, and whole-device library scanning.
- **Prismatic Aura Liquid Glass UI:** Translucent frosted-glass surfaces, ambient artwork illumination, a compact floating desktop mini-player, and full-screen **Studio Spectrum Stage** harmonic visualizer.
- **Audio Studio & 10-Band Parametric DSP Console:** Hardware-inspired mastering console spanning `32 Hz` to `16 kHz` with curated presets (`Prismatic Neon`, `Sub-Bass Thump`, `Vocal Clarity`, etc.), Sub-Bass drive, Treble Air, Spatial Reverb, Karaoke Vocal Cut, Speed/Pitch modulation, A/B comparison, and dual L/R analog VU meters.
- **Global FM & Radio Tuner:** Country-based station browsing, dial tuning, and instant playback across global online radio stations.
- **Encrypted Cloud Sync & In-App Self-Updater:** Optional cross-device playlist/EQ/history sync via MUXIS Cloud (`v1.2.31+`), automatic GitHub Releases update detection, and mandatory SHA-256 package verification before installation.

---

## 2. Screenshots

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/home.jpg" alt="MUXIS Home & Stream Hubs" />
      <br /><sub><strong>Home &amp; Stream Hubs</strong> — Personalized shelves across YouTube Music, Spotify &amp; SoundCloud</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/library.jpg" alt="MUXIS Your Library" />
      <br /><sub><strong>Your Library</strong> — Virtualized multi-source track list, keyword presets &amp; sort controls</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/spectrum_stage.jpg" alt="MUXIS Studio Spectrum Stage" />
      <br /><sub><strong>Studio Spectrum Stage</strong> — Full-screen real-time harmonic visualizer &amp; playback transport</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/audio_studio_dsp.jpg" alt="MUXIS Audio Studio 10-Band DSP" />
      <br /><sub><strong>Audio Studio &amp; 10-Band DSP</strong> — Studio mastering console, parametric EQ curve &amp; rotary pots</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/screenshots/mini_player.png" alt="MUXIS Floating Mini-Player" width="420" />
  <br /><sub><strong>Compact Floating Mini-Player</strong> — Always-accessible taskbar-height dock with transparency mode</sub>
</div>

---

## 3. Official Downloads

Download the latest verified release from **[muxis.pages.dev/download.html](https://muxis.pages.dev/download.html)** or **[GitHub Releases](https://github.com/DidarAlif/muxis/releases/latest)**:

| Platform | Package | Notes |
| :--- | :--- | :--- |
| **Windows (x64)** | `Muxis-Windows-x64-Setup.exe` / `Muxis-Windows-x64.zip` | Native WASAPI + Media Foundation PCM DSP |
| **Android** | `Muxis-Android.apk` / `Muxis-Android.aab` | Signed release builds supporting smooth in-place upgrades |
| **iOS & iPadOS** | [Web App (PWA)](https://muxis.pages.dev/app/) / `Muxis-iOS.ipa` | Zero-PC Safari PWA ("Add to Home Screen") + unsigned `.ipa` |
| **macOS** | `Muxis-macOS-Universal.dmg` | Universal binary for Apple Silicon &amp; Intel |
| **Linux (x86_64)** | `Muxis-Linux-x64.tar.gz` | Portable GTK3 bundle with PulseAudio / PipeWire &amp; MPRIS |
| **Verification** | `checksums-sha256.txt` | Published on every release for binary integrity verification |

### Verifying Downloaded Packages (SHA-256)
Every official release includes `checksums-sha256.txt`. Verify your download before installing:
```powershell
# Windows PowerShell
Get-FileHash .\Muxis-Windows-x64-Setup.exe -Algorithm SHA256
```
```bash
# macOS / Linux
sha256sum -c checksums-sha256.txt --ignore-missing
```

---

## 4. Visual Identity & Brand System

<p align="center">
  <img src="website/assets/muxis_mark.png" alt="MUXIS Ribbon Mark" height="72" />
  &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;
  <img src="website/assets/muxis_app_icon.png" alt="MUXIS Launcher Icon" height="72" />
</p>

- **Electric Cyan:** `#00F2FE` (Primary active audio indicator and scrub thumb)
- **Prismatic Blue:** `#4FACFE` (Mid-tone frequency accent)
- **Velvet Violet:** `#7F00FF` (Harmonic secondary gradient accent)
- **Neon Magenta:** `#E100FF` (Dynamic highlights and favorite indicators)
- **Obsidian Dark Surfaces:** `#090B10` / `#111520` / `#191F2D` / `#252D40`

---

## 5. Desktop Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Space` | Play / Pause |
| `Ctrl + Right` | Skip to Next Track |
| `Ctrl + Left` | Return to Previous Track / Beginning |
| `Ctrl + Up` | Increase Volume (+5%) |
| `Ctrl + Down` | Decrease Volume (-5%) |
| `Ctrl + K` / `Ctrl + F` | Open Command Palette &amp; Search |
| `Ctrl + L` | Jump to Your Music Library |

---

## 6. Licensing & Compliance

- Copyright © 2026 **DidarAlif / A Leaf ORG**. All Rights Reserved.
- Licensed under the **[MUXIS Proprietary Software License](LICENSE)**: official binary releases and the official Web PWA (`https://muxis.pages.dev/app/`) are free for personal, non-commercial use.
- This repository distributes official release packages, SHA-256 checksums, and website/documentation assets only. Application source code and backend infrastructure are private and proprietary; cloning, reconstructing, rebranding, or redistributing unauthorized builds is prohibited.
- **Third-Party Trademarks & Disclaimer:** YouTube Music, Spotify, SoundCloud, and Radio Browser belong to their respective owners. MUXIS is an independent cross-platform client and is not affiliated with, sponsored by, or endorsed by any third-party service.
