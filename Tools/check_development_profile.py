"""Read a decoded local development profile on stdin. Never log device identifiers."""
import datetime
import fnmatch
import plistlib
import sys


def verify(profile, team, bundle, now):
    entitlements = profile.get("Entitlements", {})
    if team not in profile.get("TeamIdentifier", []) or entitlements.get("com.apple.developer.team-identifier") != team:
        raise ValueError("The local profile belongs to another development team.")
    allowed = entitlements.get("application-identifier", "")
    if not any(fnmatch.fnmatchcase(f"{prefix}.{bundle}", allowed)
               for prefix in profile.get("ApplicationIdentifierPrefix", [])):
        raise ValueError("The local profile does not cover this bundle identifier.")
    if entitlements.get("get-task-allow") is not True or not profile.get("ProvisionedDevices"):
        raise ValueError("Select an Apple Development profile that includes a test device.")
    if "iOS" not in profile.get("Platform", []):
        raise ValueError("Expected an iOS provisioning profile.")
    expiration = profile.get("ExpirationDate")
    if not isinstance(expiration, datetime.datetime) or expiration <= now:
        raise ValueError("The local development profile is expired or has no expiration date.")


if __name__ == "__main__":
    try:
        now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
        verify(plistlib.loads(sys.stdin.buffer.read()), sys.argv[1], sys.argv[2], now)
    except (ValueError, plistlib.InvalidFileException) as exc:
        raise SystemExit(str(exc)) from None
    print("Checked development profile, team, application ID, platform, device list and expiry.")
