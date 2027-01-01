from datetime import datetime, timedelta, timezone
from pathlib import Path
import plistlib
import re
import tempfile
import unittest
import zipfile

from ios_release_version import (
    MIN_DISTRIBUTION_BUILD, guard_upload, read_version_name, resolve,
    validate_calver, validate_distribution_build, verify_ipa, version_tuple,
)

class VersionTests(unittest.TestCase):
    def test_calendar_and_numeric_order(self):
        versions = ['27.101.1','27.101.2','27.105.1','27.1105.1','28.101.1','28.229.1']
        for value in versions:
            self.assertEqual(validate_calver(value), value)
        self.assertEqual(sorted(versions, key=version_tuple), versions)
        self.assertGreater(version_tuple('27.101.1'), version_tuple('1.2.15'))
        for invalid in ['27.0101.1','027.101.1','27.101.01','27.101.0','27.229.1','27.1301.1','27.100.1','27.1.1','27.101.1-beta','27.101.1\n','27.101.1.1']:
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                validate_calver(invalid)

    def test_source_frozen_for_later_uploads(self):
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory)/'pubspec.yaml'
            file.write_text('version: 27.101.1+25\n', encoding='utf8')
            a = datetime(2027,1,1,12,0,tzinfo=timezone.utc)
            b = a + timedelta(days=4)
            self.assertEqual(resolve(pubspec=file, now=a), ('27.101.1','2701011200'))
            self.assertEqual(resolve(pubspec=file, now=b), ('27.101.1','2701051200'))
            self.assertEqual(resolve('2701051300',pubspec=file,now=a),('27.101.1','2701051300'))
            with self.assertRaises(ValueError):
                resolve('2701011133',pubspec=file,now=b)
            with self.assertRaises(ValueError):
                resolve(pubspec=file,now=datetime(2027,1,1))
            for bad in ['27.101.1','27.101.1+0','27.0101.1+25','27.101.1+025','27.101.1+25\nversion: 27.101.2+26']:
                file.write_text('version: '+bad+'\n', encoding='utf8')
                with self.assertRaises(ValueError):
                    read_version_name(file)

    def test_distribution_build_validation(self):
        self.assertEqual(validate_distribution_build(str(MIN_DISTRIBUTION_BUILD+1)),str(MIN_DISTRIBUTION_BUILD+1))
        for bad in [str(MIN_DISTRIBUTION_BUILD),'24','0','2701011132','02701011134','1.2.3','2701011134\n','2701011134/','2701011199','2702301200','270101113400']:
            with self.assertRaises(ValueError): validate_distribution_build(bad)

class SourceWiringTests(unittest.TestCase):
    def test_source_version_and_native_inheritance(self):
        root = Path(__file__).resolve().parent.parent
        self.assertEqual(read_version_name(root / "pubspec.yaml"), validate_calver(read_version_name(root / "pubspec.yaml")))
        runner = plistlib.loads((root / "ios/Runner/Info.plist").read_bytes())
        widget = plistlib.loads((root / "ios/SongBriefWidget/Info.plist").read_bytes())
        self.assertEqual(runner["CFBundleShortVersionString"], "$(FLUTTER_BUILD_NAME)")
        self.assertEqual(runner["CFBundleVersion"], "$(FLUTTER_BUILD_NUMBER)")
        self.assertEqual(widget["CFBundleShortVersionString"], "$(MARKETING_VERSION)")
        self.assertEqual(widget["CFBundleVersion"], "$(CURRENT_PROJECT_VERSION)")
        project = (root / "ios/Runner.xcodeproj/project.pbxproj").read_text(encoding="utf8")
        for target in ("app.songbrief.songbrief", "app.songbrief.songbrief.widget"):
            config_blocks = [block for block in re.findall(r"buildSettings = \{(.*?)\n\t\t\t\};", project, flags=re.S) if f"PRODUCT_BUNDLE_IDENTIFIER = {target};" in block]
            self.assertEqual(len(config_blocks), 3, target)
            for block in config_blocks:
                self.assertIn('MARKETING_VERSION = "$(FLUTTER_BUILD_NAME)";', block)
                self.assertIn('CURRENT_PROJECT_VERSION = "$(FLUTTER_BUILD_NUMBER)";', block)
        workflow = (root / ".github/workflows/ios-testflight.yml").read_text(encoding="utf8")
        self.assertRegex(workflow, r"<key>manageAppVersionAndBuildNumber</key>\s*<false/>")
        self.assertLess(workflow.index("verify-ipa"), workflow.index("xcrun altool --upload-app"))
        self.assertLess(workflow.index("guard-upload"), workflow.index("xcrun altool --upload-app"))

class FakeAPI:
    app_id='songbrief'
    def __init__(self, builds=None,uploads=None,next_url=None,more=None):
        self.calls=[]; self.builds=builds or []; self.uploads=uploads or []; self.next_url=next_url; self.more=more or []
    def request(self,path,**params):
        self.calls.append((path,params))
        if 'cursor' in params:
            return {'data':[{'attributes':{'version':x}} for x in self.more]}
        if path=='builds':
            return {'data':[{'attributes':{'version':x}} for x in self.builds], 'links':{'next':self.next_url}}
        if path=='apps/songbrief/buildUploads':
            return {'data':[{'attributes':{'cfBundleVersion':x}} for x in self.uploads]}
        raise AssertionError(path)

class UploadTests(unittest.TestCase):
    def test_strict_increase(self):
        for api in [FakeAPI(['2701011200']),FakeAPI([],['2701011200']),FakeAPI(['2701011300']),FakeAPI([],['2701011300'])]:
            with self.assertRaisesRegex(RuntimeError,'strictly exceed'):
                guard_upload(api,'2701011200')
        api=FakeAPI(['1.0.2','2701011199'],['2701011199'])
        guard_upload(api,'2701011200')
        self.assertEqual(api.calls,[('builds',{'filter[app]':'songbrief','fields[builds]':'version','limit':200}),('apps/songbrief/buildUploads',{'fields[buildUploads]':'cfBundleVersion','limit':200})])
    def test_paginated_and_foreign_link(self):
        api=FakeAPI(['2701011199'], next_url='https://api.appstoreconnect.apple.com/v1/builds?cursor=next',more=['2701011201'])
        with self.assertRaisesRegex(RuntimeError,'strictly exceed'): guard_upload(api,'2701011200')
        api=FakeAPI(next_url='https://example.org/v1/builds?cursor=next')
        with self.assertRaisesRegex(RuntimeError,'pagination URL'): guard_upload(api,'2701011200')
        self.assertEqual(len(api.calls),1)

    def test_missing_malformed_and_denied_fail_closed(self):
        for api in [FakeAPI([None]), FakeAPI([], ["beta-1"]), FakeAPI(["1.2.3.4"])]:
            with self.assertRaisesRegex(ValueError, 'missing or not numeric'):
                guard_upload(api, '2701011200')
        class DeniedAPI(FakeAPI):
            def request(self,path,**params):
                if path == 'apps/songbrief/buildUploads':
                    raise RuntimeError('HTTP 403')
                return super().request(path,**params)
        with self.assertRaisesRegex(RuntimeError, '403'):
            guard_upload(DeniedAPI(['2701011199']), '2701011200')

    def test_repeated_page_fails_closed(self):
        class RepeatingAPI(FakeAPI):
            def request(self,path,**params):
                return {'data': [], 'links':{'next':'https://api.appstoreconnect.apple.com/v1/builds?cursor=repeat'}}
        with self.assertRaisesRegex(RuntimeError, 'repeated'):
            guard_upload(RepeatingAPI(), '2701011200')

class IPATests(unittest.TestCase):
    def fixture(self, path, *, widget_version='27.101.1', widget_build='2701011200', widget=True, duplicate=False, app_version='27.101.1', app_build='2701011200'):
        with zipfile.ZipFile(path,'w') as archive:
            def add(name,identifier,version,build):
                archive.writestr(name,plistlib.dumps({'CFBundleIdentifier':identifier,'CFBundleShortVersionString':version,'CFBundleVersion':build},fmt=plistlib.FMT_BINARY))
            add('Payload/Runner.app/Info.plist','app.songbrief.songbrief',app_version,app_build)
            if widget: add('Payload/Runner.app/PlugIns/SongBriefWidget.appex/Info.plist','app.songbrief.songbrief.widget',widget_version,widget_build)
            if duplicate: add('Payload/Runner.app/PlugIns/Duplicate.appex/Info.plist','app.songbrief.songbrief.widget',widget_version,widget_build)
    def test_exact_app_and_widget(self):
        with tempfile.TemporaryDirectory() as directory:
            file=Path(directory)/'fixture.ipa';self.fixture(file)
            verify_ipa(file,'27.101.1','2701011200')
            for kwargs in [{'widget_version':'1.2.15'},{'widget_build':'25'},{'widget':False},{'duplicate':True},{'app_version':'1.2.15'},{'app_build':'25'}]:
                with self.subTest(kwargs=kwargs),self.assertRaises(ValueError):
                    self.fixture(file,**kwargs);verify_ipa(file,'27.101.1','2701011200')

if __name__=='__main__': unittest.main()
