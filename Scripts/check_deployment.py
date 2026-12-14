"""Check effective app deployment settings on a Mac with Xcode installed."""
import json
import subprocess
import sys

def verify(settings, configuration, sdk):
    apps = [entry for entry in settings
            if entry["buildSettings"].get("PRODUCT_TYPE") == "com.apple.product-type.application"
            and entry["buildSettings"].get("PLATFORM_NAME") == sdk]
    if not apps:
        raise ValueError(f"{configuration} {sdk}: missing iOS application target")
    for entry in apps:
        value = entry["buildSettings"].get("IPHONEOS_DEPLOYMENT_TARGET")
        label = f"{entry['target']} {configuration} {sdk}"
        if value != "16.0":
            raise ValueError(f"{label}: expected iOS 16.0, got {value!r}")
        print(f"{label}: iOS {value}")

if __name__ == "__main__":
    for configuration in ("Debug", "Release"):
        for sdk in ("iphoneos", "iphonesimulator"):
            platform = "iOS Simulator" if sdk == "iphonesimulator" else "iOS"
            result = subprocess.check_output([
                "xcodebuild", *sys.argv[1:], "-configuration", configuration,
                "-sdk", sdk, "-destination", "generic/platform=" + platform, "-showBuildSettings", "-json"
            ])
            verify(json.loads(result), configuration, sdk)
