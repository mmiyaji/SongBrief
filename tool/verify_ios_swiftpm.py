#!/usr/bin/env python3
"""Fail closed if the iOS native dependency graph falls back to CocoaPods."""
import argparse
import json
import os
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / "ios"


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


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=("plugins", "resolved"))
    if parser.parse_args().phase == "plugins":
        check_plugins()
    else:
        resolved_uploader()
