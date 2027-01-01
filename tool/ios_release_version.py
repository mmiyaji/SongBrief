"""Frozen CalVer marketing version and independent iOS build validation."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone, date
from pathlib import Path
import plistlib
import re
from urllib.parse import parse_qsl, urlparse
import zipfile

# Last accepted pre-CalVer TestFlight build, kept as a migration floor. Local
# pubspec build suffixes are not App Store distribution build numbers.
MIN_DISTRIBUTION_BUILD = 2701011133
_INTEGER = r"(?:0|[1-9][0-9]*)"
_VERSION = re.compile(rf"({_INTEGER})\.({_INTEGER})\.({_INTEGER})\Z")


def version_tuple(value: str) -> tuple[int, int, int]:
    """Numerically compare Apple marketing versions, including legacy 1.x.y."""
    match = _VERSION.fullmatch(value)
    if not match:
        raise ValueError(f"Invalid marketing version: {value!r}")
    return tuple(map(int, match.groups()))


def validate_calver(value: str) -> str:
    """YY.MDD.N (month/day packed as MMDD without a leading zero)."""
    year, month_day, release = version_tuple(value)
    month, day = divmod(month_day, 100)
    if not 1 <= year <= 99 or release < 1:
        raise ValueError(f"Invalid CalVer year or sequence: {value!r}")
    try:
        date(2000 + year, month, day)
    except ValueError as error:
        raise ValueError(f"Invalid CalVer calendar date: {value!r}") from error
    return value


def read_version_name(path: Path = Path("pubspec.yaml")) -> str:
    version_lines = [line.split(":", 1)[1].strip() for line in path.read_text(encoding="utf-8").splitlines() if line.startswith("version:")]
    if len(version_lines) != 1:
        raise ValueError("Expected exactly one pubspec version entry.")
    version, separator, local_build = version_lines[0].partition("+")
    if not separator or not re.fullmatch(r"[1-9][0-9]*", local_build):
        raise ValueError("Expected a positive, independent source build suffix.")
    return validate_calver(version)


def validate_distribution_build(value: str) -> str:
    if not re.fullmatch(r"[1-9][0-9]{9}", value):
        raise ValueError("Distribution build must be a ten-digit UTC yyMMddHHmm integer (no leading zero).")
    try:
        datetime.strptime(value, "%y%m%d%H%M")
    except ValueError as error:
        raise ValueError("Distribution build must represent a valid UTC yyMMddHHmm timestamp.") from error
    if int(value) <= MIN_DISTRIBUTION_BUILD:
        raise ValueError(f"Distribution build must exceed the last accepted migration build {MIN_DISTRIBUTION_BUILD}.")
    return value


def resolve(build: str = "", *, pubspec: Path = Path("pubspec.yaml"), now: datetime | None = None) -> tuple[str, str]:
    # Marketing name never follows CI clock: it is fixed on the candidate's
    # source cut (JST). UTC is used only by the independent archive build ID.
    current = now or datetime.now(timezone.utc)
    if current.tzinfo is None:
        raise ValueError("UTC-aware time required.")
    raw_build = build or current.astimezone(timezone.utc).strftime("%y%m%d%H%M")
    return read_version_name(pubspec), validate_distribution_build(raw_build)


def _build_tuple(value: str) -> tuple[int, int, int]:
    if not isinstance(value, str) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", value):
        raise ValueError("An existing App Store build ID is missing or not numeric; cannot verify monotonicity.")
    parts = [int(part) for part in value.split(".")]
    return tuple((parts + [0, 0])[:3])


def _pages(api, path: str, **params):
    """Follow only Apple's own pagination links; never forward auth elsewhere."""
    seen = set()
    while True:
        payload = api.request(path, **params)
        yield from payload["data"]
        next_url = payload.get("links", {}).get("next")
        if not next_url:
            break
        if next_url in seen:
            raise RuntimeError("App Store pagination repeated a page.")
        seen.add(next_url)
        parsed = urlparse(next_url)
        if parsed.scheme != "https" or parsed.netloc != "api.appstoreconnect.apple.com" or not parsed.path.startswith("/v1/") or parsed.fragment:
            raise RuntimeError("Unexpected App Store pagination URL.")
        path = parsed.path.removeprefix("/v1/")
        params = dict(parse_qsl(parsed.query, keep_blank_values=True))


def guard_upload(api, build: str) -> None:
    """Reject old/colliding distribution IDs before Apple upload; read only."""
    candidate = _build_tuple(validate_distribution_build(build))
    existing = [item.get("attributes", {}).get("version") for item in _pages(
        api, "builds", **{"filter[app]": api.app_id, "fields[builds]": "version", "limit": 200}
    )]
    # Pending or failed upload records can precede the corresponding build
    # record. Intentionally reserve every observed ID, regardless of state.
    existing += [item.get("attributes", {}).get("cfBundleVersion") for item in _pages(
        api, f"apps/{api.app_id}/buildUploads", **{"fields[buildUploads]": "cfBundleVersion", "limit": 200}
    )]
    if any(candidate <= _build_tuple(value) for value in existing):
        raise RuntimeError("Distribution build number must strictly exceed all existing App Store builds/uploads; use a later UTC build ID.")


def verify_ipa(path: Path, version: str, build: str) -> None:
    """Read actual Info.plist entries from both signed bundles, not build env."""
    validate_calver(version)
    validate_distribution_build(build)
    expected = {
        "app.songbrief.songbrief": re.compile(r"Payload/[^/]+\.app/Info\.plist\Z"),
        "app.songbrief.songbrief.widget": re.compile(r"Payload/[^/]+\.app/PlugIns/[^/]+\.appex/Info\.plist\Z"),
    }
    with zipfile.ZipFile(path) as archive:
        found = {}
        for member in archive.infolist():
            if not any(pattern.fullmatch(member.filename) for pattern in expected.values()):
                continue
            info = plistlib.loads(archive.read(member))
            identifier = info.get("CFBundleIdentifier")
            if identifier not in expected:
                continue
            if identifier in found or not expected[identifier].fullmatch(member.filename):
                raise ValueError(f"Unexpected or duplicate bundle location: {identifier}")
            found[identifier] = info
        if set(found) != set(expected):
            raise ValueError("IPA must contain the main app and SongBrief widget bundles.")
        for identifier, info in found.items():
            if (info.get("CFBundleShortVersionString"), info.get("CFBundleVersion")) != (version, build):
                raise ValueError(f"IPA version/build mismatch in {identifier}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    resolve_parser = sub.add_parser("resolve")
    resolve_parser.add_argument("--build", default="")
    verify_parser = sub.add_parser("verify-ipa")
    verify_parser.add_argument("ipa", type=Path)
    verify_parser.add_argument("--version", required=True)
    verify_parser.add_argument("--build", required=True)
    guard_parser = sub.add_parser("guard-upload")
    guard_parser.add_argument("--build", required=True)
    args = parser.parse_args()
    if args.command == "resolve":
        version, build = resolve(args.build)
        print(f"VERSION_NAME={version}\nBUILD_NUMBER={build}")
    elif args.command == "verify-ipa":
        verify_ipa(args.ipa, args.version, args.build)
        print(f"Verified app and widget versions: {args.version} ({args.build})")
    else:
        from app_store_release import AppStoreAPI
        guard_upload(AppStoreAPI(), args.build)
        print("Distribution build is newer than all existing App Store builds/uploads.")


if __name__ == "__main__":
    main()
