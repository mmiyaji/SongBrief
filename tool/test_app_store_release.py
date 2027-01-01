import unittest

from app_store_release import MANUAL_RELEASE, WHATS_NEW, prepare_release, submit_release


class FakeAPI:
    app_id = "app"

    def __init__(self, responses):
        self.responses = responses
        self.writes = []

    def request(self, path, method="GET", data=None, **params):
        if method != "GET":
            self.writes.append((method, path, data))
        return {"data": self.responses[(method, path)]}


def target(state="PREPARE_FOR_SUBMISSION"):
    return {"id": "version", "attributes": {"appStoreState": state}}


class ReleaseGuardTests(unittest.TestCase):
    def test_wrong_marketing_version_is_not_attached(self):
        api = FakeAPI({
            ("GET", "builds"): [{"id": "build", "attributes": {"processingState": "VALID"}}],
            ("GET", "builds/build/preReleaseVersion"): {"attributes": {"version": "1.0.2", "platform": "IOS"}},
        })
        with self.assertRaisesRegex(RuntimeError, "matching"):
            prepare_release(api, [], "1.2.11", "123")
        self.assertEqual(api.writes, [])

    def test_invalid_build_is_not_attached(self):
        api = FakeAPI({
            ("GET", "builds"): [{"id": "build", "attributes": {"processingState": "PROCESSING"}}],
            ("GET", "builds/build/preReleaseVersion"): {"attributes": {"version": "1.2.11", "platform": "IOS"}},
        })
        with self.assertRaisesRegex(RuntimeError, "valid and unexpired"):
            prepare_release(api, [], "1.2.11", "123")
        self.assertEqual(api.writes, [])

    def test_unconfigured_version_writes_nothing(self):
        api = FakeAPI({})
        with self.assertRaisesRegex(RuntimeError, "not configured"):
            prepare_release(api, [], "9.9.9", "123")
        self.assertEqual(api.writes, [])

    def test_new_draft_uses_manual_release_and_version_specific_notes(self):
        version = target()
        version["attributes"].update({"versionString": "1.2.11", "releaseType": MANUAL_RELEASE})
        previous = {"attributes": {"appStoreState": "READY_FOR_SALE", "versionString": "1.2.10",
                                   "copyright": "SongBrief"}}
        locales = [
            {"id": locale, "attributes": {"locale": locale, "description": "Existing description",
                                          "whatsNew": note}}
            for locale, note in WHATS_NEW["1.2.11"].items()
        ]
        api = FakeAPI({
            ("GET", "builds"): [{"id": "build", "attributes": {"processingState": "VALID", "version": "123"}}],
            ("GET", "builds/build/preReleaseVersion"): {"attributes": {"version": "1.2.11", "platform": "IOS"}},
            ("POST", "appStoreVersions"): version,
            ("PATCH", "appStoreVersions/version"): version,
            ("PATCH", "appStoreVersions/version/relationships/build"): None,
            ("GET", "appStoreVersions/version"): version,
            ("GET", "appStoreVersions/version/build"): {"attributes": {"version": "123"}},
            ("GET", "appStoreVersions/version/appStoreVersionLocalizations"): locales,
            ("GET", "appStoreVersions/version/appStoreReviewDetail"): {
                "attributes": dict.fromkeys(("contactFirstName", "contactLastName", "contactEmail", "contactPhone"), "fixture")
            },
            **{("GET", f"appStoreVersionLocalizations/{item['id']}/appScreenshotSets"): [
                {"attributes": {"screenshotDisplayType": "APP_IPHONE_67"}}
            ] for item in locales},
            **{("PATCH", f"appStoreVersionLocalizations/{item['id']}"): item for item in locales},
        })

        _, summary = prepare_release(api, [previous], "1.2.11", "123")

        self.assertEqual(summary["state"], "PREPARE_FOR_SUBMISSION")
        self.assertEqual(summary["releaseType"], "MANUAL")
        self.assertEqual(api.writes[0][2]["data"]["attributes"]["releaseType"], "MANUAL")
        self.assertEqual(api.writes[1][2]["data"]["attributes"]["releaseType"], "MANUAL")
        self.assertEqual(
            {path.rsplit("/", 1)[1]: data["data"]["attributes"]["whatsNew"]
             for method, path, data in api.writes if path.startswith("appStoreVersionLocalizations/")},
            WHATS_NEW["1.2.11"],
        )
        self.assertFalse(any("reviewSubmission" in path or "ReleaseRequest" in path
                             for method, path, data in api.writes))

    def test_calver_new_draft_uses_manual_release_and_version_specific_notes(self):
        version = target()
        version["attributes"].update({"versionString": "27.101.1", "releaseType": MANUAL_RELEASE})
        previous = {"attributes": {"appStoreState": "READY_FOR_SALE", "versionString": "1.2.15",
                                   "copyright": "SongBrief"}}
        locales = [
            {"id": locale, "attributes": {"locale": locale, "description": "Existing description",
                                          "whatsNew": note}}
            for locale, note in WHATS_NEW["27.101.1"].items()
        ]
        api = FakeAPI({
            ("GET", "builds"): [{"id": "build", "attributes": {"processingState": "VALID", "version": "2701011200"}}],
            ("GET", "builds/build/preReleaseVersion"): {"attributes": {"version": "27.101.1", "platform": "IOS"}},
            ("POST", "appStoreVersions"): version,
            ("PATCH", "appStoreVersions/version"): version,
            ("PATCH", "appStoreVersions/version/relationships/build"): None,
            ("GET", "appStoreVersions/version"): version,
            ("GET", "appStoreVersions/version/build"): {"attributes": {"version": "2701011200"}},
            ("GET", "appStoreVersions/version/appStoreVersionLocalizations"): locales,
            ("GET", "appStoreVersions/version/appStoreReviewDetail"): {
                "attributes": dict.fromkeys(("contactFirstName", "contactLastName", "contactEmail", "contactPhone"), "fixture")
            },
            **{("GET", f"appStoreVersionLocalizations/{item['id']}/appScreenshotSets"): [
                {"attributes": {"screenshotDisplayType": "APP_IPHONE_67"}}
            ] for item in locales},
            **{("PATCH", f"appStoreVersionLocalizations/{item['id']}"): item for item in locales},
        })

        _, summary = prepare_release(api, [previous], "27.101.1", "2701011200")

        self.assertEqual(summary["state"], "PREPARE_FOR_SUBMISSION")
        self.assertEqual(summary["releaseType"], "MANUAL")
        self.assertEqual(api.writes[0][2]["data"]["attributes"]["releaseType"], "MANUAL")
        self.assertEqual(api.writes[1][2]["data"]["attributes"]["releaseType"], "MANUAL")
        self.assertEqual(
            {path.rsplit("/", 1)[1]: data["data"]["attributes"]["whatsNew"]
             for method, path, data in api.writes if path.startswith("appStoreVersionLocalizations/")},
            WHATS_NEW["27.101.1"],
        )
        self.assertFalse(any("reviewSubmission" in path or "ReleaseRequest" in path
                             for method, path, data in api.writes))

    def test_calver_requires_new_distribution_build_and_matches_uploaded_version(self):
        api = FakeAPI({})
        with self.assertRaises(ValueError):
            prepare_release(api, [], "27.101.1", "25")
        self.assertEqual(api.writes, [])
        api = FakeAPI({
            ("GET", "builds"): [{"id": "build", "attributes": {"processingState": "VALID"}}],
            ("GET", "builds/build/preReleaseVersion"): {"attributes": {"version": "1.2.15", "platform": "IOS"}},
        })
        with self.assertRaisesRegex(RuntimeError, "matching"):
            prepare_release(api, [], "27.101.1", "2701011200")
        self.assertEqual(api.writes, [])

    def test_calver_candidate_cannot_create_an_older_store_version(self):
        api = FakeAPI({
            ("GET", "builds"): [{"id": "build", "attributes": {"processingState": "VALID"}}],
            ("GET", "builds/build/preReleaseVersion"): {"attributes": {"version": "27.101.1", "platform": "IOS"}},
        })
        previous = {"attributes": {"appStoreState": "READY_FOR_SALE", "versionString": "27.1105.1", "copyright": "SongBrief"}}
        with self.assertRaisesRegex(RuntimeError, "must exceed"):
            prepare_release(api, [previous], "27.101.1", "2701011200")
        self.assertEqual(api.writes, [])

    def test_unrelated_review_items_block_submission(self):
        item = {"relationships": {"appStoreVersion": {"data": {"id": "version"}}}}
        api = FakeAPI({
            ("GET", "apps/app/reviewSubmissions"): [{"id": "review", "attributes": {"state": "READY_FOR_REVIEW"}}],
            ("GET", "reviewSubmissions/review/items"): [item, {"id": "unrelated"}],
        })
        with self.assertRaisesRegex(RuntimeError, "unrelated"):
            submit_release(api, target())
        self.assertEqual(api.writes, [])

    def test_only_verified_item_is_submitted(self):
        item = {"relationships": {"appStoreVersion": {"data": {"id": "version"}}}}
        api = FakeAPI({
            ("GET", "apps/app/reviewSubmissions"): [{"id": "review", "attributes": {"state": "READY_FOR_REVIEW"}}],
            ("GET", "reviewSubmissions/review/items"): [item],
            ("PATCH", "reviewSubmissions/review"): {"id": "review", "attributes": {"state": "WAITING_FOR_REVIEW"}},
        })
        self.assertEqual(submit_release(api, target())["state"], "WAITING_FOR_REVIEW")
        self.assertEqual(len(api.writes), 1)
        self.assertTrue(api.writes[0][2]["data"]["attributes"]["submitted"])

    def test_manually_approved_version_is_not_resubmitted(self):
        api = FakeAPI({})
        self.assertTrue(submit_release(api, target("PENDING_DEVELOPER_RELEASE"))["alreadySubmitted"])
        self.assertEqual(api.writes, [])

    def test_submitted_version_is_not_submitted_twice(self):
        api = FakeAPI({})
        self.assertTrue(submit_release(api, target("WAITING_FOR_REVIEW"))["alreadySubmitted"])
        self.assertEqual(api.writes, [])


if __name__ == "__main__":
    unittest.main()
