#!/usr/bin/env python3
"""Cross-platform source validation for the nine native iOS localizations.

Run from any directory. Xcode's build and actual device widget render remain
separate checks; this catches missing / duplicate resources and unsafe formats
even on Windows.
"""
from pathlib import Path
import json
import plistlib
import re


ROOT = Path(__file__).resolve().parents[1]
LOCALES = {"en", "ja", "zh-Hans", "ko", "zh-Hant", "es", "fr", "de", "pt-BR"}
PERMISSION_KEYS = {
    "CFBundleDisplayName",
    "NSAppleMusicUsageDescription",
    "NSFaceIDUsageDescription",
}
WIDGET_FORMATS = {
    "widget.windowDays",
    "widget.recordedDays",
    "widget.trendAccessibility",
    "widget.recorded7Days",
    "widget.hours",
}


def read_strings(path):
    # Files contain standard quoted OpenStep strings, which also use JSON
    # string escaping. Validate rather than silently throwing away bad lines.
    result = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.strip().startswith("//"):
            continue
        match = re.fullmatch(r'\s*("(?:\\.|[^"\\])*")\s*=\s*("(?:\\.|[^"\\])*");\s*', line)
        assert match, f"{path}: invalid strings line"
        key, value = (json.loads(field) for field in match.groups())
        assert key not in result, f"{path}: duplicate key {key}"
        assert value.strip(), f"{path}: empty value for {key}"
        result[key] = value
    return result


def parse_pbxproj(path):
    # Small OpenStep structural parser for the checked-in Xcode project.
    # Never rewrites the project.
    text = path.read_text(encoding="utf-8")
    token_pattern = re.compile(
        r'\s+|/\*.*?\*/|//[^\n]*|"(?:\\.|[^"\\])*"|[{}()=;,]|[^\s{}()=;,]+',
        re.S,
    )
    tokens = [
        m.group(0)
        for m in token_pattern.finditer(text)
        if not (m.group(0).isspace() or m.group(0).startswith(("/*", "//")))
    ]
    index = 0

    def take():
        nonlocal index
        assert index < len(tokens), "Unexpected end of project"
        token = tokens[index]
        index += 1
        return token

    def eat(expect):
        found = take()
        assert found == expect, f"Expected {expect}, got {found}"

    def value():
        token = take()
        if token == "{":
            result = {}
            while tokens[index] != "}":
                key = take().strip('"')
                eat("=")
                assert key not in result, f"Duplicate project object/field {key}"
                result[key] = value()
                eat(";")
            eat("}")
            return result
        if token == "(":
            result = []
            while tokens[index] != ")":
                result.append(value())
                if tokens[index] == ")":
                    break
                eat(",")
            eat(")")
            return result
        return token[1:-1] if token.startswith('"') else token

    result = value()
    assert index == len(tokens), "Unexpected trailing project content"
    return result


def validate_bundle(project, target_name, folder, filename):
    plist = plistlib.loads((folder / "Info.plist").read_bytes())
    advertised = plist["CFBundleLocalizations"]
    assert set(advertised) == LOCALES and len(advertised) == len(LOCALES), folder
    actual = {p.parent.name.removesuffix(".lproj") for p in folder.glob(f"*.lproj/{filename}")}
    assert actual == LOCALES, (target_name, actual, LOCALES)

    objects = project["objects"]
    targets = [o for o in objects.values() if o.get("isa") == "PBXNativeTarget" and o.get("name") == target_name]
    assert len(targets) == 1, target_name
    target = targets[0]
    phases = [objects[i] for i in target["buildPhases"] if objects[i].get("isa") == "PBXResourcesBuildPhase"]
    assert len(phases) == 1, target_name
    variants = []
    for build_id in phases[0]["files"]:
        build = objects[build_id]
        ref = objects[build["fileRef"]]
        if ref.get("isa") == "PBXVariantGroup" and ref.get("name") == filename:
            variants.append((build["fileRef"], ref))
    assert len(variants) == 1, (target_name, filename, "missing or duplicate resource variant")
    ident, variant = variants[0]
    names = set()
    for child_id in variant["children"]:
        child = objects[child_id]
        name = child["name"]
        assert child["isa"] == "PBXFileReference" and child["lastKnownFileType"] == "text.plist.strings"
        assert child["path"] == f"{name}.lproj/{filename}"
        assert (folder / child["path"]).is_file()
        assert name not in names
        names.add(name)
    assert names == LOCALES

    groups = [
        obj for obj in objects.values()
        if obj.get("isa") == "PBXGroup" and ident in obj.get("children", [])
    ]
    assert len(groups) == 1 and groups[0].get("path") == folder.name, (target_name, filename)


def main():
    runner = ROOT / "ios/Runner"
    widget = ROOT / "ios/SongBriefWidget"
    project = parse_pbxproj(ROOT / "ios/Runner.xcodeproj/project.pbxproj")
    objects = project["objects"]
    known = objects[project["rootObject"]]["knownRegions"]
    assert set(known) == LOCALES | {"Base"} and len(known) == len(LOCALES) + 1
    validate_bundle(project, "Runner", runner, "InfoPlist.strings")
    validate_bundle(project, "SongBriefWidgetExtension", widget, "Widget.strings")

    source = (widget / "SongBriefWidget.swift").read_text(encoding="utf-8")
    keys = set(re.findall(r'case\s+([A-Za-z]+[A-Za-z0-9]*)\s*=\s*"widget\.[A-Za-z0-9]+"', source))
    assert keys and keys == set(re.findall(r'case\s+[A-Za-z0-9]+\s*=\s*"widget\.([A-Za-z0-9]+)"', source))
    assert all(f".{key}" in source.split("private func localized", 1)[1] for key in keys), "Unused localization key"
    assert 'localized("' not in source
    assert ".privacySensitive()" in source and "topTrackHidden ? nil" in source
    native_keys = {f"widget.{key}" for key in keys}
    english_permissions = read_strings(runner / "en.lproj/InfoPlist.strings")
    english_widget = read_strings(widget / "en.lproj/Widget.strings")
    for locale in sorted(LOCALES):
        permissions = read_strings(runner / f"{locale}.lproj/InfoPlist.strings")
        assert permissions.keys() == PERMISSION_KEYS
        assert permissions["CFBundleDisplayName"] == "SongBrief"
        if locale != "en":
            for key in PERMISSION_KEYS - {"CFBundleDisplayName"}:
                assert permissions[key] != english_permissions[key], (locale, key, "untranslated permission")
        strings = read_strings(widget / f"{locale}.lproj/Widget.strings")
        assert strings.keys() == native_keys, (locale, "widget key parity")
        for key, value in strings.items():
            if key in WIDGET_FORMATS:
                assert value.count("%1$@") == 1 and "%" not in value.replace("%1$@", ""), (locale, key, "invalid format")
            else:
                assert "%" not in value, (locale, key, "unexpected format")
            assert "{0}" not in value, (locale, key, "unconverted placeholder")
        if locale != "en":
            assert all(strings[key] != english_widget[key] for key in (
                "widget.openApp", "widget.weeklyDescription", "widget.todayDescription",
            )), f"{locale}: key widget copy is untranslated"
    print(f"PASS: {len(LOCALES)} permission bundles, {len(LOCALES)} widget bundles, "
          f"{len(native_keys)} widget keys, format parity and Xcode resource wiring.")


if __name__ == "__main__":
    main()
