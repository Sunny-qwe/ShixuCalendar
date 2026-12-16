#!/usr/bin/env python3
"""Generate a deterministic, dependency-free Xcode project on Windows or macOS.

Run again after adding source files. No XcodeGen, CocoaPods or remote packages
are required. This script intentionally preserves user xcuserdata.
"""
from __future__ import annotations

import hashlib
import json
import argparse
import plistlib
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "ShixuCalendar.xcodeproj"
OBJECTS: dict[str, str] = {}


def ident(key: str) -> str:
    return hashlib.sha256(("shixu-v1:" + key).encode()).hexdigest()[:24].upper()


def quote(value: str) -> str:
    return json.dumps(value, ensure_ascii=False)


def array(values: list[str]) -> str:
    return "(\n" + "".join("\t\t\t" + x + ",\n" for x in values) + "\t\t)"


def add(key: str, isa: str, **fields: str) -> str:
    object_id = ident(key)
    if object_id in OBJECTS:
        raise ValueError("Duplicate object key: " + key)
    entries = ["isa = " + isa + ";"] + [name + " = " + value + ";" for name, value in fields.items()]
    OBJECTS[object_id] = "{\n\t\t" + "\n\t\t".join(entries) + "\n\t}"
    return object_id


def reference(path: str, kind: str) -> str:
    return add("file:" + path, "PBXFileReference", lastKnownFileType=kind, path=quote(path), sourceTree=quote("SOURCE_ROOT"))


def build_file(target: str, path: str, file_id: str, settings: str | None = None) -> str:
    fields = {"fileRef": file_id}
    if settings:
        fields["settings"] = settings
    return add("build:" + target + ":" + path, "PBXBuildFile", **fields)


def config_list(name: str, settings: dict[str, str]) -> str:
    ids = []
    for mode in ("Debug", "Release"):
        values = dict(settings)
        if name == "project":
            values.update({"DEBUG_INFORMATION_FORMAT": quote("dwarf" if mode == "Debug" else "dwarf-with-dsym"),
                           "SWIFT_OPTIMIZATION_LEVEL": quote("-Onone" if mode == "Debug" else "-O"),
                           "GCC_OPTIMIZATION_LEVEL": "0" if mode == "Debug" else "s",
                           "SWIFT_ACTIVE_COMPILATION_CONDITIONS": quote("DEBUG $(inherited)" if mode == "Debug" else "$(inherited)"),
                           "ENABLE_TESTABILITY": "YES" if mode == "Debug" else "NO",
                           "ONLY_ACTIVE_ARCH": "YES" if mode == "Debug" else "NO"})
        settings_text = "{\n" + "".join("\t\t\t" + key + " = " + value + ";\n" for key, value in sorted(values.items())) + "\t\t}"
        ids.append(add("config:" + name + ":" + mode, "XCBuildConfiguration", buildSettings=settings_text, name=quote(mode)))
    return add("configlist:" + name, "XCConfigurationList", buildConfigurations=array(ids), defaultConfigurationIsVisible="0", defaultConfigurationName=quote("Release"))


def phase(key: str, isa: str, files: list[str], **fields: str) -> str:
    return add("phase:" + key, isa, buildActionMask="2147483647", files=array(files), runOnlyForDeploymentPostprocessing="0", **fields)


def write_xml(path: Path, root: ET.Element) -> None:
    ET.indent(root, space="   ")
    path.parent.mkdir(parents=True, exist_ok=True)
    ET.ElementTree(root).write(path, encoding="UTF-8", xml_declaration=True)


def scheme(target_id: str, widget_id: str, test_id: str, ui_test_id: str) -> None:
    root = ET.Element("Scheme", LastUpgradeVersion="1600", version="1.7")
    def buildable(parent: ET.Element, target: str, name: str, product: str) -> ET.Element:
        return ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary", BlueprintIdentifier=target, BuildableName=product, BlueprintName=name, ReferencedContainer="container:ShixuCalendar.xcodeproj")
    build = ET.SubElement(root, "BuildAction", parallelizeBuildables="YES", buildImplicitDependencies="YES")
    entries = ET.SubElement(build, "BuildActionEntries")
    app = ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning="YES", buildForProfiling="YES", buildForArchiving="YES", buildForAnalyzing="YES")
    buildable(app, target_id, "ShixuCalendar", "ShixuCalendar.app")
    tests = ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning="NO", buildForProfiling="NO", buildForArchiving="NO", buildForAnalyzing="YES")
    buildable(tests, test_id, "ShixuCalendarTests", "ShixuCalendarTests.xctest")
    ui_tests = ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning="NO", buildForProfiling="NO", buildForArchiving="NO", buildForAnalyzing="YES")
    buildable(ui_tests, ui_test_id, "ShixuCalendarUITests", "ShixuCalendarUITests.xctest")
    test = ET.SubElement(root, "TestAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB", selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", shouldUseLaunchSchemeArgsEnv="YES")
    testables = ET.SubElement(test, "Testables")
    testable = ET.SubElement(testables, "TestableReference", skipped="NO", parallelizable="NO")
    buildable(testable, test_id, "ShixuCalendarTests", "ShixuCalendarTests.xctest")
    ui_testable = ET.SubElement(testables, "TestableReference", skipped="NO", parallelizable="NO")
    buildable(ui_testable, ui_test_id, "ShixuCalendarUITests", "ShixuCalendarUITests.xctest")
    macro = ET.SubElement(test, "MacroExpansion"); buildable(macro, target_id, "ShixuCalendar", "ShixuCalendar.app")
    launch = ET.SubElement(root, "LaunchAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB", selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", launchStyle="0", useCustomWorkingDirectory="NO", ignoresPersistentStateOnLaunch="NO", debugDocumentVersioning="YES", debugServiceExtension="internal", allowLocationSimulation="YES")
    runnable = ET.SubElement(launch, "BuildableProductRunnable", runnableDebuggingMode="0"); buildable(runnable, target_id, "ShixuCalendar", "ShixuCalendar.app")
    profile = ET.SubElement(root, "ProfileAction", buildConfiguration="Release", shouldUseLaunchSchemeArgsEnv="YES", savedToolIdentifier="", useCustomWorkingDirectory="NO", debugDocumentVersioning="YES")
    runnable = ET.SubElement(profile, "BuildableProductRunnable", runnableDebuggingMode="0"); buildable(runnable, target_id, "ShixuCalendar", "ShixuCalendar.app")
    ET.SubElement(root, "AnalyzeAction", buildConfiguration="Debug")
    ET.SubElement(root, "ArchiveAction", buildConfiguration="Release", revealArchiveInOrganizer="YES")
    write_xml(PROJECT / "xcshareddata/xcschemes/ShixuCalendar.xcscheme", root)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sideload', action='store_true', help='Local-only app without CloudKit, App Groups or embedded extensions')
    args = parser.parse_args()
    OBJECTS.clear()
    app_info = 'Config/App-Info.plist'
    if args.sideload:
        info = plistlib.loads((ROOT / app_info).read_bytes())
        info['CKSharingSupported'] = False
        (ROOT / 'build').mkdir(exist_ok=True)
        app_info = 'build/Sideload-Info.plist'
        (ROOT / app_info).write_bytes(plistlib.dumps(info))
    app_files = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "ShixuCalendar").rglob("*.swift"))
    widget_files = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "ShixuWidgets").rglob("*.swift"))
    shared = [p for p in app_files if p.startswith("ShixuCalendar/Shared/")]
    widget_files += shared
    test_files = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "ShixuCalendarTests").rglob("*.swift"))
    ui_test_files = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "ShixuCalendarUITests").rglob("*.swift"))
    assert app_files and widget_files and test_files and ui_test_files, "Expected app, widget, unit test and UI test sources"
    all_source = sorted(set(app_files + widget_files + test_files + ui_test_files))
    refs = {p: reference(p, "sourcecode.swift") for p in all_source}
    resource_candidates = [("ShixuCalendar/Assets.xcassets", "folder.assetcatalog"), ("ShixuCalendar/Resources/Assets.xcassets", "folder.assetcatalog"), ("ShixuCalendar/PrivacyInfo.xcprivacy", "text.xml"), ("ShixuCalendar/Resources/PrivacyInfo.xcprivacy", "text.xml")]
    resource_candidates += [(p.relative_to(ROOT).as_posix(), "text.json" if p.suffix == ".json" else "text")
                            for p in sorted((ROOT / "ShixuCalendar/Resources/Holidays").glob("*")) if p.is_file()]
    resources = []
    for path, kind in resource_candidates:
        if (ROOT / path).exists():
            refs[path] = reference(path, kind); resources.append(path)
    for path in sorted((ROOT / "Config").glob("*")):
        if path.is_file():
            relative = path.relative_to(ROOT).as_posix()
            refs[relative] = reference(relative, "text.plist.entitlements" if path.suffix == ".entitlements" else "text.plist.xml")
    products = {}
    for name, extension, kind in [("ShixuCalendar", "app", "wrapper.application"), ("ShixuWidgets", "appex", "wrapper.app-extension"), ("ShixuCalendarTests", "xctest", "wrapper.cfbundle"), ("ShixuCalendarUITests", "xctest", "wrapper.cfbundle")]:
        products[name] = add("product:" + name, "PBXFileReference", explicitFileType=kind, includeInIndex="0", path=quote(name + "." + extension), sourceTree=quote("BUILT_PRODUCTS_DIR"))
    groups = []
    for prefix, label in [("ShixuCalendar/", "ShixuCalendar"), ("ShixuWidgets/", "ShixuWidgets"), ("ShixuCalendarTests/", "ShixuCalendarTests"), ("ShixuCalendarUITests/", "ShixuCalendarUITests"), ("Config/", "Config")]:
        children = [ref for path, ref in sorted(refs.items()) if path.startswith(prefix)]
        groups.append(add("group:" + label, "PBXGroup", children=array(children), name=quote(label), sourceTree=quote("<group>")))
    product_group = add("group:products", "PBXGroup", children=array(list(products.values())), name=quote("Products"), sourceTree=quote("<group>"))
    main_group = add("group:main", "PBXGroup", children=array(groups + [product_group]), sourceTree=quote("<group>"))
    app_sources = phase("app:sources", "PBXSourcesBuildPhase", [build_file("app", p, refs[p]) for p in app_files])
    widget_sources = phase("widget:sources", "PBXSourcesBuildPhase", [build_file("widget", p, refs[p]) for p in widget_files])
    test_sources = phase("tests:sources", "PBXSourcesBuildPhase", [build_file("tests", p, refs[p]) for p in test_files])
    ui_test_sources = phase("uitests:sources", "PBXSourcesBuildPhase", [build_file("uitests", p, refs[p]) for p in ui_test_files])
    app_resources = phase("app:resources", "PBXResourcesBuildPhase", [build_file("app:resource", p, refs[p]) for p in resources])
    widget_resources = phase("widget:resources", "PBXResourcesBuildPhase", [])
    test_resources = phase("tests:resources", "PBXResourcesBuildPhase", [])
    ui_test_resources = phase("uitests:resources", "PBXResourcesBuildPhase", [])
    frameworks = {name: phase(name + ":frameworks", "PBXFrameworksBuildPhase", []) for name in ("app", "widget", "tests", "uitests")}
    embedded = build_file("app:embed", "ShixuWidgets.appex", products["ShixuWidgets"], "{ATTRIBUTES = (CodeSignOnCopy, RemoveHeadersOnCopy, ); }")
    embed_phase = phase("app:embed", "PBXCopyFilesBuildPhase", [embedded], dstPath=quote(""), dstSubfolderSpec="13", name=quote("Embed App Extensions"))
    common = {"CODE_SIGN_STYLE": quote("Automatic"), "DEVELOPMENT_TEAM": quote(""), "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "1.0.2", "SWIFT_VERSION": "5.0", "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SDKROOT": quote("iphoneos"), "SUPPORTED_PLATFORMS": quote("iphoneos iphonesimulator"), "TARGETED_DEVICE_FAMILY": quote("1,2"), "SUPPORTS_MACCATALYST": "NO", "SWIFT_EMIT_LOC_STRINGS": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES"}
    project_settings = {"ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES", "GCC_C_LANGUAGE_STANDARD": quote("gnu17"), "ENABLE_STRICT_OBJC_MSGSEND": "YES", "SWIFT_STRICT_CONCURRENCY": quote("targeted"), "CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER": "YES", "VALIDATE_PRODUCT": "YES", "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SDKROOT": quote("iphoneos")}
    project_config = config_list("project", project_settings)
    sideload_settings = {"SWIFT_ACTIVE_COMPILATION_CONDITIONS": quote("$(inherited) SHIXU_SIDELOAD")} if args.sideload else {}
    app_config = config_list("app", {**common, **sideload_settings, "PRODUCT_BUNDLE_IDENTIFIER": quote("com.shixu.calendar"), "PRODUCT_NAME": quote("$(TARGET_NAME)"), "INFOPLIST_FILE": quote(app_info), "GENERATE_INFOPLIST_FILE": "NO", "CODE_SIGN_ENTITLEMENTS": quote("Config/Sideload.entitlements" if args.sideload else "Config/ShixuCalendar.entitlements"), "ASSETCATALOG_COMPILER_APPICON_NAME": quote("AppIcon"), "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": quote("AccentColor"), "LD_RUNPATH_SEARCH_PATHS": quote("$(inherited) @executable_path/Frameworks")})
    widget_config = config_list("widget", {**common, "PRODUCT_BUNDLE_IDENTIFIER": quote("com.shixu.calendar.widgets"), "PRODUCT_NAME": quote("$(TARGET_NAME)"), "INFOPLIST_FILE": quote("Config/Widget-Info.plist"), "GENERATE_INFOPLIST_FILE": "NO", "CODE_SIGN_ENTITLEMENTS": quote("Config/ShixuWidgets.entitlements"), "APPLICATION_EXTENSION_API_ONLY": "YES", "SKIP_INSTALL": "YES", "LD_RUNPATH_SEARCH_PATHS": quote("$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks")})
    test_config = config_list("tests", {**common, "PRODUCT_BUNDLE_IDENTIFIER": quote("com.shixu.calendar.tests"), "PRODUCT_NAME": quote("$(TARGET_NAME)"), "GENERATE_INFOPLIST_FILE": "YES", "BUNDLE_LOADER": quote("$(TEST_HOST)"), "TEST_HOST": quote("$(BUILT_PRODUCTS_DIR)/ShixuCalendar.app/ShixuCalendar"), "LD_RUNPATH_SEARCH_PATHS": quote("$(inherited) @executable_path/Frameworks @loader_path/Frameworks")})
    ui_test_config = config_list("uitests", {**common, "PRODUCT_BUNDLE_IDENTIFIER": quote("com.shixu.calendar.uitests"), "PRODUCT_NAME": quote("$(TARGET_NAME)"), "GENERATE_INFOPLIST_FILE": "YES", "TEST_TARGET_NAME": quote("ShixuCalendar"), "LD_RUNPATH_SEARCH_PATHS": quote("$(inherited) @executable_path/Frameworks @loader_path/Frameworks")})
    project_id = ident("project"); app_id = ident("target:app"); widget_id = ident("target:widget"); test_id = ident("target:tests"); ui_test_id = ident("target:uitests")
    widget_proxy = add("proxy:widget", "PBXContainerItemProxy", containerPortal=project_id, proxyType="1", remoteGlobalIDString=widget_id, remoteInfo=quote("ShixuWidgets"))
    test_proxy = add("proxy:app", "PBXContainerItemProxy", containerPortal=project_id, proxyType="1", remoteGlobalIDString=app_id, remoteInfo=quote("ShixuCalendar"))
    widget_dependency = add("dependency:widget", "PBXTargetDependency", target=widget_id, targetProxy=widget_proxy)
    test_dependency = add("dependency:app", "PBXTargetDependency", target=app_id, targetProxy=test_proxy)
    app_phases = [app_sources, frameworks["app"], app_resources] + ([] if args.sideload else [embed_phase])
    app_dependencies = [] if args.sideload else [widget_dependency]
    for name, key, config, phases, dependencies, product_type in [("ShixuCalendar", "app", app_config, app_phases, app_dependencies, "com.apple.product-type.application"), ("ShixuWidgets", "widget", widget_config, [widget_sources, frameworks["widget"], widget_resources], [], "com.apple.product-type.app-extension"), ("ShixuCalendarTests", "tests", test_config, [test_sources, frameworks["tests"], test_resources], [test_dependency], "com.apple.product-type.bundle.unit-test"), ("ShixuCalendarUITests", "uitests", ui_test_config, [ui_test_sources, frameworks["uitests"], ui_test_resources], [test_dependency], "com.apple.product-type.bundle.ui-testing")]:
        add("target:" + key, "PBXNativeTarget", buildConfigurationList=config, buildPhases=array(phases), buildRules=array([]), dependencies=array(dependencies), name=quote(name), productName=quote(name), productReference=products[name], productType=quote(product_type))
    target_attributes = "{" + app_id + " = {CreatedOnToolsVersion = 16.0; SystemCapabilities = {com.apple.ApplicationGroups.iOS = {enabled = 1; }; com.apple.iCloud = {enabled = 1; }; }; }; " + widget_id + " = {CreatedOnToolsVersion = 16.0; SystemCapabilities = {com.apple.ApplicationGroups.iOS = {enabled = 1; }; }; }; " + test_id + " = {CreatedOnToolsVersion = 16.0; TestTargetID = " + app_id + "; }; }"
    if args.sideload:
        target_attributes = "{" + app_id + " = {CreatedOnToolsVersion = 16.0; }; " + widget_id + " = {CreatedOnToolsVersion = 16.0; }; " + test_id + " = {CreatedOnToolsVersion = 16.0; TestTargetID = " + app_id + "; }; }"
    target_attributes = target_attributes[:-1] + ui_test_id + " = {CreatedOnToolsVersion = 16.0; TestTargetID = " + app_id + "; }; }"
    add("project", "PBXProject", attributes="{BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 1600; TargetAttributes = " + target_attributes + "; }", buildConfigurationList=project_config, compatibilityVersion=quote("Xcode 14.0"), developmentRegion=quote("zh-Hans"), hasScannedForEncodings="0", knownRegions=array([quote("zh-Hans"), quote("en"), quote("Base")]), mainGroup=main_group, productRefGroup=product_group, projectDirPath=quote(""), projectRoot=quote(""), targets=array([app_id, widget_id, test_id, ui_test_id]))
    content = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 56;\n\tobjects = {\n" + "".join("\t" + key + " = " + body + ";\n" for key, body in sorted(OBJECTS.items())) + "\t};\n\trootObject = " + project_id + ";\n}\n"
    # Every object reference must resolve, including dependency/target forward refs.
    mentioned = set(re.findall(r"\b[A-F0-9]{24}\b", content))
    assert mentioned == set(OBJECTS), "Unresolved object references: " + str(mentioned - set(OBJECTS))
    PROJECT.mkdir(parents=True, exist_ok=True)
    (PROJECT / "project.pbxproj").write_text(content, encoding="utf-8", newline="\n")
    workspace = ET.Element("Workspace", version="1.0"); ET.SubElement(workspace, "FileRef", location="self:")
    write_xml(PROJECT / "project.xcworkspace/contents.xcworkspacedata", workspace)
    scheme(app_id, widget_id, test_id, ui_test_id)
    print(f"Generated {PROJECT.name}: {len(app_files)} app, {len(widget_files)} widget, {len(test_files)} unit test / {len(ui_test_files)} UI test source files; {len(OBJECTS)} verified objects.")
    if args.sideload:
        print('Sideload variant: local storage, empty app entitlements, no Widget dependency or embedding.')
    if not resources:
        print("Resources not present yet; rerun after creating Assets.xcassets and PrivacyInfo.xcprivacy.")


if __name__ == "__main__":
    main()

