"""Offline fixtures for the dual-target archive verifier. No production profile or certificate is used."""
import contextlib
import datetime as dt
import io
import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import verify_release


class DualTargetReleaseVerifierTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="clearpulse-fixture-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.ios_app = self.root / "ClearPulse.app"
        self.watch_app = self.ios_app / "Watch" / "ClearPulseWatch.app"
        self.ios_app.mkdir(parents=True)
        self.watch_app.mkdir(parents=True)

        ios_info = {
            "CFBundleIdentifier": verify_release.IOS_BUNDLE_ID,
            "CFBundlePackageType": "APPL",
            "DTPlatformName": "iphoneos",
            "CFBundleShortVersionString": "1.0.0",
            "CFBundleVersion": "1",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "CFBundleExecutable": "ClearPulse",
            "NSHealthShareUsageDescription": "Reads Apple Health data locally.",
            "NSHealthUpdateUsageDescription": "Read-only; does not write HealthKit records.",
            "NSLocationWhenInUseUsageDescription": "Uses location for route navigation synced to Apple Watch.",
            "NSLocationAlwaysAndWhenInUseUsageDescription": "Captures precision Watch disconnect location in background.",
            "NSBluetoothAlwaysUsageDescription": "Monitors Apple Watch Bluetooth link for disconnect pin capture.",
        }
        watch_info = {
            "CFBundleIdentifier": verify_release.WATCH_BUNDLE_ID,
            "CFBundlePackageType": "APPL",
            "DTPlatformName": "watchos",
            "CFBundleShortVersionString": "1.0.0",
            "CFBundleVersion": "1",
            "CFBundleSupportedPlatforms": ["WatchOS"],
            "CFBundleExecutable": "ClearPulseWatch",
            "WKApplication": True,
            "WKCompanionAppBundleIdentifier": verify_release.IOS_BUNDLE_ID,
            "NSHealthShareUsageDescription": "Reads live workout heart rate during push-ups and squats.",
            "NSHealthUpdateUsageDescription": "Saves completed push-up and squat workouts to Apple Health.",
        }
        (self.ios_app / "Info.plist").write_bytes(plistlib.dumps(ios_info))
        (self.ios_app / "ClearPulse").write_bytes(b"ios-bin")
        (self.ios_app / "silent_haptic.wav").write_bytes(b"RIFF-silent")
        (self.ios_app / "embedded.mobileprovision").write_bytes(b"ios-profile")

        (self.watch_app / "Info.plist").write_bytes(plistlib.dumps(watch_info))
        (self.watch_app / "ClearPulseWatch").write_bytes(b"watch-bin")
        (self.watch_app / "silent_haptic.wav").write_bytes(b"RIFF-silent")
        (self.watch_app / "embedded.mobileprovision").write_bytes(b"watch-profile")

        self.cert_bytes = b"offline-cert-fixture"
        self.ios_entitlements = {
            "application-identifier": "LOCALTEST1." + verify_release.IOS_BUNDLE_ID,
            "com.apple.developer.team-identifier": "LOCALTEST1",
            "get-task-allow": False,
            "com.apple.developer.healthkit": True,
            "com.apple.developer.healthkit.background-delivery": True,
        }
        self.watch_entitlements = {
            "application-identifier": "LOCALTEST1." + verify_release.WATCH_BUNDLE_ID,
            "com.apple.developer.team-identifier": "LOCALTEST1",
            "get-task-allow": False,
            "com.apple.developer.healthkit": True,
        }

    def make_profile(self, entitlements):
        return {
            "TeamIdentifier": ["LOCALTEST1"],
            "ApplicationIdentifierPrefix": ["LOCALTEST1"],
            "Platform": ["iOS"],
            "ExpirationDate": dt.datetime.now(dt.timezone.utc) + dt.timedelta(days=1),
            "Entitlements": entitlements,
            "DeveloperCertificates": [self.cert_bytes],
        }

    def fake_command(self, *args):
        if args[0] == "/usr/bin/security":
            target = args[-1]
            ent = self.watch_entitlements if "ClearPulseWatch.app" in target else self.ios_entitlements
            return plistlib.dumps(self.make_profile(ent))
        if "--entitlements" in args:
            target = args[-1]
            ent = self.watch_entitlements if "ClearPulseWatch.app" in target else self.ios_entitlements
            return plistlib.dumps(ent, fmt=plistlib.FMT_XML)
        bound = [a for a in args if a.startswith("--extract-certificates=")]
        if bound:
            Path(bound[0].split("=", 1)[1] + "0").write_bytes(self.cert_bytes)
            return b""
        if "--verify" in args:
            return b""
        self.fail(f"Unexpected command: {args}")

    def test_valid_dual_target_tree_passes(self):
        with patch.object(verify_release, "command", side_effect=self.fake_command), contextlib.redirect_stdout(io.StringIO()):
            verify_release.verify_tree(self.root, "LOCALTEST1", "1.0.0", "1", "Offline Dual Fixture")

    def test_missing_healthkit_entitlement_fails_closed(self):
        self.ios_entitlements.pop("com.apple.developer.healthkit")
        with patch.object(verify_release, "command", side_effect=self.fake_command):
            with self.assertRaisesRegex(RuntimeError, "HealthKit entitlement missing"):
                verify_release.verify_tree(self.root, "LOCALTEST1", "1.0.0", "1", "Offline Dual Fixture")


if __name__ == "__main__":
    unittest.main()
