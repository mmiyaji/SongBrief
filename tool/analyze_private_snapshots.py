#!/usr/bin/env python3
"""Measure lossless snapshot compression without writing history to disk.

Accepts the private local-snapshot JSONL export; prints aggregate sizes only.
"""

import argparse
import base64
import datetime
import json
import zlib

MAX_SNAPSHOT_BYTES = 64 * 1024 * 1024


def _unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate JSON key in snapshot")
        result[key] = value
    return result


def _invalid_constant(_value):
    raise ValueError("Invalid JSON number in snapshot")


def analyze(path):
    result = {
        "records": 0,
        "originalBytes": 0,
        "compressedBytes": 0,
        "scope": "independent zlib payloads only; excludes headers, indexes and sync overhead",
    }
    dates = set()
    with open(path, "r", encoding="utf-8") as source:
        for line in source:
            row = json.loads(line, object_pairs_hook=_unique_object, parse_constant=_invalid_constant)
            if row.get("formatVersion") != 1 or row.get("encoding") != "zlib+base64":
                raise ValueError("Unsupported snapshot archive format")
            date = row.get("dateKey")
            if not isinstance(date, str):
                raise ValueError("Invalid snapshot date")
            try:
                if datetime.date.fromisoformat(date).isoformat() != date:
                    raise ValueError("Invalid snapshot date")
            except ValueError as error:
                raise ValueError("Invalid snapshot date") from error
            if date in dates:
                raise ValueError("Duplicate snapshot date")
            dates.add(date)
            length = row.get("originalBytes")
            if type(length) is not int or not 0 <= length <= MAX_SNAPSHOT_BYTES:
                raise ValueError("Invalid snapshot byte count")
            payload = base64.b64decode(row["payload"], validate=True)
            decoder = zlib.decompressobj(-zlib.MAX_WBITS)
            raw = decoder.decompress(payload, length + 1)
            if not decoder.eof or decoder.unused_data or decoder.unconsumed_tail:
                raise ValueError("Invalid compressed snapshot stream")
            if len(raw) != length:
                raise ValueError("Snapshot byte count does not match archive")
            snapshot = json.loads(raw, object_pairs_hook=_unique_object, parse_constant=_invalid_constant)
            if not isinstance(snapshot, dict) or snapshot.get("dateKey") != date:
                raise ValueError("Snapshot date does not match archive")
            # Each file is independent: random access never relies on another
            # day's frame. Verify the exact bytes, including unknown fields.
            candidate = zlib.compress(raw, level=6)
            if zlib.decompress(candidate) != raw:
                raise ValueError("Lossless compression verification failed")
            result["records"] += 1
            result["originalBytes"] += len(raw)
            result["compressedBytes"] += len(candidate)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", help="Private local snapshot JSONL export")
    args = parser.parse_args()
    print(json.dumps(analyze(args.archive), sort_keys=True))


if __name__ == "__main__":
    main()
