# MacNinja reskin — what changed, and how to absorb upstream PureMac updates

MacNinja = PureMac's engine + a presentation reskin. This document is the
contract that keeps the two in sync forever: **upstream features flow in by
merge; MacNinja identity lives in files upstream doesn't have.**

## The rule

> Never edit `Logic/`, `Services/` (one exception below), `ViewModels/`, or
> `Models/` for branding. If a feature needs a colour, it gets it from
> `NinjaKit/` or from the re-pointed `Tint` tokens — not from new logic.

## File map

### New files (upstream has no equivalent — will never conflict)

| File | Purpose |
|---|---|
| `PureMac/NinjaKit/NinjaTheme.swift` | Colour/type/metric tokens, `NinjaCanvas` (Metal **drifting orb mesh + frosted-glass** backdrop — see “Background canvas” below: deep navy/indigo `floor` with subtle diagonal lift, five huge soft blobs (violet / pink / orchid / indigo) orbiting on wide ellipses with 11–17 s periods so bright regions sweep across the canvas while corners fall back to the dark floor; quarter-res mesh shader → 17-tap separable Gaussian blur → full-window frosted composite with faint translucency, floor-tinted sidebar shade + vignette, barely-there monochromatic grain, and 12 drifting white-lavender dust motes that fall with sideways drift and gentle twinkle; GPU palette cross-fades; pauses under Reduce Motion, motion off, or app inactive; SwiftUI fallback for tests), frosted-glass system (`NinjaBackdropBlur`, `NinjaGlassSurface`, `.ninjaGlass`), `ninjaCard()` |
| `PureMac/NinjaKit/NinjaComponents.swift` | `NinjaHeroTile`, `NinjaRoundCTA` (merges external `.disabled` with its own `isEnabled`, scales long titles), `NinjaChip`, `NinjaGlyphTile`, `NinjaExpandableSearch` (round icon-only search button that expands into a focused frosted search field; shared by Uninstaller and Performance > Apps & Processes), `NinjaFullDiskAccessRequired` (centred Full Disk Access gate copy) |
| `PureMac/NinjaKit/NinjaToolTint.swift` | `NinjaPalette` full-window mesh themes + per-section/category mapping (`ninjaPalette`): each palette now carries a deep `floor` hex (e.g. brand `#0A0146` indigo, overview `#01133A` navy, amber `#1C0700` espresso, rose `#220211`, slate `#0C0B1A`) plus the luminous `washA/B/C` hues that the shader blends into orbiting orb colours (violet ≈ washB, pink = washA→washB, orchid = washA/washB mix, indigo = washC). Every section keeps its own palette — Smart Scan violet/magenta (`.brand`), **Overview its own oceanic teal-blue (`.overview`)**, Protection purple, Performance amber, Uninstaller rose, My Tools blue, Duplicate Finder pink, Similar Photos cyan, Settings slate… — and its selected sidebar icon hue comes from the same palette (`ninjaTint`) |
| `PureMac/NinjaKit/NinjaPageTitle.swift` | Global 28pt medium page-title component used on every page (same face as Performance) |
| `PureMac/NinjaKit/NinjaButtons.swift` | Shared button system: `NinjaButtonStyle` (`.ninjaPrimary`, `.ninjaSecondary`, `.ninjaGhost`, `.ninjaDestructive`), `NinjaTextButtonStyle` (`.ninjaText` muted-white inline actions, `.ninjaTextDestructive` slight-red text actions), `NinjaIconButtonStyle` (`.ninjaIcon`), `NinjaCardButtonStyle` (`.ninjaCard`) — used across all views instead of ad-hoc `.bordered`/`.borderedProminent`/custom button chrome; no inline button text uses the pink accent tint (only the round CTAs stay magenta, destructive/remove actions carry a subtle red frosted tint) |
| `PureMac/NinjaKit/NinjaToolsHub.swift` | My Tools hub page: frosted cards opening Space Explorer, Duplicate Finder, Similar Photos, Apple Features, App Updates and Time Machine; pushes the hub onto navigation history so Back returns here |
| `PureMac/NinjaKit/NinjaNavigation.swift` | `ninjaBackAction` environment closure + inline `NinjaBackButton` (sits left of a My Tools inner page's title) |
| `PureMac/NinjaKit/NinjaTabs.swift` | `NinjaTabBar` frosted tab control reused by Protection (Safeguards / Permissions / Browser Privacy) and Performance (System Monitor / Apps & Processes / Startup & Background) |
| `PureMac/NinjaKit/NinjaScheduleView.swift` | Schedule page moved out of Settings into My Tools: same `SchedulerService`/`ScheduleConfig` logic (enable toggle, interval picker, auto-clean, completion notifications, next/last run status) restyled as frosted cards with the page's amber palette tinting switches/pickers and inline Back button |
| `PureMac/NinjaKit/NinjaScanHistory.swift` | Persistent Smart Scan history (`NinjaScanHistory` + `NinjaScanHistoryEntry`, newest first, capped at 20, stored under `MacNinja.SmartScanHistory`); recorded by AppState when a full Smart Scan or scheduled scan completes |
| `PureMac/NinjaKit/NinjaTimeMachineView.swift` | Time Machine local-snapshots page (moved out of Performance into My Tools; same inspector/delete/confirmation logic) |
| `PureMac/NinjaKit/NinjaSmartScanView.swift` | Dedicated Smart Scan page (first Care item): hero intro — live 3D ninja mascot left (`NinjaMascotStage`, 25% smaller than the original hero size), title/description/filled capability tiles right, round Scan CTA bottom-centre, scope disclosure; while scanning shows the crystal-orb animation; otherwise hands over to DashboardView (without the storage strip) for results/cleanup |
| `PureMac/NinjaKit/NinjaBrand.swift` | Final logo components: `NinjaBrandMark` (tile-less artwork from `MacNinjaLogo.imageset`, optional soft violet glow for dark canvases) and `NinjaBrandTile` (tiled artwork from `MacNinjaIcon.imageset`, matching the app icon). Used by Onboarding, the Overview footer wordmark, Settings > Updates About header, and the menu-bar monitor popover. |
| `PureMac/NinjaKit/NinjaMascotModel.swift` + `PureMac/Resources/NinjaMascot.glb` | Dependency-free runtime GLB loader for the ninja 3D model (`Raw assets/1 (3).glb`, copied verbatim into app resources): parses nodes/TRS transforms, indexed primitives and `pbrMetallicRoughness` factors, normalises geometry to height 2, splits it into body + each eye's rim and pupil (`NinjaMascotAsset`, parsed once via `.shared`), and remaps the GLB's orange/red material factors into the Smart Scan violet/magenta colourway via `NinjaMascotPalette` (violet hat/handles, hot-magenta scarf/beads, deep aubergine cloak, pale-lavender face, lavender-silver metal, fuchsia eye rims, glossy ink pupils; the GLB file itself is untouched) |
| `PureMac/NinjaKit/NinjaMascotView.swift` | Metal renderer for the 3D ninja mascot (`NinjaMascotView`, `NinjaMascotRenderer`, runtime-compiled MSL, 4x MSAA → HDR resolve → premultiplied composite over the SwiftUI canvas, transparent `MTKView`): soft neutral key + violet fill + magenta back rim + Fresnel silhouette rim. Every frame the real pointer location (`NSEvent.mouseLocation`, converted into view space) steers both eyes toward the cursor (clamped, exponentially smoothed, subtle range; rim follows the pupil at 62%) and the whole figure follows with a slower, very subtle yaw/pitch turn (≈6° / ≈1.8° about a neck pivot, eyes lead body); still centred frame under Reduce Motion / interface-motion off. `NinjaMascotStage` adds the soft violet halo + contact shadow used on Smart Scan |
| `PureMac/NinjaKit/NinjaCrystalScan.swift` | Native Metal translation of the React Bits **CrystalizedBall** (palette-driven rim/haze/dust-particle tones via `NinjaCrystalOrb(paletteHex:)`; `NinjaCrystalScanningView(category:)` tints the orb to each Developer Cleanup page's `NinjaPalette.washA` and shows an indeterminate progress bar) (plasma preset, orbit motion): runtime-compiled MSL field shader (braided electric rim strands, crackle, travelling flares, halo, inner haze, random arcs), ~15k orbiting dust point sprites with depth/twinkle/sway/reveal, and soft HDR composite — hosted in a transparent `MTKView` via `NinjaCrystalOrb`; pauses to a static frame under Reduce Motion / interface-motion off. Pure Swift/Metal (no web view, no external dependency) |
| `PureMac/NinjaKit/NinjaIcon.swift` | Phosphor fill-glyph mapping (`ninjaPhosphor`) + `NinjaPhosphorIcon` (SF fallback) |
| `PureMac/NinjaKit/NinjaSidebar.swift` | Custom sidebar rows/section headers (bare Phosphor glyphs — neutral when inactive, module hue only when selected — active/hover pills) + `NinjaSidebarDivider` (top/bottom-fading hairline between menu and body) |
| `PureMac/NinjaKit/NinjaWindow.swift` | `NinjaWindowChrome`, `NinjaSheetChrome` + `NinjaGlassBackground` (transparent sheet window + behind-window glass material for the see-through Full Disk Access sheet), `NinjaTrafficLights` (transparent window so the clipped root defines the 26pt window radius) + `NinjaTrafficLights` (in-app red/yellow/green dots replacing the stock buttons, which floated outside the rounded clip) |
| `PureMac/Assets.xcassets/PhosphorFill/*.imageset` | Vendored Phosphor *fill* SVGs actually used (~32 glyphs, 256 KB; full PhosphorSwift package is ~71 MB — see license in `docs/PHOSPHOR-ICONS-LICENSE.txt`) |
| `docs/MACNINJA-RESKIN.md` | This file |
| `README.md` | Replaced (fork-facing). Upstream README history lost in the working tree only — git history retains it. |

### Edited files (the entire conflict surface — keep diffs small)

| File | Change | Why |
|---|---|---|
| `PureMac/Views/Components/AppTheme.swift` | `Tint` values → MacNinja hues; `AmbientBackdrop` → `NinjaCanvas()`; `ToolSymbol` gains opt-in `tiled:` param (default preserves upstream rendering) | One-file global re-skin |
| `PureMac/Extensions/Theme.swift` | `cardBackground()` material/radius → MacNinja surface (signature unchanged) | Every card updates at once |
| `PureMac/Views/MainWindow.swift` | Custom scroll sidebar (bare Phosphor glyphs — white when inactive, module hue when active — white regular 13.5pt labels, static non-collapsible section labels, footer Settings) replaces the `List` sidebar; ONE root `NinjaCanvas(palette:)` (mesh-gradient + frosted-glass backdrop) spans sidebar+detail and cross-fades per section; **directional page transition** (`transitionPage(to:)`): outgoing page slides 34pt + fades out in 0.22s, incoming page enters from the opposite edge (+46pt) and settles with a spring bounce (`response 0.52, damping 0.63`, ~8% overshoot ≈ 3–4pt) — slides up when moving down the sidebar order, down when moving up; instant swap with motion off; root clipped to `radiusWindow` (26pt); in-app traffic lights; fading `NinjaSidebarDivider`; no top-right search button (page top inset kept at 40pt so nothing shifts upward); top-right full-rounded Full Disk Access pill (red dot, muted 11pt label, underlined "Enable" text action, no dismiss X); sidebar layout: Care = Smart Scan, Overview, Protection, Performance, Uninstaller · Tools = My Tools hub · Clean = collapsible Cleanup (with Leftovers nested) + collapsible Developer Cleanup; section labels are static, regular-weight captions; inner pages get an inline Back button via environment and keep the My Tools row highlighted; empty-state name. Selection/focus/accessibility IDs (`sidebar.<tool id>`) unchanged | Shell identity — one-piece window |
| `PureMac/PureMacApp.swift` | `.windowStyle(.automatic)` → `.hiddenTitleBar`; force `NSApp.appearance = .darkAqua` at launch and `.preferredColorScheme(.dark)` on the Settings scene — **MacNinja is dark-only (no day/night mode)**. `ThemeManager` itself is untouched so upstream `ThemeManagerTests` still pass. | Window shape + dark-only |
| `PureMac/ViewModels/AppState.swift` | `.nonisolated` toolchain patch + new `AppSection.smartScan`, `.toolsHub` and `.timeMachine` cases | Smart Scan + My Tools navigation |
| `PureMac/Views/DashboardView.swift` | Idle header → hero tile + chips + `NinjaRoundCTA` (same `startScan()` action, same `dashboard.scan` accessibility ID); storage bar mint/amber; progress tint; header font token | The intro moment |
| `PureMac/Views/OnboardingView.swift` | Brand header uses the tile-less `NinjaBrandMark` (soft accent glow) + wordmark over the canvas; all FDA logic untouched | First-run identity |
| `PureMac/NinjaKit/NinjaUpdater.swift` | New in-app updater: public appcast feed, SHA-256 verification, ZIP install and relaunch; checksums are published in the public appcast feed | Working updates without embedding tokens |
| `PureMac/Views/Settings/AppUpdateSettingsView.swift` | Presentation-only rewrite to drive `NinjaUpdater` (check / available / download / install / skip) | Upstream `UpdateService` remains untouched for tests and merge compatibility |
| `PureMac/ViewModels/AppState.swift` | **Toolchain-compat only:** `defaultAppFileScanner` marked `nonisolated` (1 word) | Xcode 16.2/Swift 5.10 rejects the upstream default-arg call; upstream's Xcode 16.4 accepts it either way. Drop this patch when building with Xcode ≥16.4 if upstream changed the line |
| `project.yml` (test target) | `TEST_HOST` pinned to `MacNinja.app`, `PRODUCT_MODULE_NAME`, `ENABLE_TESTABILITY` (app Debug), `-undefined,dynamic_lookup` | Rename fallout: tests `@testable import PureMac`, so the app target keeps `PRODUCT_MODULE_NAME: PureMac` while the product is `MacNinja` |
| `PureMac/Views/Components/PermissionSheet.swift` | Restyled as a neutral, light, see-through glass sheet (`NinjaGlassBackground` + transparent sheet window) that adopts the colours of the page beneath; removed the drag-handle section and 1-2-3 step strip; single primary action, watching indicator, optional "not in the list" help, shared `.ninjaPrimary` / `.ninjaSecondary` / `.ninjaGhost` buttons. Permission polling/retry logic unchanged. |
| `PureMac/Views/Settings/SettingsView.swift` | GitHub/Issues links → fork repo (2 lines); removed day/night `AppearanceMode` picker (MacNinja is dark-only) and painted the page with the slate canvas palette; settings form scroll backgrounds hidden so the gradient shows through | Dark-only + palette |
| Tool views (`PerformanceView`, `AppUpdatesView`, `OrphanListView`, `AppListView`, `SpaceExplorerView`, `DuplicateFinderView`, `SimilarPhotosView`, `AppleFeaturesView`, `ProtectionView`, `CategoryDetailView`, `DashboardView`, `AppFilesView`, `AppRemovalReview`, `ProcessResourcesView`) | Removed native `.toolbar`/`.searchable` (stray title-bar icons caused layout shifts) and moved actions inline; removed opaque system grey page fills and `.bar`/`.regularMaterial` strips in favour of transparent-over-canvas, `NinjaTheme.fieldSurface` / `barSurface`; lists/tables get `.scrollContentBackground(.hidden)`; `.buttonStyle(.borderedProminent/.bordered)` → `.ninjaPrimary` / `.ninjaSecondary`; headers use the light 28pt display style. `ProtectionView` gained the Safeguards/Permissions/Browser Privacy tab bar; `PerformanceView` gained the System Monitor/Apps & Processes/Startup & Background tab bar (full-height high-contrast graph; snapshots moved to `NinjaTimeMachineView`; Open Activity Monitor lives under Apps & Processes; Refresh button removed; startup items are always-expanded modern cards with filled icons); My Tools inner pages put Back inline beside the title and move the empty-state Choose Folder CTA to the centre of the body; `DashboardView` keeps only storage + Quick access when used as Overview (`overviewOnly: true` — scan progress/results belong exclusively to Smart Scan, which hides the Macintosh HD storage strip); **Uninstaller** is no longer a split view: `AppListView` is a full-width frosted-glass table of installed apps with an explicit trailing **View** column whose button opens the app's own inner page (`AppFilesView`, inline Back + app-icon tile + verbatim app-name title beside the bundle id/path, staggered page transition via shared `NinjaPageMotion`); the inner page puts **Select All / Deselect All** at the top right, shows grouped files in a clipped frosted panel with larger checkboxes and clickable rows, has **no per-row bin button** (bulk selection + footer **Remove** — renamed from "Review Selected Files" — opens the shared removal review sheet), keeps the summary left / Remove right footer, and clears the selection when leaving the section (Finder Services requests still jump straight to the app page); scan results have no category estimates/scope filter, no "Selected only" toggle, no category bulk-select, larger clickable rows (whole row toggles details), **checked rows jump to the top of Largest items in check order (first checked at the top, most recently checked at the bottom of the checked group)**, right-aligned Show more sharing a footer row with the plain "Enable full disk access for a full scan" hint (no Set up button), results list clipped above the footer bar (bar is a sibling of the ScrollView, translucent bar surface), aligned frosted Cancel + subtly red-tinted Delete now buttons, and the review modal (`CleanupReviewSheet`) is restyled on the brand canvas with frosted cards and shared buttons; the Smart Scan sidebar row shows a compact inline live progress bar to the right of its label, vertically centred with the text, while scanning/cleaning (visible from any page); `NinjaRoundCTA` is a deeper-magenta glass sphere without an icon, with an animated rotating flare ring and breathing outer bloom; `ProtectionView` places Run audit inside the Safeguards tab content; `ProcessResourcesView` puts Open Activity Monitor on the same 36pt row as the search field; `PerformanceView` uses a fixed header/tab bar + internally scrolling tab panels so switching tabs never shifts layout; primary rectangular buttons and selected tabs are now white translucent instead of pink (only the round Scan CTA stays magenta per the concept); sidebar sub-groups Cleanup / Developer Cleanup are collapsible (auto-expanding when one of their children is selected), while section captions Care / Tools / Clean stay static. No logic changes. | Gradient pages, no layout shift, consistent buttons/tabs |
| `PureMac/Assets.xcassets/AccentColor.colorset` | Mint, light+dark appearances | Re-skins every `borderedProminent` button app-wide |
| `PureMac/Assets.xcassets/AppIcon.appiconset/*.png`, `MacNinjaIcon.imageset`, `MacNinjaLogo.imageset` | Final supplied MacNinja artwork: tiled blue-violet ninja app icon (all 10 `AppIcon` sizes resampled with Lanczos from the 1254px master) plus 1x/2x universal imagesets for in-app tiled and tile-less branding | Identity |
| `PureMac/Views/Components/MenuBarMonitorView.swift` | Popover header uses `NinjaBrandMark` instead of the catalog `AppIcon` lookup | Brand mark |
| `project.yml` | `PRODUCT_NAME: MacNinja`, bundle IDs `com.macninja.*` (project/scheme/folder names stay `PureMac` on purpose) | Product identity, zero structural change |
| `PureMac/Info.plist` | Bundle/display name, usage descriptions, Services menu title + port name, copyright attribution | Identity + MIT credit |
| `**/*.strings` | **Values only:** `PureMac` → `MacNinja` (888 values, all locales); keys unchanged (+3 new en keys) | Localisation keys are the English literals — changing values rebrands every locale without breaking lookup or upstream string merges |

### Deliberately untouched (do not "fix" — merge-safety depends on it)

- All notification names (`PureMac.*`), all `@AppStorage`/UserDefaults keys (`PureMac.Appearance`, `settings.general.*`): internal identifiers, not user-facing brand. Changing them buys nothing and breaks settings continuity + merges. (`PureMacApp.swift` has only the documented window-style + dark-appearance lines above.)
- `cli/` (the `puremac` CLI package): upstream's; rebranding it is a separate, optional project.
- Folder/project/scheme names (`PureMac.xcodeproj`, scheme `PureMac`): XcodeGen regenerates from `project.yml`; renaming creates permanent merge noise for zero user benefit.
- `LICENSE` original text (attribution line appended only): MIT requires the notice to stay.

## Recent UI refinements

- **Uninstaller list**: custom frosted table (no native grey `NSTableView` header), title row shared with an expanding round search button + refresh, app-count pill beside the title, translucent sortable column headers (Application / Size) and the trailing View column; footer **Remove** uses the destructive frosted style.
- **Performance > Apps & Processes**: CPU/Memory segmented picker replaced by clickable Name / CPU / Memory column headers with subtle sort arrows (ascending/descending); Open Activity Monitor sits beside the shared round expandable search on the right; "Show all apps and processes" is a muted-white `.ninjaText` control; the status notes below it and the "About these readings" disclosure were removed.
- **Protection > Safeguards**: the Run audit action is a `.ninjaRoundCTA` matching Smart Scan's Scan button, centred beneath the "Check built-in safeguards" section divider.
- **Protection > Permissions / FDA gates**: without Full Disk Access the permission shortcuts are replaced by the centred `NinjaFullDiskAccessRequired` block; the same component is used for any other surface that cannot function without Full Disk Access.
- **Remove/destructive consistency**: `.ninjaDestructive` (subtle red-tinted frosted button) is used on Uninstaller Remove, Category Review removal, Leftovers Review Selected Leftovers, cleanup/app-removal confirmation actions, Apple Features "Review selected backups"/Move to Trash, Duplicate Finder Move to Trash and Time Machine Delete; small inline remove controls use `.ninjaTextDestructive` or the same red icon hint.
- **Localization**: the new gate sentence is appended to all 15 `Localizable.strings` files so key parity/format tests remain green.

## Recent UI refinements — round 2

- **Developer Cleanup pages** (`CleaningCategory.isDeveloperCleanup`): top-right Scan button removed; the round `NinjaRoundCTA` (112pt, same component as Smart Scan's Scan CTA) is pinned bottom-centre at the exact Smart Scan CTA position (`category.scan`), and shifts just above the footer bar when results exist; pre-scan empty state is centred above it.
- **Developer Cleanup scanning**: `CategoryDetailView` swaps to `NinjaCrystalScanningView(category:)` while scanning — same crystalized ball, with rim/haze/dust particles recoloured from the category's page palette (`washAHex`); single-category scans are tracked via `AppState.activeCategoryScan`, and the sidebar's matching nested category row shows the inline indeterminate white progress bar (the Smart Scan row stays quiet for single-category scans).
- **Overview Smart scan history**: added below Quick access on Overview; lists each completed Smart Scan (date/time, item count, found size), persisted across launches; only the newest entry ever shows **Review scan results** (older rows have no action; the latest row shows "Results are no longer available." after relaunch when in-memory results are gone). Review jumps to Smart Scan results for the latest completed scan.
- **Schedule moved to My Tools**: removed the Schedule tab/Settings section; added a Schedule card in the My Tools hub, a Quick access card on Overview, a new `.schedule` AppSection routed to `NinjaScheduleView` (with Back), `.amber` palette/icon, and Tool Switcher entry. Logic remains `SchedulerService`.
- **Settings**: removed its private `NinjaCanvas` background rectangle so the page sits on the shared animated section canvas (now `.blue` palette, also used for the standalone Settings window); native segmented picker replaced with `NinjaTabBar` (General / Cleaning / Updates); switches/pickers tinted with the page palette hue (blue in Settings, amber in Schedule) instead of pink.
- **Similar Photos**: idle pre-scan content now fills the remaining page height and centres itself vertically/horizontally like Space Explorer (header stays pinned at top; non-idle states retain the scrolling layout).
- **Protection > Safeguards**: Run audit CTA moved to the exact Smart Scan Scan-CTA position (bottom-centre of the page geometry, 112pt round CTA); Safeguards scroll content keeps 118pt bottom clearance so findings never sit under the button.
- **Localization**: new strings (history copy, Schedule copy, history unavailable copy) appended to all 15 `Localizable.strings` files for key parity.

## Recent UI refinements — round 3

- **Protection > Safeguards**: after the first Run audit click, the round CTA disappears; completed results show a simple white frosted **Check again** button bottom-right beneath the findings list (same `.ninjaPrimary` style as Choose Folder buttons).
- **Cleanup inner pages** (`CategoryDetailView` for all cleanup categories + `OrphanListView`): removed top-right Scan/Rescan buttons; first-time scans and the "No files found" state use the round bottom-centre Scan/Rescan CTA (same component/position as Developer Cleanup); when files are found the round CTA is hidden and the bottom bar carries **Cancel** (resets the page to its original pre-scan state via `AppState.resetCategory` / `resetOrphanResults`) alongside the red **Delete now** action.
- **Cleanup scanning**: every category scan now uses the palette-tinted crystal scanning screen with a custom glowing `NinjaGlowScanBar` (determinate for Smart Scan, sliding indeterminate for single-category scans); the sidebar inline progress bars are also tinted and glowing in the module hue. Leftovers scanning uses the same crystal orb + orange glowing bar.
- **Destructive CTA consistency**: "Review removal" on cleanup pages and the Leftovers review button now read **Delete now** and share Dashboard's red-tinted frosted destructive button style (`NinjaButtonStyle(kind: .destructive, fullWidth: true)`, 132pt).
- **Dropdown indicators**: all pop-up/menu pickers (cleanup Size/Modified/Sort, Schedule interval, Settings Language, Update method, Dashboard category) explicitly use `NinjaTheme.controlGrey` instead of the inherited pink accent tint.
- **Leftovers**: first-time/no-files-found states now centre the copy above the round Scan/Rescan button, and the Leftovers sidebar row shows an indeterminate progress bar while orphan scanning runs.
- **Palette-matched Scan CTA**: `NinjaRoundCTA` derives its glass gradient, outer bloom and shadow from the page hue (`category.ninjaTint` / `AppSection.*.ninjaTint`), so System Junk is purple, Node Modules green, Leftovers orange, Protection purple and Smart Scan brand magenta.
- **Selection bar**: the redundant **Clear selection** text button was removed from cleanup pages; the bar now offers **Cancel** (restores the pre-scan state) and the red **Delete now** action.

## Brand artwork (v3.4.1)

Final artwork supplied at the workspace root is vendored under
`docs/branding/` and integrated as follows:

- `docs/branding/macninja-icon-source.png` → `AppIcon.appiconset` (all ten
  macOS sizes, 16–1024px, resampled from the 1254px RGBA master with Lanczos)
  and `MacNinjaIcon.imageset` (512/1024px).
- `docs/branding/macninja-mark-source.png` (tile-less mark) →
  `MacNinjaLogo.imageset` (512/1024px).
- `NinjaBrandMark` renders the tile-less mark in the Onboarding header
  (58pt, glow), Overview bottom-right `MacNinja` wordmark (22pt), Settings >
  Updates About header (68pt, glow), and System Monitor menu-bar popover
  header (20pt). `NinjaBrandTile` exposes the tiled icon for any future
  in-app surface that wants the full icon.
- Because the tile-less artwork is deep navy, the large placements add a
  soft violet radial glow behind the mark so it stays legible over the
  animated violet/blue canvases.

## In-app updates

Source lives in the public `Zacattackjuice/MacNinja` repository (MIT). Builds
and the update feed live in the public `Zacattackjuice/MacNinja-Releases`
repository so installed copies can update without a GitHub account or embedded
token.

- `NinjaUpdater` checks `https://raw.githubusercontent.com/Zacattackjuice/MacNinja-Releases/main/appcast.json`
  shortly after launch and every 24 hours. A found update appears as a pill
  above Settings in the sidebar and in **Settings > Updates**.
- **Download & Install** fetches the ZIP, verifies its SHA-256 against the feed,
  validates the bundle identifier and version, swaps the app bundle via a
  detached installer script, clears quarantine, refreshes Launch Services and
  restarts Dock so the new app-icon tile replaces any cached old icon, then
  relaunches. **Skip this version** suppresses that release until a newer one
  is published.
- `scripts/release.sh 3.5.0` bumps `project.yml`, builds universal
  `arm64 + x86_64` Release, optionally signs/notarizes, uploads the ZIP to the
  public release repo and rewrites `appcast.json` with the new hash.
- For local testing, point the updater at a fixture with
  `defaults write com.macninja.app MacNinja.Update.feedURL file:///path/appcast.json`.

## Background canvas

`NinjaCanvas` layers a drifting orb mesh + frosted-glass backdrop behind every
page. Design targets:

- **Palette:** a saturated deep-indigo → orchid ramp: dark floor ≈ `#0A0046`
  (RGB 10, 0, 70), mid violet ≈ `#4B0E7E`, bright blob cores ≈
  `#7D17A2`–`#8018A4` (RGB 125–128, 22–24, 160–165). Hue spans 248°–286°,
  green stays ≤ 24. The canvas itself is violet/orchid (our brand colourway
  adds a pinker `washA` accent orb).
- **Layers:** dark base → huge soft blobs → blurred/frosted look. Grain is
  kept at ±0.010 purely to dither 8-bit gradients.
- **Motion:** not a short loop. Large blobs sweep the top band right→left and
  the bottom band left→right, while bright regions move from corner to corner
  so clean background samples swing between the dark floor and the bright
  core several times over ~8–10 s. Orbit periods in our shader are 11–17 s
  (incommensurate) with wide amplitudes (up to 0.62 canvas-heights) so whole
  regions fall back to the floor.
- **Dust motes:** sparse white-lavender bokeh specks drift mostly downward
  with sideways drift at ≈0.03–0.13 canvas-heights/s, varying size and
  softness, twinkling slowly. Rendered with 12 analytic motes in the
  composite pass (fade toward the bottom and edges).
- **Sidebar:** same canvas behind it with a faint hairline divider; no
  separate panel colour (our `NinjaSidebarDivider` + floor-tinted shade).
- **Pipeline:** `meshFragment` (quarter-res HDR, floor + 5 orbiting orbs) →
  `blurFragment` H then V (17-tap Gaussian, σ = 4 texels) → `frostedFragment`
  (faint desaturation/veil, floor-tinted sidebar shade + vignette, grain,
  dust) → drawable. Animation pauses when the app is inactive.

## Tray panel, Speed Test and Web Connections (PureFence)

### Menu-bar tray (sliding panel)

- `Services/MenuBarController.swift` keeps the upstream `NSStatusItem` (CPU % readout, Settings toggle, autosave name) but opens `NinjaTrayController` instead of an `NSPopover`.
- `NinjaKit/Tray/NinjaTrayPanel.swift`: borderless non-activating `NSPanel` that slides out from the right edge of the active screen below the menu bar (`NinjaTrayLayout` holds the pure frame maths). Dismissed by clicking outside, pressing Esc, or clicking the status item again. It never steals focus from the frontmost app.
- `NinjaKit/Tray/NinjaTrayTelemetry.swift`: reads `SystemMonitor` (CPU, memory, disk), IOKit `IOPowerSources` + `AppleSmartBattery` (charge, time remaining, cycle count, capacity health), `SCDynamicStore` + `getifaddrs` 32-bit counters (Wi-Fi in/out, with wrap handling), an own `ProcessResourceMonitor` instance (top memory apps with a polite Quit action), and the existing Schedule defaults (`PureMac.ScheduleConfig` / `PureMac.ScheduleEnabledByUser`). `NinjaTrayHealth` is a weighted 0–100 score.
- `NinjaKit/Tray/NinjaTrayView.swift`: **Needs attention** card at the top (lists downloaded apps awaiting manual Gatekeeper approval with a Review button that opens Privacy & Security → Security; shows an all-clear line when empty), then two-column rounded cards — Storage, Battery, Memory (with top apps + Quit), CPU, Wi-Fi (Download / Upload + Speed Test button), Open Ports (top three listening/bound ports + View Ports, IP addresses clickable to open in a browser) and Schedule (with Set Up prompt when no schedule exists). Footer: Open MacNinja, Settings, Quit. Tray button labels are 11pt.
- `NinjaKit/Tray/NinjaTrayPreferences.swift`: `NinjaTrayCard` + `NinjaTrayCardPreferences` persist per-card visibility in `UserDefaults` (`settings.tray.show.<card>`, default on). **Settings → Tray** toggles each card live; the tray shows a friendly empty state when every card is hidden.
- Tray navigation goes through `WindowOpener.openSection(_:)` (pending section drained by `MainWindow.onAppear`, live windows get `.ninjaOpenSection`), so the panel stays decoupled from `AppState`.
- Closing the main window while the tray is enabled drops the app into a tray-only background mode (`NSApp.setActivationPolicy(.accessory)`): the Dock/Cmd-Tab entry disappears and the menu-bar CPU sampler slows to 5s, while any tray action restores the regular app and reopens the window.
- Menus use the standard `.ninjaSecondary` / `.ninjaGhost` grey buttons; card CTAs are text-only buttons and the schedule card keeps a single short line.

### Ports (My Tools)

- `NinjaKit/Ports/NinjaPortsScanner.swift`: `NinjaPortsParser` parses `lsof -nP -iTCP -sTCP:LISTEN -iUDP -FpcPtnT` machine-readable output into listening TCP and bound UDP endpoints (address, port, IPv4/IPv6, PID, process); connected/unbound UDP and duplicate descriptors are filtered out.
- `NinjaKit/Ports/NinjaPortsService.swift`: `@MainActor` live service refreshing off the main actor every 3 seconds while the page is visible.
- `NinjaKit/Ports/NinjaPortsView.swift`: reskinned Ports page (`.harbour` palette, `plugs-connected`→`server.rack` glyph) with summary tiles, search, TCP/UDP filter and a port / protocol / address / process / PID table plus Close button per row. Concrete IP addresses are clickable and open `http://<ip>:<port>` in the default browser (`NinjaPortURLBuilder`; wildcard `*` stays plain, `0.0.0.0`/`::` map to loopback). Closing a port asks for confirmation, then `NinjaPortCloser` sends SIGTERM and escalates to SIGKILL after 0.8s; errors (other users/protected processes) show an inline banner. Reachable from the My Tools hub card, tool switcher and the tray's Open Ports card.

### Needs attention + local notifications

- `NinjaKit/Attention/NinjaSecurityAttention.swift`: detects downloaded `.app` bundles (in `/Applications`, `~/Applications`, `~/Downloads`) carrying `com.apple.quarantine` whose `spctl` assessment fails and whose `gktool scan` still reports blocked — i.e. apps waiting for **Open Anyway** in System Settings → Privacy & Security → Security (`x-apple.systempreferences:com.apple.preference.security?Security`). Previously approved quarantined apps (like an ad-hoc MacNinja build) are not re-flagged.
- `NinjaKit/Attention/NinjaAttentionCenter.swift`: background monitor (runs while the app is open, including tray-only background mode). Publishes `blockedApps` for the tray card and sends local notifications via `NinjaNotifier` for: manual security approval, scheduled clean due (`NinjaTraySchedule` next run), storage usage crossing 25/50/75/100% (5-point hysteresis re-arm), memory over 75% (re-arm below 68%, 30-minute reminder cooldown), and newly opened ports (baseline on launch; keyed by port + transport). It owns a `SystemMonitor` sampling request at 15s and a 5s timer that rotates port (10s) and security (60s) scans.
- `NinjaKit/Attention/NinjaNotificationRules.swift`: pure thresholds/state transitions covered by `NinjaAttentionTests`.
- `NinjaKit/Attention/NinjaNotificationPreferences.swift`: `NinjaNotificationKind` + `NinjaNotificationPreferences` persist per-kind mute switches in `UserDefaults` (`settings.notifications.<kind>`, default on) and expose titles/details for **Settings → Notifications**. `NinjaAttentionCenter` (and the Schedule completion alert in `AppState`) suppress delivery per kind while continuing to update detection/de-duplication state, so unmuting never replays old events.
- `NinjaKit/Attention/NinjaNotifier.swift`: `UNUserNotificationCenter` wrapper + click routing delegate. Clicking a notification opens the relevant page (Schedule, Smart Scan, Performance, Ports) or Privacy & Security → Security.
- `Views/Settings/SettingsView.swift`: top-level **Settings → Notifications** tab with OS authorization status (Allow / Open Notification Settings) and per-kind switches for Security approvals, Scheduled scans, Storage milestones, High memory use and New ports. **Settings → Tray** keeps tray-card visibility only.

### Speed Test

- `NinjaKit/SpeedTest/NinjaSpeedTestService.swift`: Cloudflare edge (`https://speed.cloudflare.com/__down?bytes=N`, `__up` POST, zero-byte pings) with no API key. Phases: latency → download → upload → finished/failed; adaptive 5–50 MB download sized by a 2 MB warm-up, 8 MB upload, 20 s phase caps, live progress via `URLSessionDataDelegate`/`URLSessionTaskDelegate`. Pure formatting/maths live in `NinjaSpeedTestFormat` (unit-tested).
- `NinjaKit/SpeedTest/NinjaSpeedTestView.swift`: aurora gauge + Ping / Download / Upload metric tiles + Start/Stop CTA. Reachable from My Tools (hub card + tool switcher) and the tray's Wi-Fi card. Palette `.aurora`, Phosphor glyph `lightning`.

### Web Connections (PureFence integration)

- Upstream [`momenbasel/purefence`](https://github.com/momenbasel/purefence) (MIT, © 2026 Moamen Basel; license copy at `docs/PUREFENCE-LICENSE.txt`) is vendored as a pinned git submodule at `Vendor/PureFence/` — **never edit files inside it**. Upstream updates stay pullable:
  ```bash
  git -C Vendor/PureFence fetch --tags
  git -C Vendor/PureFence checkout <tag-or-commit>
  git add Vendor/PureFence && git commit -m "Update PureFence to <tag>"
  ```
  Then rebuild; if upstream changed an initializer/callback the compiler will point at `PureFenceBridge/PureFenceCoreBridge.swift`.
- `PureFenceCore` (static library target in `project.yml`) compiles only untouched upstream `Sources/Shared/{Models,RuleMatcher,RuleStore,Logger}.swift`, `Sources/Helper/{NetMonitor,BlocklistManager}.swift` plus `PureFenceBridge/PureFenceCoreBridge.swift` (the only file that sees upstream internals). `libsqlite3.tbd` is linked into both targets.
- What is reused unchanged: rule model + validation, `RuleMatcher` decisions, `RuleStore` SQLite database (profiles, rules, blocklists, connection history), `NetMonitor` (lsof socket polling + nettop traffic), `BlocklistManager` (multi-list fetch + last-known-good cache). Data lives in `~/Library/Application Support/MacNinja/WebConnections/` (`rules.sqlite`, `BlocklistCache/`).
- What is **not** reused: PureFence's XPC privileged helper, Network Extension and DNS proxy — they require a paid Developer ID plus restricted entitlements that an unsigned/adhoc free build cannot carry.
- MacNinja's unsigned host-wide enforcement lives in `NinjaKit/WebConnections/`:
  - `WebEnforcementRenderer.swift` (pure): `/etc/hosts` managed block with `# >>> MacNinja Web Connections (managed) >>>` / `# <<< MacNinja Web Connections <<<` markers (explicit default-profile deny domain rules; wildcards collapse to the base domain; opt-in blocklist domains), and pf anchor `com.apple/macninja` rendered with `PFManager.pfLines` semantics (IPv4/CIDR/port rules, `ip/port/any` scopes only, deduplicated). Rules that cannot be represented (process-scoped, non-default profile, port-qualified domain rules, allow/ask, expired) are reported as monitoring-only.
  - `WebConnectionsEnforcer.swift`: generates `apply.sh` / `disable.sh` under `WebConnections/Pending/` and runs one `osascript … with administrator privileges` step. pf enable reference token is stored root-only at `/var/run/macninja-webconnections.pf-token` and released with `pfctl -X <token>`; only anchor `com.apple/macninja` is loaded/flushed. pf failure after a successful hosts update is reported as partial success.
  - `WebConnectionsStore.swift`: `@MainActor ObservableObject` wrapping the bridge. Persists `ninja.webConnections.enforced/pfActive/applyBlocklists/appliedFingerprint/lastAppliedAt` in `UserDefaults`; reconciles `enforced` against the marker in `/etc/hosts` on launch; computes `needsApply` from a SHA-256 fingerprint of the rendered hosts section + pf anchor; reference-counts monitoring owners.
  - `NinjaWebConnectionsView.swift`: Care section reskin — `.network` palette, `globe` glyph, tabs Connections / Rules / Blocklists / Profiles, protection card with toggle + Apply Changes + blocklist-in-hosts opt-in, live traffic sparkline, searchable/filterable live sockets with Block/Allow actions, add-rule sheet, blocklist refresh/toggles, profile switcher.
- UI wiring: `AppSection.webConnections`/`.speedTest` (`AppState.swift`), sidebar row after Protection (`MainWindow.swift`), `ninjaPalette`/`ninjaPhosphor`/`tool` cases, My Tools hub card and tool-switcher search. New localisation keys were added to all 15 `.lproj/Localizable.strings` with English fallback values.
- Attribution: keep `docs/PUREFENCE-LICENSE.txt` and this section in any distributed source or binary release; the About/credits should mention PureFence (MIT) alongside PureMac and Phosphor Icons.

### Apple Intelligence removal (RemoveMacAI integration)

- Only the **Apple Intelligence** part of [`omlahore/RemoveMacAI`](https://github.com/omlahore/RemoveMacAI) (MIT) is integrated; storage cleanup, privacy tweaks, background items, knowledge graph, iOS profiles and Pro features are not. The asset-service interface and model catalog follow RemoveMacAI's `Sources/UAF` and pared by 4evy (MIT). Licences: `docs/REMOVEMACAI-LICENSE.txt`.
- `PureMac/NinjaKit/AppleIntelligence/`:
  - `AppleIntelligenceCatalog.swift`: feature/model-set catalog sourced from RemoveMacAI, gated by the running macOS version (features appear only from the release that introduced them; macOS 15.0 and earlier get an explanatory preview instead of inactive switches). Pure `supportedFeatures(for:)`, `supportedModelSets(for:)` and `setsToRemove(keeping:version:)` are unit-tested.
  - `AppleIntelligenceProfile.swift`: generates the `com.macninja.appleintelligence` configuration profile (`com.apple.applicationaccess` restrictions + forced preferences + `com.apple.MobileAsset` download-url blocks + marker), writes it to `~/Library/Application Support/MacNinja/AppleIntelligence/MacNinja-Apple-Intelligence.mobileconfig` and opens System Settings > General > Device Management for the person to approve. Removing the profile restores everything. `installed()` reads back the forced marker and detects stale/retry profiles.
  - `AppleIntelligenceSystem.swift`: Swift side of the asset service (`AppleIntelligenceModels`), feature-state detection (`AppleIntelligenceSettings`), inventory parsing, locked-retry logic and removal verification. On macOS versions without the asset service it fails closed.
  - `AppleIntelligenceService.swift`: `@MainActor` flow: approve profile → verify approval → delete needed model sets via Apple's asset service → verify freed bytes → report. Supports keeping selected features, deleting leftover models and opening System Settings to remove the profile / turn Apple Intelligence back on.
  - `NinjaAppleIntelligenceView.swift`: reskinned page in My Tools (`.intelligence` palette, `sparkle` glyph) with status hero, feature "keep" toggles, model breakdown, waiting/instruction cards, outcome banner and RemoveMacAI/pared attribution.
- `PureMac/AppleIntelligenceBridge/`: MIT-licensed `UAF.h`/`UAF.m` runtime bridge (adapted from RemoveMacAI/pared) exposed to Swift through `MacNinja-Bridging-Header.h` (`SWIFT_OBJC_BRIDGING_HEADER` in `project.yml`).
- Entry points: My Tools hub card + tool switcher (`.appleIntelligence`) and a featured card on Overview (`overview.appleIntelligence`) that jumps straight to the page.

## Absorbing an upstream release

```bash
git remote add upstream https://github.com/momenbasel/PureMac.git   # once
git fetch upstream
git merge upstream/main
git submodule update --init --recursive   # Vendor/PureFence (first checkout / fresh clone)
xcodegen generate        # if project.yml changed upstream
xcodebuild -project PureMac.xcodeproj -scheme PureMac -configuration Release -derivedDataPath build build
```

Conflict resolution recipes:

- **`AppTheme.swift` / `Theme.swift`**: keep `Tint`/backdrop/card values from *this* fork; take any new upstream *symbols* (new tokens, functions) and give them MacNinja values.
- **`MainWindow.swift` / `DashboardView.swift`**: take upstream logic/sections wholesale; re-apply the four reskin touches (title, `navRow` glyph+pill, `NinjaCanvas` backgrounds, dashboard hero). The hero block replaces only the idle header row — if upstream restructures `idleContent`, re-insert `NinjaHeroTile` + chips + `NinjaRoundCTA` around the same `startScan()` call and keep `dashboard.scan`.
- **`project.yml`**: keep `PRODUCT_NAME`/bundle IDs from the fork; take everything else upstream.
- **`*.strings`**: take upstream keys/values, then re-run the values-only brand replace (`PureMac` → `MacNinja` in value strings). Never rename keys.
- **Update checking**: upstream `UpdateService.swift` is intentionally left untouched (and unused by the app) so its tests and future merges stay intact. MacNinja updates run through the separate `NinjaKit/NinjaUpdater.swift` and `AppUpdateSettingsView`; no repo-slug edits are required after an upstream merge.
- **New upstream views**: they inherit the reskin for free via `Tint`, `AccentColor`, `AmbientBackdrop` and `cardBackground()`. Add a `ninjaTint` case only if upstream adds a section/category (compiler will flag the switch).

## Release checklist (fork)

1. Merge upstream (above), `xcodegen generate`, build Release for arm64+x86_64.
2. Run `./scripts/release.sh X.Y.Z` from a clean tree. It bumps `project.yml`, builds universal, signs when `MACNINJA_SIGN_IDENTITY` is set, notarizes when `MACNINJA_NOTARY_PROFILE` is set, uploads the ZIP to `Zacattackjuice/MacNinja-Releases`, and updates `appcast.json`.
3. The script then commits and pushes the version bump to the source repo (`Zacattackjuice/MacNinja`), tags `vX.Y.Z`, and mirrors the GitHub release there so releases appear on both repositories.
4. Smoke-test the installed previous build: automatic check finds the new version, `Download & Install` verifies the SHA-256, replaces the app and relaunches.
   Releases are currently ad-hoc signed (no paid Developer ID); keep the first-launch bypass (`right-click → Open` or `xattr -dr com.apple.quarantine`) in the release notes until a Developer ID is available. In-app updates strip quarantine automatically.
5. Also smoke-test first launch (onboarding), Smart Scan, Uninstaller, Settings appearance, menu-bar monitor, Finder Services → “Uninstall with MacNinja”.

## Known limitations of the v1 reskin

- Non-English locales: brand values are mechanically replaced; some translations still say “PureMac” in *keys* (invisible to users) — fine.
- `cli/` still brands itself `puremac` (separate package; see above).
- Tool views beyond Dashboard inherit identity via theme/sidebar/AccentColor, but do not yet have per-tool hero headers — add them one file at a time using `NinjaHeroTile` + `section.ninjaTint` when upstream touches those files anyway (zero-conflict moments).
- App icon is the final supplied artwork (see Brand artwork above); if the master changes, resample all ten PNGs in `AppIcon.appiconset` and the two brand imagesets from `docs/branding/`.
- Smart Scan hero uses the supplied 3D ninja (`Resources/NinjaMascot.glb`); the old `NinjaMascot.imageset` PNG mascot is no longer referenced by the app (kept only for the DEBUG `PreviewFixtures` component preview).
- Sidebar rows must keep the upstream `Label` structure: custom `HStack` rows (and `.listRowBackground`) mis-size inside sidebar `List`s and clip labels to a few points (verified live). Tint via `foregroundStyle` + an in-label pill background instead.
- Test status (Xcode 16.2, macOS 14): 279/280 unit tests pass. The one failure
  (`CleanupPutBackTests.testReceiptRestoresTrackedDirectoryAfterConflictWithoutDoubleCredit`)
  reproduces identically on pristine upstream with only the toolchain patches
  above — pre-existing under this toolchain, not a reskin regression. Re-check
  on Xcode 16.4+.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` is used for
  command-line builds when `xcode-select` points at Command Line Tools
  (avoids `sudo`); set the developer dir properly for release builds.
