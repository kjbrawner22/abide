#!/usr/bin/env python3
"""Fail if Abide could send data anywhere.

Checks, in order:
  1. The release APK requests only permissions on a short reviewed allowlist
     (so INTERNET — and with it every network connection — is impossible).
  2. The APK turns off Android's automatic backups.
  3. No networking, analytics, crash-reporting or ad package is a dependency.
  4. No network code appears in Abide's own source (Dart, Kotlin, Swift).

Usage:
    python3 -I tool/privacy_check.py path/to/app-release.apk

Run by CI on every push. Any new permission or dependency that trips this
needs a deliberate, reviewed change here — that's the point.
"""
import glob
import os
import re
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

# Every permission the release APK may request, and why.
ALLOWED_PERMISSIONS = {
    "android.permission.ACCESS_NOTIFICATION_POLICY": "quiet mode (Do Not Disturb during windows)",
    "android.permission.POST_NOTIFICATIONS": "one gentle alert for allowed apps/People",
    "org.abide.abide.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION": "added by AndroidX; app-internal",
}

# Dependencies that talk to the network, phone home, or show ads.
DENIED_PACKAGES = re.compile(
    r"^(http|http2|dio|chopper|retrofit|graphql.*|grpc|web_socket.*|socket_io.*|"
    r"firebase.*|cloud_.*|supabase.*|appwrite|amplify.*|sentry.*|bugsnag.*|datadog.*|"
    r"google_mobile_ads|.*admob.*|.*analytics.*|mixpanel.*|amplitude.*|segment.*|posthog.*|"
    r"appsflyer.*|adjust.*|branch.*|facebook.*|onesignal.*|.*crashlytics.*|"
    r"cached_network_image|network_image.*|google_fonts|flutter_cache_manager|"
    r"connectivity.*|webview_flutter.*|flutter_inappwebview.*)$"
)

# Network APIs that must not appear in Abide's own code.
NETWORK_CODE = re.compile(
    r"\bHttpClient\b|\bWebSocket\b|\bSocket\.connect\b|\bRawSocket\b|package:http/|"
    r"HttpURLConnection|openConnection\(|\bokhttp3\b|java\.net\.Socket|"
    r"\bURLSession\b|\bNWConnection\b|\bCFNetwork\b"
)
SOURCE_GLOBS = [
    "packages/abide_core/lib/**/*.dart",
    "app/lib/**/*.dart",
    "app/android/app/src/main/**/*.kt",
    "app/ios/**/*.swift",
]


def find_aapt2():
    sdks = [os.environ.get("ANDROID_HOME"), os.environ.get("ANDROID_SDK_ROOT"),
            os.path.expanduser("~/Android/Sdk")]
    for sdk in filter(None, sdks):
        found = sorted(glob.glob(os.path.join(sdk, "build-tools", "*", "aapt2")))
        if found:
            return found[-1]
    sys.exit("aapt2 not found: set ANDROID_HOME")


def check_apk(apk, problems):
    aapt2 = find_aapt2()
    out = subprocess.run([aapt2, "dump", "permissions", apk], capture_output=True, text=True, check=True).stdout
    requested = set(re.findall(r"uses-permission: name='([^']+)'", out))
    for p in sorted(requested - set(ALLOWED_PERMISSIONS)):
        problems.append(f"APK requests a permission that isn't allowlisted: {p}")
    print(f"permissions: {', '.join(sorted(requested)) or 'none'}")

    manifest = subprocess.run([aapt2, "dump", "xmltree", "--file", "AndroidManifest.xml", apk],
                              capture_output=True, text=True, check=True).stdout
    m = re.search(r":allowBackup\([^)]*\)=(?:\(type 0x12\))?(\S+)", manifest)
    if not m or m.group(1) not in ("false", "0x0"):
        problems.append("APK allows Android's automatic backups (android:allowBackup must be false)")
    else:
        print("allowBackup: false")


def check_dependencies(problems):
    # Only what ships in the app (dev-only packages like `test` don't).
    flutter = os.environ.get("FLUTTER", "flutter")
    out = subprocess.run([flutter, "pub", "deps", "--no-dev", "--style=list"],
                         cwd=os.path.join(ROOT, "app"), capture_output=True, text=True, check=True).stdout
    names = sorted(set(re.findall(r"^\s*- ([a-z0-9_]+)", out, flags=re.M)))
    if not names:
        problems.append("could not list the app's shipped dependencies")
    for n in names:
        if DENIED_PACKAGES.match(n):
            problems.append(f"shipped dependency '{n}' can use the network, track, or show ads")
    print(f"shipped dependencies: {len(names)} checked")


def check_source(problems):
    count = 0
    for pattern in SOURCE_GLOBS:
        for path in glob.glob(os.path.join(ROOT, pattern), recursive=True):
            count += 1
            with open(path, encoding="utf-8") as f:
                for i, line in enumerate(f, 1):
                    if NETWORK_CODE.search(line):
                        rel = os.path.relpath(path, ROOT)
                        problems.append(f"{rel}:{i}: network code: {line.strip()}")
    print(f"source: {count} files checked")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    problems = []
    check_apk(sys.argv[1], problems)
    check_dependencies(problems)
    check_source(problems)
    if problems:
        print("\nPRIVACY CHECK FAILED:")
        for p in problems:
            print(f"  - {p}")
        sys.exit(1)
    print("\nPrivacy check passed: no internet permission, no automatic backups, "
          "no network or tracking code.")


if __name__ == "__main__":
    main()
