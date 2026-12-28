#!/usr/bin/env python3
"""Phase 2 source membership, scope and added-file hygiene checks; no Apple build."""
import argparse
import json
import plistlib
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = "2f15061c02d42086be032a85be875dfa7851ce21"


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def changed_files(base):
    return sorted(set(git("diff", "--name-only", "--diff-filter=ACMRT", base).decode().splitlines()
                      + git("ls-files", "--others", "--exclude-standard").decode().splitlines()))


def parse_openstep(source):
    # Tokenize quoted strings before comments so URLs and escaped quotes survive.
    tokens = re.findall(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/|[{}()=;,]|[^\s{}()=;,]+', source, re.S)
    tokens = [t for t in tokens if not t.startswith(("//", "/*"))]
    cursor = 0

    def take(expected=None):
        nonlocal cursor
        token = tokens[cursor]
        cursor += 1
        if expected is not None and token != expected:
            raise ValueError(f"Expected {expected}, got {token}")
        return token

    def value():
        token = take()
        if token == "{":
            result = {}
            while tokens[cursor] != "}":
                key = take()
                key = json.loads(key) if key.startswith('"') else key
                take("=")
                if key in result:
                    raise ValueError(f"Duplicate project key: {key}")
                result[key] = value()
                take(";")
            take("}")
            return result
        if token == "(":
            result = []
            while tokens[cursor] != ")":
                result.append(value())
                if tokens[cursor] != ")":
                    take(",")
            take(")")
            return result
        return json.loads(token) if token.startswith('"') else token

    result = value()
    assert cursor == len(tokens), "Trailing project data"
    return result


def check_project():
    ios = ROOT / "ios"
    project = parse_openstep((ios / "Iris.xcodeproj/project.pbxproj").read_text())
    objects = project["objects"]
    project_object = objects[project["rootObject"]]
    paths = {}

    def walk(identifier, parent):
        obj = objects[identifier]
        tree = obj.get("sourceTree", "<group>")
        path = (ios if tree == "SOURCE_ROOT" else parent) / obj.get("path", "")
        if tree == "BUILT_PRODUCTS_DIR":
            return
        if obj["isa"] in ("PBXGroup", "PBXFileSystemSynchronizedRootGroup"):
            paths[identifier] = path
            for child in obj.get("children", []):
                walk(child, path)
        elif obj["isa"] == "PBXFileReference":
            paths[identifier] = path
            if path.suffix != ".xcframework":
                assert path.exists(), f"Missing referenced source/resource: {path.relative_to(ROOT)}"

    walk(project_object["mainGroup"], ios)
    membership = {}
    for target_id in project_object["targets"]:
        target = objects[target_id]
        sources = set()
        for phase_id in target["buildPhases"]:
            phase = objects[phase_id]
            if phase["isa"] == "PBXSourcesBuildPhase":
                for build_id in phase["files"]:
                    sources.add(paths[objects[build_id]["fileRef"]].resolve())
        for group_id in target.get("fileSystemSynchronizedGroups", []):
            group = objects[group_id]
            assert group["isa"] == "PBXFileSystemSynchronizedRootGroup"
            assert not group.get("exceptions"), "Review synchronized-group exclusions"
            sources.update(p.resolve() for p in paths[group_id].rglob("*.swift"))
        membership[target["name"]] = sources
    app = set((ios / "GlassifAI").rglob("*.swift"))
    tests = set((ios / "GlassifAITests").rglob("*.swift"))
    assert {p.resolve() for p in app} == membership["Iris"], "App source membership mismatch"
    assert {p.resolve() for p in tests} == membership["GlassifAITests"], "Test source membership mismatch"
    info = plistlib.loads((ios / "GlassifAI/Info.plist").read_bytes())
    assert info["CFBundleDisplayName"] == "Iris"
    previous_info = plistlib.loads(git("show", f"{BASE}:ios/GlassifAI/Info.plist"))
    assert info["CFBundleURLTypes"] == previous_info["CFBundleURLTypes"]
    assert info["MWDAT"] == previous_info["MWDAT"]
    plistlib.loads((ios / "GlassifAI/GlassifAI.entitlements").read_bytes())
    for path in ios.rglob("*.xcscheme"):
        import xml.etree.ElementTree as ET
        ET.parse(path)
    pins = json.loads((ios / "Iris.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved").read_text())
    versions = {p["identity"]: p["state"]["version"] for p in pins["pins"]}
    assert versions == {"meta-wearables-dat-ios": "1.2.0", "webrtc-xcframework": "144.7559.11"}
    configurations = [o for o in objects.values() if o["isa"] == "XCBuildConfiguration"]
    assert all(o["buildSettings"].get("IPHONEOS_DEPLOYMENT_TARGET", "17.2") == "17.2" for o in configurations)
    print(f"PASS: OpenStep project parsed; {len(app)} app + {len(tests)} test Swift sources assigned to targets; plist, scheme, pins and iOS 17.2 checked.")


def check_scope(base, changed):
    allowed = {
        "README.md", "CONTRIBUTING.md", "docs/BUILDING.md", "docs/IRIS_DEVICE_ACCEPTANCE.md",
        "ios/Iris.xcodeproj/project.pbxproj",
        "ios/Iris.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved",
        "ios/Iris.xcodeproj/xcshareddata/xcschemes/Iris.xcscheme",
        "ios/GlassifAI/Info.plist", "ios/GlassifAI/GlassifAIApp.swift",
        "ios/GlassifAI/Runtime/GlassifAITheme.swift",
        "ios/GlassifAI/Runtime/ChatGPTAccountView.swift",
        "ios/GlassifAI/Settings/SettingsView.swift", "ios/GlassifAI/Views/HomeScreenView.swift",
        "ios/GlassifAI/Assets.xcassets/AppIcon.appiconset/Contents.json",
        "ios/GlassifAI/Assets.xcassets/AppIcon.appiconset/Iris-AppIcon.png",
        "ios/GlassifAI/Assets.xcassets/IrisGlasses.imageset/Contents.json",
        "ios/GlassifAI/Assets.xcassets/IrisGlasses.imageset/IrisGlasses.svg",
        "ios/GlassifAI/Assets.xcassets/IrisRobot.imageset/Contents.json",
        "ios/GlassifAI/Assets.xcassets/IrisRobot.imageset/IrisRobot.svg",
        "ios/GlassifAI/Runtime/CameraControls.swift",
        "ios/GlassifAI/Runtime/ConversationComponents.swift",
        "ios/GlassifAI/Runtime/GlassifAICamera.swift",
        "ios/GlassifAI/Runtime/GlassifAIExperienceView.swift",
        "ios/GlassifAI/Runtime/GlassifAIRealtimeSession.swift",
        "ios/GlassifAI/Runtime/PhoneAudioOutput.swift",
        "ios/GlassifAI/Runtime/VideoPreviewView.swift",
        "ios/GlassifAI/Views/StreamSessionView.swift",
        "ios/GlassifAI/ViewModels/StreamSessionViewModel.swift",
        "ios/GlassifAITests/CameraControlTests.swift",
        "ios/GlassifAITests/GlassifAITests.swift",
        "native/GlassifAICodexBridge/src/lib.rs",
        "scripts/check-ui.sh", "scripts/validation/check-project.py",
        "scripts/validation/PresentationTestRunner.swift", "MACOS_HANDOFF_PHASE2.md",
    }
    assert set(changed) <= allowed, f"Phase 2 scope exceeded: {set(changed) - allowed}"
    print("PASS: Phase 2 and Iris UI file allowlist.")


def check_hygiene(changed):
    patterns = {
        "private key": r"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----",
        "GitHub credential": r"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})\b",
        "bearer credential": r"(?i)Bearer\s+[A-Za-z0-9._~+/=-]{24,}",
        "JWT": r"\beyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{12,}\b",
        "OpenAI credential": r"\bsk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{30,}\b",
    }
    for name in changed:
        path = ROOT / name
        assert path.suffix not in {".p12", ".mobileprovision", ".ipa", ".o", ".pyc"}, f"Unexpected artifact: {name}"
        assert not any(x in path.parts for x in ("DerivedData", "__pycache__", ".build", "target", ".cache")), f"Unexpected cache: {name}"
        if path.suffix == ".png":
            assert path.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"), f"Invalid PNG: {name}"
            continue
        text = path.read_text()
        for label, pattern in patterns.items():
            assert re.search(pattern, text) is None, f"Potential {label} in {name}; inspect locally, never log the matched value"
    print(f"PASS: {len(changed)} changed/new files scanned for credential patterns and generated artifacts (heuristic, plus manual diff review required).")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default=BASE)
    parser.add_argument("--list-swift", action="store_true")
    args = parser.parse_args()
    changed = changed_files(args.base)
    if args.list_swift:
        print("\n".join(p for p in changed if p.endswith(".swift")))
        return
    check_project()
    check_scope(args.base, changed)
    check_hygiene(changed)


if __name__ == "__main__":
    main()
