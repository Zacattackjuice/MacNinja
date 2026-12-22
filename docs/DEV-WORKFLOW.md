# MacNinja dev workflow — rapid iteration

One command: `./scripts/dev.sh` (initial build + launch, then watches).
`--once` = build+launch once. `--no-launch` = build only.

## The two loops

| Loop | Latency | Use for |
|---|---|---|
| **Xcode Previews** (`PureMac/Previews/PreviewFixtures.swift`) | ~instant, no build/launch | UI bodies, NinjaKit tokens/components, layouts. Open in Xcode → Resume. Edits re-render live in canvas |
| **`scripts/dev.sh` watcher** | ~3s incremental build + relaunch | Anything previews can't show: real views with services, settings, navigation, assets |

Previews are `#if DEBUG` only and unreferenced by production code — zero
Release impact, zero upstream conflict surface.

## Why builds felt slow before (measured)

Incremental builds were never the problem — on this machine, pinned-flag
incremental builds measured: no-op **2.9s**, leaf view touch **3.1s**,
`NinjaTheme` touch (fan-out) **2.5s**. The overhead came from invalidation:

1. **Universal arch by default** (`ARCHS="arm64 x86_64"`, `ONLY_ACTIVE_ARCH=NO`
   in `project.yml`) — every GUI/default build compiles two slices; you only
   run one. Dev builds pin `ARCHS=arm64 ONLY_ACTIVE_ARCH=YES`.
2. **Flag toggling** — alternating signing on/off or arch sets between
   commands invalidates the whole build graph. `dev.sh` pins one flag set:
   Debug, arm64-only, `CODE_SIGNING_ALLOWED=NO`, derived data in `./build`.
3. **`xcodegen generate` churn** — regenerating the project on every loop
   rewrites `project.pbxproj` timestamps. `dev.sh` regenerates only when
   `project.yml` is newer than the project.
4. **No previews** — every spacing/colour tweak used to need a full
   build+launch cycle. Previews remove that for most UI work.
5. Single-module fan-out (one target, ~78 files) means a theme-file touch
   re-emits the module — still only ~3s incremental in Debug; keep the
   pinned flags and that's the floor. (Splitting targets would help
   marginally and cost merge-safety — not worth it.)

## Watcher behaviour (`scripts/dev-watch.py`, stdlib only)

- Polls mtimes of `*.swift`/`*.strings`/`*.stringsdict`/asset files
  (skips `build/`, `.git/`), 0.8s debounce so save-bursts build once.
- On `project.yml` change: regenerates the project first.
- On build failure: shows the log tail, keeps the previous app running, keeps watching.
- Relaunch is graceful (`tell MacNinja to quit`, force after 3s) then `open` —
  same bundle ID + derived data, so **settings, window state and the Full
  Disk Access grant survive**; in-memory scan results do not (documented
  limit — use previews for state-heavy UI checks).

## Isolation

- Tooling lives in `scripts/dev.sh` + `scripts/dev-watch.py` (outside the
  app target) and `PureMac/Previews/` (`#if DEBUG`). Nothing dev-only ships
  in Release; app code has no dev hooks.
- Derived data stays in `./build/` (gitignored). The dev app intentionally
  shares the production bundle ID (`com.macninja.app`) — a separate dev
  bundle ID would lose the FDA grant and settings on every iteration,
  which costs more time than it saves. If you ever need a truly separate
  dev identity, change only `scripts/dev-watch.py`'s build overrides — never
  `project.yml` defaults (Release must stay universal + signed).

## Cheat sheet

```bash
./scripts/dev.sh              # watch + incremental build + relaunch
./scripts/dev.sh --once       # one build + launch
./scripts/dev.sh --no-launch  # build check only (e.g. in CI)
# Xcode previews: open PureMac.xcodeproj → Previews/PreviewFixtures.swift → Resume
```
