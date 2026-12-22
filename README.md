# MacNinja

<p align="center">
  <img src="docs/assets/macninja-icon.png" width="112" height="112" alt="MacNinja app icon"><br>
  <b>Move silent. Clean deep.</b><br>
  A free, friendly Mac care app — cleanup, app management, storage exploration, and system checks. No subscription, no telemetry, no scare tactics.
</p>

MacNinja is a **reskin of [PureMac](https://github.com/momenbasel/PureMac)** (MIT, by Momen Basel and contributors): every scanning, cleanup and safety feature is PureMac's, unchanged. What changed is the presentation layer — a calmer, more legible, more polished interface inspired by the best of modern Mac utilities (integrated sidebar with per-tool colour coding, hero intros, frosted cards, one obvious primary action per screen), with MacNinja's own violet-canvas, magenta-and-mint identity (ninja mascot included).

- **Free forever.** No accounts, no trials, no paywalls — the PureMac promise, kept.
- **No telemetry, ever.** Local scans work offline; the app doesn't know you exist.
- **Honest by design.** Neutral facts ("4.6 GB of caches found"), never fake urgency; purgeable space is shown for transparency but never marketed as reclaimable junk.
- **Upstream-friendly by construction.** The reskin lives almost entirely in new files (`PureMac/NinjaKit/`) plus small, documented edits to theme/view files, so PureMac releases can be absorbed with routine merges. See [docs/MACNINJA-RESKIN.md](docs/MACNINJA-RESKIN.md).

## Features (all PureMac's, unchanged)

- **Overview / Smart Scan** — review accessible locations, results largest-first, with a receipt that separates Trash moves from permanent removals (with Put Back where supported).
- **App Uninstaller** — 10-level matching engine finds everything an app left behind; three sensitivity tiers; Apple system apps protected. Finder Services: right-click any app → *Uninstall with MacNinja*.
- **Leftovers (Orphan Finder)**, **System Cleaner** (System Junk, User Cache, AI Apps, Mail Files, Trash Bins, Large & Old, Xcode/Brew/Node/Dev/Docker/Rust caches), **Space Explorer**, **Duplicate Finder** (SHA-256, keeper-protected), **Similar Photos** (perceptual hashes, review-only), **Apple Features & Storage**, **Protection** (Gatekeeper/FileVault/firewall/SIP/XProtect audit — a configuration check, not an antivirus), **Performance** (live CPU/memory, startup items, local snapshots), **App Updates** (Homebrew casks), **Scheduled Cleaning**, full **Settings** (appearance, language, FDA, safety, sounds).

Full feature documentation: the upstream [PureMac README](https://github.com/momenbasel/PureMac#-what-it-does) — it describes this app's engine exactly.

MacNinja is open source under the MIT License. Source lives at [Zacattackjuice/MacNinja](https://github.com/Zacattackjuice/MacNinja); builds ship from the [release channel](https://github.com/Zacattackjuice/MacNinja-Releases/releases), and the application checks its `appcast.json` feed, verifies each download's SHA-256 and installs updates in place.

## Installing (unsigned build)

Download the latest ZIP from the release channel, unzip it, and move
`MacNinja.app` to Applications. The build is **not notarized** (no paid Apple
Developer ID yet), so macOS may block the first launch:

- Right-click `MacNinja.app` in Applications and choose **Open**, then confirm.
- Or run: `xattr -dr com.apple.quarantine /Applications/MacNinja.app`

Updates installed from inside the app are already quarantine-free, so this is
only needed for the very first install.

## Build from source

```bash
brew install xcodegen   # or download the prebuilt XcodeGen binary
git clone https://github.com/Zacattackjuice/MacNinja.git && cd MacNinja
xcodegen generate
xcodebuild -project PureMac.xcodeproj -scheme PureMac -configuration Release \
  -derivedDataPath build build
open build/Build/Products/Release/MacNinja.app
```

Requires macOS 13+ and Xcode 16.4+ (see `project.yml`). The Xcode project/scheme/folder names intentionally remain `PureMac` — that is what makes upstream merges painless; only the product name, bundle ID (`com.macninja.app`) and presentation changed.

## Updating from upstream PureMac

```bash
git remote add upstream https://github.com/momenbasel/PureMac.git   # once
git fetch upstream
git merge upstream/main     # resolve only in the files listed in docs/MACNINJA-RESKIN.md
```

## Permissions

Full Disk Access (as with PureMac, the app asks macOS for the deepest permission only so it can *see* protected caches/containers; deletion behaviour is explicit, confirmed, and reviewable — see upstream's security notes). No telemetry. The only automatic network call is the update-feed check (launch + daily); it can be skipped from Settings and failures never interrupt the app.

## MacNinja additions (on top of PureMac)

- **Menu-bar tray panel** — Slide-out panel showing a **Needs attention** card (downloaded apps waiting for manual approval in Privacy & Security → Security, with a Review button that opens the right pane), storage, battery health, memory with top apps to quit, CPU, Wi-Fi throughput, Speed Test shortcut, open ports and scan schedule. Cards can be toggled on or off in **Settings → Tray**. Closing the window keeps MacNinja running from the menu bar (no Dock icon) until you reopen it.
- **Notifications** — optional local alerts when an app needs manual security approval, a scheduled clean is due, storage crosses 25% milestones (25/50/75/100%), memory goes over 75%, or a new TCP/UDP port opens. Each alert type (including **New ports**) can be muted independently in **Settings → Notifications**. Clicking a notification takes you to the relevant MacNinja page or Privacy & Security setting.
- **Speed Test** (My Tools) — Cloudflare edge latency, download and upload test.
- **Ports** (My Tools + tray card) — live overview of local TCP and UDP ports in use, with protocol, bind address, process and PID. IP-address rows open in your browser; any port can be closed from the page after confirmation (quits the owning process).
- **Web Connections** (Care) — integrates [PureFence](https://github.com/momenbasel/purefence) (MIT): live connections, rules, profiles and blocklists, plus optional unsigned host-wide enforcement via `/etc/hosts` and a macOS `pf` anchor after administrator approval.
- **Apple Intelligence removal** (My Tools + featured on Overview) — integrates only the Apple Intelligence part of [RemoveMacAI](https://github.com/omlahore/RemoveMacAI) (MIT, with [pared](https://github.com/4evy/pared) MIT attribution). Available on macOS 15.1 and later; it turns off chosen Apple Intelligence features via a configuration profile you approve in System Settings, asks Apple's asset service to delete downloaded models, and lets you remove the profile to turn everything back on.

## License, attribution & disclaimer

MacNinja is **MIT-licensed** — see [`LICENSE`](LICENSE). It is a fork/reskin of
[PureMac](https://github.com/momenbasel/PureMac) by **Momen Basel and
contributors**; the upstream MIT notice is retained in full and engine credit
belongs upstream. If PureMac saved you disk space, star
[the original](https://github.com/momenbasel/PureMac/stargazers).

Bundled / adapted third-party components, each under the MIT License with its
full notice reproduced in [`docs/THIRD-PARTY-NOTICES.txt`](docs/THIRD-PARTY-NOTICES.txt)
(also bundled in the app under **Settings → About → Third-Party Notices & Disclaimer**):

| Component | Used for | Copyright |
|---|---|---|
| [PureMac](https://github.com/momenbasel/PureMac) | Upstream engine and app | © 2026 PureMac Contributors |
| [PureFence](https://github.com/momenbasel/purefence) | Web Connections data layer (rules, matcher, monitor, blocklists) | © 2026 Moamen Basel |
| [RemoveMacAI](https://github.com/omlahore/RemoveMacAI) | Apple Intelligence removal feature and UAF bridge | © 2026 omlahore |
| [pared](https://github.com/4evy/pared) | Apple Unified Asset Framework mapping used by RemoveMacAI | © 2026 4evy |
| [Phosphor Icons](https://github.com/phosphor-icons/swift) | Vendored filled UI glyphs | © 2023 Phosphor Icons |

**Disclaimer.** MacNinja is provided **“as is”**, without warranty of any kind,
express or implied. **You use it entirely at your own risk.** To the maximum
extent permitted by applicable law, the authors, copyright holders and
contributors are **not liable** for any claim, damages or other liability —
whether in contract, tort or otherwise — arising from, out of or in connection
with the software or its use, including loss or damage to data, files,
applications, settings, configuration profiles, model files, network access or
system availability. Read the full [`DISCLAIMER.md`](DISCLAIMER.md) and
[`docs/THIRD-PARTY-NOTICES.txt`](docs/THIRD-PARTY-NOTICES.txt) before using
features that delete files or make system-level changes (Cleanup/Uninstaller,
Web Connections host-wide protection, Apple Intelligence removal).

**No affiliation.** MacNinja is not affiliated with, endorsed by or sponsored
by Apple Inc., PureMac, PureFence, RemoveMacAI, pared or Phosphor Icons. Apple,
macOS, Apple Intelligence, Siri, Xcode, Safari and other Apple marks are
trademarks of Apple Inc.

All MacNinja visuals, colours and icons are original (the ninja logo artwork was supplied for MacNinja).
