#!/usr/bin/env python3
"""Fail closed if the iOS native dependency graph falls back to CocoaPods."""
import argparse
import json
import os
from pathlib import Path
import subprocess
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "ios"
LOCK_PATHS = (
    Path("ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved"),
    Path("ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"),
)


def check_plugins():
    metadata = json.loads(
        (ROOT / ".flutter-plugins-dependencies").read_text(encoding="utf-8")
    )
    plugins = metadata["plugins"]["ios"]
    native = {plugin["name"]: plugin for plugin in plugins if plugin["native_build"]}
    expected = {"firebase_core", "firebase_analytics", "firebase_crashlytics"}
    if missing := expected.difference(native):
        raise SystemExit(f"Firebase iOS plugins missing: {', '.join(sorted(missing))}")
    for name, plugin in native.items():
        platform = "darwin" if plugin.get("shared_darwin_source") else "ios"
        manifest = Path(plugin["path"]) / platform / name / "Package.swift"
        if not manifest.is_file():
            raise SystemExit(f"{name} does not provide its expected Swift package: {manifest}")


def resolved_uploader():
    for pod_artifact in ("Podfile", "Podfile.lock", "Pods"):
        if (IOS / pod_artifact).exists():
            raise SystemExit(f"Unexpected CocoaPods artifact: ios/{pod_artifact}")

    generated_package = (
        IOS / "Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift"
    )
    if not generated_package.is_file():
        raise SystemExit("Flutter did not generate the iOS Swift plugin package.")
    contents = generated_package.read_text(encoding="utf-8")
    for firebase_product in ("firebase-core", "firebase-analytics", "firebase-crashlytics"):
        if firebase_product not in contents:
            raise SystemExit(f"Flutter's iOS Swift package is missing {firebase_product}.")

    # Flutter's Xcode integration passes -clonedSourcePackagesDirPath pointing
    # here. Use that exact checkout, not an SDK in Pods or another DerivedData.
    uploader = (
        ROOT / "build/ios/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/upload-symbols"
    )
    if not uploader.is_file() or not os.access(uploader, os.X_OK):
        raise SystemExit(f"Missing SwiftPM Crashlytics uploader: {uploader}")
    print(uploader)


def validated_lock(raw, path, expected_firebase):
    document = json.loads(raw)
    pins = document["pins"]
    by_identity = {}
    for pin in pins:
        identity = pin["identity"]
        source = urlsplit(pin["location"])
        if (
            identity in by_identity
            or pin["kind"] != "remoteSourceControl"
            or source.scheme != "https"
            or source.netloc != "github.com"
            or not source.path
            or source.query
            or source.fragment
        ):
            raise SystemExit(f"{path}: duplicate or unexpected source for {identity}.")
        by_identity[identity] = pin
    firebase = by_identity.get("firebase-ios-sdk")
    if not firebase or firebase["state"].get("version") != expected_firebase:
        raise SystemExit(f"{path}: expected Firebase Apple SDK {expected_firebase}.")
    # Ignore JSON whitespace, key order and pin list order, but not any fields.
    return {**document, "pins": by_identity}


def check_locks(expected_firebase, output):
    baseline = None
    snapshots = {}
    for path in LOCK_PATHS:
        committed = subprocess.check_output(
            ["git", "show", f"HEAD:{path.as_posix()}"], cwd=ROOT
        )
        raw = (ROOT / path).read_bytes()
        expected = validated_lock(committed, path, expected_firebase)
        if baseline is not None and expected != baseline:
            raise SystemExit(f"{path}: the two tracked locks disagree.")
        baseline = expected
        if validated_lock(raw, path, expected_firebase) != expected:
            raise SystemExit(f"{path}: Swift package resolution drifted from Git HEAD.")
        snapshots[path] = raw
        print(f"{path}: verified {len(expected['pins'])} exact Swift package pins.")

    # Do not export a partial artifact if either workspace fails verification.
    if output is not None:
        for path, raw in snapshots.items():
            destination = output / path
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(raw)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=("plugins", "resolved", "lock"))
    parser.add_argument("--firebase-version")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.phase == "plugins":
        check_plugins()
    elif args.phase == "resolved":
        resolved_uploader()
    elif args.firebase_version is None:
        parser.error("--firebase-version is required for lock validation")
    else:
        check_locks(args.firebase_version, args.output)
