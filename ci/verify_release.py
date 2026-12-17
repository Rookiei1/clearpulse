"""Verify the dual-target iPhone + companion Watch archive and exported IPA before upload."""
import argparse
import datetime as dt
import hashlib
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile

IOS_BUNDLE_ID = "com.rookiei1.clearpulse"
WATCH_BUNDLE_ID = "com.rookiei1.clearpulse.watchkitapp"


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def command(*args):
    result = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    require(result.returncode == 0, f"Package verification command failed: {args[0]}\n{result.stderr.decode(errors='replace')}")
    return result.stdout


def read_plist(data):
    xml_start = data.find(b"<?xml")
    if xml_start >= 0:
        data = data[xml_start:]
    return plistlib.loads(data)


def read_signed_entitlements(app):
    data = command("/usr/bin/codesign", "--display", "--entitlements", "-", "--xml", str(app))
    try:
        entitlements = read_plist(data)
    except (plistlib.InvalidFileException, ValueError) as error:
        raise RuntimeError("codesign did not return a valid XML entitlements plist; refusing upload") from error
    require(isinstance(entitlements, dict), "Signed entitlements must be a plist dictionary")
    return entitlements


def verify_single_target(app, bundle_id, team_id, version, build_number, expected_platform, expected_dt_platform, require_healthkit, require_background_delivery, label):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    expected = {
        "CFBundleIdentifier": bundle_id,
        "CFBundlePackageType": "APPL",
        "DTPlatformName": expected_dt_platform,
        "CFBundleShortVersionString": version,
        "CFBundleVersion": build_number,
    }
    for key, value in expected.items():
        require(info.get(key) == value, f"{label} ({bundle_id}): {key} must be {value!r}; got {info.get(key)!r}")
    require(
        expected_platform in info.get("CFBundleSupportedPlatforms", []),
        f"{label} ({bundle_id}): {expected_platform} platform is missing",
    )
    executable = info.get("CFBundleExecutable", "")
    require(
        executable and Path(executable).name == executable and (app / executable).is_file(),
        f"{label} ({bundle_id}): executable is missing",
    )

    if require_healthkit:
        for purpose_key in ("NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription"):
            val = info.get(purpose_key)
            require(isinstance(val, str) and bool(val.strip()), f"{label} ({bundle_id}): missing {purpose_key}")

    if bundle_id == IOS_BUNDLE_ID:
        for key in (
            "NSLocationWhenInUseUsageDescription",
            "NSLocationAlwaysAndWhenInUseUsageDescription",
            "NSBluetoothAlwaysUsageDescription",
        ):
            val = info.get(key)
            require(isinstance(val, str) and bool(val.strip()), f"{label} ({bundle_id}): missing {key}")

    require(
        (app / "silent_haptic.wav").is_file(),
        f"{label} ({bundle_id}): bundled silent_haptic.wav audio resource is missing",
    )

    command("/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2", str(app))

    profile_path = app / "embedded.mobileprovision"
    require(profile_path.is_file(), f"{label} ({bundle_id}): embedded App Store profile is missing")
    profile = read_plist(command("/usr/bin/security", "cms", "-D", "-i", str(profile_path)))
    require(team_id in profile.get("TeamIdentifier", []), f"{label} ({bundle_id}): provisioning profile Team does not match")
    require("iOS" in profile.get("Platform", []), f"{label} ({bundle_id}): provisioning profile is not for iOS")
    require(
        not profile.get("ProvisionsAllDevices", False) and "ProvisionedDevices" not in profile,
        f"{label} ({bundle_id}): profile must be App Store distribution",
    )
    expiry = profile.get("ExpirationDate")
    require(isinstance(expiry, dt.datetime), f"{label} ({bundle_id}): profile expiration is missing")
    require(expiry.replace(tzinfo=dt.timezone.utc) > dt.datetime.now(dt.timezone.utc), f"{label} ({bundle_id}): provisioning profile has expired")

    profile_entitlements = profile.get("Entitlements", {})
    signed_entitlements = read_signed_entitlements(app)
    prefixes = profile.get("ApplicationIdentifierPrefix", [])
    expected_app_ids = {f"{prefix}.{bundle_id}" for prefix in prefixes}
    require(
        profile_entitlements.get("application-identifier") in expected_app_ids,
        f"{label} ({bundle_id}): profile Bundle ID is incorrect or wildcard",
    )
    require(
        signed_entitlements.get("application-identifier") == profile_entitlements.get("application-identifier"),
        f"{label} ({bundle_id}): signed application-identifier does not match profile",
    )
    require(
        profile_entitlements.get("com.apple.developer.team-identifier") == team_id
        and signed_entitlements.get("com.apple.developer.team-identifier") == team_id,
        f"{label} ({bundle_id}): team entitlement mismatch",
    )
    require(
        profile_entitlements.get("get-task-allow") is False and signed_entitlements.get("get-task-allow") is False,
        f"{label} ({bundle_id}): debugging must be disabled",
    )

    permitted = {
        "application-identifier",
        "com.apple.developer.team-identifier",
        "get-task-allow",
        "beta-reports-active",
        "keychain-access-groups",
    }
    if require_healthkit:
        permitted.update({
            "com.apple.developer.healthkit",
            "com.apple.developer.healthkit.background-delivery",
            "com.apple.developer.healthkit.access",
        })
        require(
            profile_entitlements.get("com.apple.developer.healthkit") is True
            and signed_entitlements.get("com.apple.developer.healthkit") is True,
            f"{label} ({bundle_id}): HealthKit entitlement missing",
        )
        if require_background_delivery:
            require(
                signed_entitlements.get("com.apple.developer.healthkit.background-delivery") is True,
                f"{label} ({bundle_id}): HealthKit background-delivery entitlement missing",
            )

    require(
        set(signed_entitlements) <= permitted,
        f"{label} ({bundle_id}): unexpected signed capability {sorted(set(signed_entitlements) - permitted)}",
    )

    with tempfile.TemporaryDirectory(prefix="clearpulse-certificate-") as directory:
        prefix = str(Path(directory) / "signer")
        command("/usr/bin/codesign", "--display", f"--extract-certificates={prefix}", str(app))
        leaf = Path(prefix + "0")
        require(leaf.is_file(), f"{label} ({bundle_id}): signing certificate is missing")
        digest = hashlib.sha256(leaf.read_bytes()).digest()
        allowed = {hashlib.sha256(cert).digest() for cert in profile.get("DeveloperCertificates", [])}
        require(digest in allowed, f"{label} ({bundle_id}): signing certificate is not included in provisioning profile")
    return info


def verify_tree(root, team_id, version, build_number, label):
    apps = {}
    for candidate in root.rglob("*"):
        if not candidate.is_dir() or candidate.suffix not in (".app", ".appex"):
            continue
        info = plistlib.loads((candidate / "Info.plist").read_bytes())
        bundle = info.get("CFBundleIdentifier")
        require(bundle in (IOS_BUNDLE_ID, WATCH_BUNDLE_ID), f"{label}: unexpected target {bundle}")
        require(bundle not in apps, f"{label}: duplicate bundle ID {bundle}")
        apps[bundle] = (candidate, info)

    require(set(apps) == {IOS_BUNDLE_ID, WATCH_BUNDLE_ID}, f"{label}: expected iPhone + Watch apps; found {sorted(apps)}")
    iphone_app, _ = apps[IOS_BUNDLE_ID]
    watch_app, watch_info = apps[WATCH_BUNDLE_ID]

    require(iphone_app.parent == root, f"{label}: iPhone app must be top-level")
    require(watch_app.parent == iphone_app / "Watch", f"{label}: Watch app must be embedded under Watch/")
    require(watch_info.get("WKApplication") is True, f"{label}: WKApplication must be true on Watch app")
    require(
        watch_info.get("WKCompanionAppBundleIdentifier") == IOS_BUNDLE_ID,
        f"{label}: WKCompanionAppBundleIdentifier must match {IOS_BUNDLE_ID}",
    )

    verify_single_target(
        iphone_app, IOS_BUNDLE_ID, team_id, version, build_number,
        expected_platform="iPhoneOS", expected_dt_platform="iphoneos",
        require_healthkit=True, require_background_delivery=True, label=label,
    )
    verify_single_target(
        watch_app, WATCH_BUNDLE_ID, team_id, version, build_number,
        expected_platform="WatchOS", expected_dt_platform="watchos",
        require_healthkit=True, require_background_delivery=False, label=label,
    )
    print(f"{label}: iPhone + companion Watch signatures, HealthKit, profiles, and {version} ({build_number}) passed.")


def verify(archive, ipa, team_id, version, build_number):
    verify_tree(archive / "Products" / "Applications", team_id, version, build_number, "Archive")
    require(ipa.is_file(), "Exported IPA does not exist")
    with tempfile.TemporaryDirectory(prefix="clearpulse-ipa-") as directory:
        command("/usr/bin/ditto", "-x", "-k", str(ipa), directory)
        verify_tree(Path(directory) / "Payload", team_id, version, build_number, "Exported IPA")

    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as handle:
            handle.write(
                f"### Signed dual-target package verification passed\nArchive and exported IPA match `{IOS_BUNDLE_ID}` + `{WATCH_BUNDLE_ID}`, HealthKit entitlements verified, Team `{team_id}`, version `{version}` build `{build_number}`.\n"
            )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", required=True, type=Path)
    parser.add_argument("--ipa", required=True, type=Path)
    parser.add_argument("--team-id", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build-number", required=True)
    arguments = parser.parse_args()
    verify(arguments.archive, arguments.ipa, arguments.team_id, arguments.version, arguments.build_number)
