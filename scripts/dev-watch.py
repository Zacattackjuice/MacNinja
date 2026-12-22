#!/usr/bin/env python3
"""MacNinja dev watcher: incremental build + graceful relaunch on change.

Stdlib-only (no fswatch/watchdog dependency). Polls source mtimes, debounces,
rebuilds with the pinned dev flag set (arm64-only, signing off — see
scripts/dev.sh), and relaunches the same app bundle so UserDefaults, window
restoration and the Full Disk Access grant all survive. In-memory scan
results do not survive a relaunch; use Xcode previews for pure-UI iteration
with zero rebuilds. See docs/DEV-WORKFLOW.md.
"""
import os
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_DERIVED = os.path.join(ROOT, "build")
APP_PATH = os.path.join(APP_DERIVED, "Build/Products/Debug/MacNinja.app")
PROJECT = os.path.join(ROOT, "PureMac.xcodeproj")
PROJECT_YML = os.path.join(ROOT, "project.yml")
BUILD_LOG = os.path.join(APP_DERIVED, "dev-build.log")

ENV = {
    **os.environ,
    "DEVELOPER_DIR": os.environ.get(
        "DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer"
    ),
}
BUILD_CMD = [
    "xcodebuild", "-project", "PureMac.xcodeproj", "-scheme", "PureMac",
    "-configuration", "Debug", "-derivedDataPath", "build",
    "ARCHS=arm64", "ONLY_ACTIVE_ARCH=YES", "CODE_SIGNING_ALLOWED=NO",
    "build",
]
SKIP_DIRS = {"build", ".git", "DerivedData", ".build"}
WATCH_SUFFIXES = (".swift", ".strings", ".stringsdict", ".json", ".png")
POLL_SECONDS = 0.7
DEBOUNCE_SECONDS = 0.8


def find_xcodegen():
    import shutil
    found = shutil.which("xcodegen")
    if found:
        return found
    candidate = os.path.expanduser("~/tools/bin/xcodegen")
    return candidate if os.path.exists(candidate) else None


def snapshot():
    result = {}
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            if name.endswith(WATCH_SUFFIXES) or name == "project.yml":
                path = os.path.join(dirpath, name)
                try:
                    result[path] = os.stat(path).st_mtime_ns
                except OSError:
                    pass
    return result


def changed_files(old, new):
    changed = []
    for path, mtime in new.items():
        if old.get(path) != mtime:
            changed.append(os.path.relpath(path, ROOT))
    for path in old:
        if path not in new:
            changed.append(os.path.relpath(path, ROOT))
    return changed


def run(cmd, **kw):
    return subprocess.run(cmd, cwd=ROOT, env=ENV, capture_output=True, text=True, **kw)


def regenerate_if_needed():
    pbxproj = os.path.join(PROJECT, "project.pbxproj")
    submodule_file = os.path.join(ROOT, "Vendor", "PureFence", "Sources", "Shared", "Models.swift")
    if not os.path.exists(submodule_file):
        print("[dev] fetching PureFence submodule…", flush=True)
        result = run(["git", "submodule", "update", "--init", "--recursive"])
        if result.returncode != 0:
            print(result.stdout[-2000:], result.stderr[-2000:], flush=True)
            return False
    if not os.path.exists(pbxproj) or os.stat(PROJECT_YML).st_mtime > os.stat(pbxproj).st_mtime:
        xcodegen = find_xcodegen()
        if not xcodegen:
            print("[dev] xcodegen not found — install: brew install xcodegen", flush=True)
            return False
        print("[dev] regenerating Xcode project (project.yml changed)…", flush=True)
        result = run([xcodegen, "generate"])
        if result.returncode != 0:
            print(result.stdout[-2000:], result.stderr[-2000:], flush=True)
            return False
    return True


def build_and_launch(reason):
    start = time.time()
    if not regenerate_if_needed():
        return False
    print(f"[dev] building ({reason})…", flush=True)
    with open(BUILD_LOG, "w") as log:
        proc = subprocess.Popen(BUILD_CMD, cwd=ROOT, env=ENV, stdout=log, stderr=subprocess.STDOUT)
        rc = proc.wait()
    elapsed = time.time() - start
    if rc != 0:
        print(f"[dev] BUILD FAILED in {elapsed:.1f}s — see {BUILD_LOG} (previous app kept running)", flush=True)
        tail = subprocess.run(["tail", "-n", "30", BUILD_LOG], capture_output=True, text=True)
        print(tail.stdout, flush=True)
        return False
    print(f"[dev] build OK in {elapsed:.1f}s — relaunching", flush=True)
    # Graceful quit first so UserDefaults/window state flushes; force after 3s.
    # Then wait until the process is *really* gone before `open` — launching
    # into a terminating instance silently drops the reopen.
    pattern = "MacNinja.app/Contents/MacOS/MacNinja"

    def running():
        return subprocess.run(["pgrep", "-f", pattern], capture_output=True).returncode == 0

    run(["osascript", "-e", 'tell application "MacNinja" to quit'], timeout=8)
    for _ in range(25):
        if not running():
            break
        time.sleep(0.2)
    if running():
        run(["pkill", "-f", pattern])
        for _ in range(25):
            if not running():
                break
            time.sleep(0.2)
    lsregister = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"
    for attempt in (1, 2, 3):
        # A just-rebuilt bundle can be dropped by LaunchServices until it is
        # re-registered; force registration before each open attempt.
        run([lsregister, "-f", APP_PATH])
        result = run(["open", APP_PATH])
        if result.returncode != 0:
            print(f"[dev] open attempt {attempt} failed rc={result.returncode}: {(result.stderr or result.stdout).strip()[:300]}", flush=True)
        for _ in range(25):
            if running():
                return True
            time.sleep(0.2)
        print(f"[dev] launch attempt {attempt} did not stick, retrying…", flush=True)
        time.sleep(1.5 * attempt)
    print("[dev] WARNING: app did not stay running after relaunch", flush=True)
    return True


def main():
    once = "--once" in sys.argv
    no_launch = "--no-launch" in sys.argv
    if not build_and_launch("initial"):
        if once:
            sys.exit(1)
    elif no_launch:
        print("[dev] --no-launch: skipping app launch", flush=True)
        sys.exit(0)
    if once:
        print("[dev] --once: exiting after initial build+launch", flush=True)
        return
    print("[dev] watching for changes (Ctrl-C to stop)…", flush=True)
    known = snapshot()
    while True:
        time.sleep(POLL_SECONDS)
        current = snapshot()
        changes = changed_files(known, current)
        if not changes:
            continue
        # Debounce: wait for a quiet window so editor save-bursts build once.
        while True:
            time.sleep(DEBOUNCE_SECONDS)
            latest = snapshot()
            if latest == current:
                break
            current = latest
        known = snapshot()
        reason = ", ".join(changes[:3]) + (f" (+{len(changes)-3} more)" if len(changes) > 3 else "")
        build_and_launch(reason)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\n[dev] stopped", flush=True)
