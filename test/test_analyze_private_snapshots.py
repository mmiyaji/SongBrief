import base64
import json
import tempfile
import unittest
import zlib
from pathlib import Path

from tool.analyze_private_snapshots import analyze


def entry(raw, **changes):
    compressor = zlib.compressobj(wbits=-zlib.MAX_WBITS)
    payload = compressor.compress(raw) + compressor.flush()
    row = {
        "formatVersion": 1,
        "encoding": "zlib+base64",
        "dateKey": "2026-11-27",
        "originalBytes": len(raw),
        "payload": base64.b64encode(payload).decode("ascii"),
    }
    row.update(changes)
    return row


class SnapshotCompressionAnalysisTest(unittest.TestCase):
    def run_archive(self, rows):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "archive.jsonl"
            path.write_text("".join(json.dumps(row) + "\n" for row in rows))
            return analyze(path)

    def test_lossless_bytes_and_counts_without_exposing_payload(self):
        raw = b'{"dateKey":"2026-11-27","tracks":[{"futureField":"sensitive"}],"unknown":true}'
        result = self.run_archive([entry(raw)])
        self.assertEqual(result["records"], 1)
        self.assertEqual(result["originalBytes"], len(raw))
        self.assertNotIn("sensitive", json.dumps(result))

    def test_rejects_damaged_or_unknown_format(self):
        raw = b'{"dateKey":"2026-11-27"}'
        with self.assertRaises(ValueError):
            self.run_archive([entry(raw, originalBytes=3)])
        with self.assertRaises(ValueError):
            self.run_archive([entry(raw, formatVersion=2)])
        with self.assertRaises(ValueError):
            self.run_archive([entry(raw, payload="not base64!")])
        with self.assertRaises(ValueError):
            self.run_archive([entry(raw), entry(raw)])
        with self.assertRaises(ValueError):
            self.run_archive([entry(raw, dateKey="2026-11-28")])
        good = base64.b64decode(entry(raw)["payload"])
        for broken in (good + b"junk", good + good, good[:-1]):
            with self.subTest(broken=broken), self.assertRaises((ValueError, zlib.error)):
                self.run_archive([entry(raw, payload=base64.b64encode(broken).decode())])
        with self.assertRaises(ValueError):
            self.run_archive([entry(raw, originalBytes=1)])
        for invalid in (
            b'{"dateKey":"2026-11-27","x":NaN}',
            b'{"dateKey":"2026-11-27","x":1,"x":2}',
        ):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                self.run_archive([entry(invalid)])

    def test_rejects_invalid_outer_json(self):
        for invalid in ('{"formatVersion":1,"formatVersion":1}', '{"value":NaN}'):
            with self.subTest(invalid=invalid), tempfile.TemporaryDirectory() as folder:
                path = Path(folder) / "archive.jsonl"
                path.write_text(invalid)
                with self.assertRaises(ValueError):
                    analyze(path)


if __name__ == "__main__":
    unittest.main()
