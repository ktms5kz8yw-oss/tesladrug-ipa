#!/usr/bin/env python3
"""
生成 TeslaDrug.xcodeproj。UUID 从路径 md5 推出，同一份源码每次生成结果一致。
用法：python3 tools/gen_project.py
"""

import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_DIR = "TeslaDrug"
PROJECT_NAME = "TeslaDrug"
BUNDLE_ID = "com.tesladrug.app"
DEPLOYMENT_TARGET = "17.0"
SWIFT_VERSION = "5.0"

SOURCES = [
    "TeslaDrugApp.swift",
    "Theme.swift",
    "Engine/Payload.swift",
    "Engine/MockServer.swift",
    "Engine/DNSSink.swift",
    "Engine/NetInfo.swift",
    "Engine/EngineController.swift",
    "Engine/BackgroundKeeper.swift",
    "Remote/RemoteState.swift",
    "Remote/RemoteModel.swift",
    "Views/RootView.swift",
    "Views/EngineView.swift",
    "Views/HitsView.swift",
    "Views/PayloadView.swift",
    "Views/RemoteView.swift",
]

RESOURCES = ["Assets.xcassets"]
GROUP_ORDER = ["Engine", "Remote", "Views"]


def uid(seed: str) -> str:
    return hashlib.md5(seed.encode("utf-8")).hexdigest()[:24].upper()


def check_files():
    missing = [r for r in SOURCES + RESOURCES + ["Info.plist"]
               if not os.path.exists(os.path.join(ROOT, APP_DIR, r))]
    if missing:
        print("缺少文件：", missing, file=sys.stderr)
        sys.exit(1)


def build():
    check_files()

    file_ref = {r: uid("fileref:" + r) for r in SOURCES + RESOURCES + ["Info.plist"]}
    build_file = {r: uid("buildfile:" + r) for r in SOURCES + RESOURCES}
    app_ref = uid("product:app")
    root_group = uid("group:root")
    products_group = uid("group:products")
    app_group = uid("group:app")
    subgroup = {n: uid("group:" + n) for n in GROUP_ORDER}
    frameworks_phase = uid("phase:frameworks")
    sources_phase = uid("phase:sources")
    resources_phase = uid("phase:resources")
    native_target = uid("target:app")
    project = uid("project")
    cl_project = uid("configlist:project")
    cl_target = uid("configlist:target")
    cfg_p_debug = uid("config:project:debug")
    cfg_p_release = uid("config:project:release")
    cfg_t_debug = uid("config:target:debug")
    cfg_t_release = uid("config:target:release")

    base = os.path.basename
    out = []
    w = out.append

    w("// !$*UTF8*$!")
    w("{")
    w("\tarchiveVersion = 1;")
    w("\tclasses = {")
    w("\t};")
    w("\tobjectVersion = 56;")
    w("\tobjects = {")
    w("")

    w("/* Begin PBXBuildFile section */")
    for r in SOURCES:
        w(f"\t\t{build_file[r]} /* {base(r)} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_ref[r]} /* {base(r)} */; }};")
    for r in RESOURCES:
        w(f"\t\t{build_file[r]} /* {base(r)} in Resources */ = {{isa = PBXBuildFile; fileRef = {file_ref[r]} /* {base(r)} */; }};")
    w("/* End PBXBuildFile section */")
    w("")

    w("/* Begin PBXFileReference section */")
    w(f"\t\t{app_ref} /* {PROJECT_NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {PROJECT_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
    for r in SOURCES:
        w(f"\t\t{file_ref[r]} /* {base(r)} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {base(r)}; sourceTree = \"<group>\"; }};")
    for r in RESOURCES:
        w(f"\t\t{file_ref[r]} /* {base(r)} */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = {base(r)}; sourceTree = \"<group>\"; }};")
    w(f"\t\t{file_ref['Info.plist']} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};")
    w("/* End PBXFileReference section */")
    w("")

    w("/* Begin PBXFrameworksBuildPhase section */")
    w(f"\t\t{frameworks_phase} /* Frameworks */ = {{")
    w("\t\t\tisa = PBXFrameworksBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXFrameworksBuildPhase section */")
    w("")

    w("/* Begin PBXGroup section */")
    w(f"\t\t{root_group} = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{app_group} /* {APP_DIR} */,")
    w(f"\t\t\t\t{products_group} /* Products */,")
    w("\t\t\t);")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    w(f"\t\t{products_group} /* Products */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{app_ref} /* {PROJECT_NAME}.app */,")
    w("\t\t\t);")
    w("\t\t\tname = Products;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    top_files = [r for r in SOURCES if "/" not in r]
    w(f"\t\t{app_group} /* {APP_DIR} */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for r in top_files:
        w(f"\t\t\t\t{file_ref[r]} /* {base(r)} */,")
    for n in GROUP_ORDER:
        w(f"\t\t\t\t{subgroup[n]} /* {n} */,")
    for r in RESOURCES:
        w(f"\t\t\t\t{file_ref[r]} /* {base(r)} */,")
    w(f"\t\t\t\t{file_ref['Info.plist']} /* Info.plist */,")
    w("\t\t\t);")
    w(f"\t\t\tpath = {APP_DIR};")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")

    for n in GROUP_ORDER:
        members = [r for r in SOURCES if r.startswith(n + "/")]
        w(f"\t\t{subgroup[n]} /* {n} */ = {{")
        w("\t\t\tisa = PBXGroup;")
        w("\t\t\tchildren = (")
        for r in members:
            w(f"\t\t\t\t{file_ref[r]} /* {base(r)} */,")
        w("\t\t\t);")
        w(f"\t\t\tpath = {n};")
        w("\t\t\tsourceTree = \"<group>\";")
        w("\t\t};")
    w("/* End PBXGroup section */")
    w("")

    w("/* Begin PBXNativeTarget section */")
    w(f"\t\t{native_target} /* {PROJECT_NAME} */ = {{")
    w("\t\t\tisa = PBXNativeTarget;")
    w(f"\t\t\tbuildConfigurationList = {cl_target} /* Build configuration list for PBXNativeTarget \"{PROJECT_NAME}\" */;")
    w("\t\t\tbuildPhases = (")
    w(f"\t\t\t\t{sources_phase} /* Sources */,")
    w(f"\t\t\t\t{frameworks_phase} /* Frameworks */,")
    w(f"\t\t\t\t{resources_phase} /* Resources */,")
    w("\t\t\t);")
    w("\t\t\tbuildRules = (")
    w("\t\t\t);")
    w("\t\t\tdependencies = (")
    w("\t\t\t);")
    w(f"\t\t\tname = {PROJECT_NAME};")
    w(f"\t\t\tproductName = {PROJECT_NAME};")
    w(f"\t\t\tproductReference = {app_ref} /* {PROJECT_NAME}.app */;")
    w("\t\t\tproductType = \"com.apple.product-type.application\";")
    w("\t\t};")
    w("/* End PBXNativeTarget section */")
    w("")

    w("/* Begin PBXProject section */")
    w(f"\t\t{project} /* Project object */ = {{")
    w("\t\t\tisa = PBXProject;")
    w("\t\t\tattributes = {")
    w("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    w("\t\t\t\tLastSwiftUpdateCheck = 1600;")
    w("\t\t\t\tLastUpgradeCheck = 1600;")
    w("\t\t\t\tTargetAttributes = {")
    w(f"\t\t\t\t\t{native_target} = {{")
    w("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
    w("\t\t\t\t\t};")
    w("\t\t\t\t};")
    w("\t\t\t};")
    w(f"\t\t\tbuildConfigurationList = {cl_project} /* Build configuration list for PBXProject \"{PROJECT_NAME}\" */;")
    w("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    w("\t\t\tdevelopmentRegion = en;")
    w("\t\t\thasScannedForEncodings = 0;")
    w("\t\t\tknownRegions = (")
    w("\t\t\t\ten,")
    w("\t\t\t\tBase,")
    w("\t\t\t\t\"zh-Hans\",")
    w("\t\t\t);")
    w(f"\t\t\tmainGroup = {root_group};")
    w(f"\t\t\tproductRefGroup = {products_group} /* Products */;")
    w("\t\t\tprojectDirPath = \"\";")
    w("\t\t\tprojectRoot = \"\";")
    w("\t\t\ttargets = (")
    w(f"\t\t\t\t{native_target} /* {PROJECT_NAME} */,")
    w("\t\t\t);")
    w("\t\t};")
    w("/* End PBXProject section */")
    w("")

    w("/* Begin PBXResourcesBuildPhase section */")
    w(f"\t\t{resources_phase} /* Resources */ = {{")
    w("\t\t\tisa = PBXResourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for r in RESOURCES:
        w(f"\t\t\t\t{build_file[r]} /* {base(r)} in Resources */,")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXResourcesBuildPhase section */")
    w("")

    w("/* Begin PBXSourcesBuildPhase section */")
    w(f"\t\t{sources_phase} /* Sources */ = {{")
    w("\t\t\tisa = PBXSourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for r in SOURCES:
        w(f"\t\t\t\t{build_file[r]} /* {base(r)} in Sources */,")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXSourcesBuildPhase section */")
    w("")

    project_common = [
        ("ALWAYS_SEARCH_USER_PATHS", "NO"),
        ("CLANG_ANALYZER_NONNULL", "YES"),
        ("CLANG_ENABLE_MODULES", "YES"),
        ("CLANG_ENABLE_OBJC_ARC", "YES"),
        ("CLANG_WARN_BOOL_CONVERSION", "YES"),
        ("CLANG_WARN_CONSTANT_CONVERSION", "YES"),
        ("CLANG_WARN_EMPTY_BODY", "YES"),
        ("CLANG_WARN_ENUM_CONVERSION", "YES"),
        ("CLANG_WARN_INFINITE_RECURSION", "YES"),
        ("CLANG_WARN_INT_CONVERSION", "YES"),
        ("CLANG_WARN_UNREACHABLE_CODE", "YES"),
        ("COPY_PHASE_STRIP", "NO"),
        ("ENABLE_STRICT_OBJC_MSGSEND", "YES"),
        ("IPHONEOS_DEPLOYMENT_TARGET", DEPLOYMENT_TARGET),
        ("SDKROOT", "iphoneos"),
        ("SWIFT_VERSION", SWIFT_VERSION),
        ("SWIFT_EMIT_LOC_STRINGS", "YES"),
    ]

    target_common = [
        ("ASSETCATALOG_COMPILER_APPICON_NAME", "AppIcon"),
        ("ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME", "AccentColor"),
        ("CODE_SIGN_STYLE", "Automatic"),
        ("CURRENT_PROJECT_VERSION", "1"),
        ("ENABLE_PREVIEWS", "YES"),
        ("GENERATE_INFOPLIST_FILE", "NO"),
        ("INFOPLIST_FILE", f"{APP_DIR}/Info.plist"),
        ("INFOPLIST_KEY_UIApplicationSceneManifest_Generation", "NO"),
        ("LD_RUNPATH_SEARCH_PATHS", "(\n\t\t\t\t\t\"$(inherited)\",\n\t\t\t\t\t\"@executable_path/Frameworks\",\n\t\t\t\t)"),
        ("MARKETING_VERSION", "1.0.0"),
        ("PRODUCT_BUNDLE_IDENTIFIER", BUNDLE_ID),
        ("PRODUCT_NAME", "\"$(TARGET_NAME)\""),
        ("SWIFT_EMIT_LOC_STRINGS", "YES"),
        ("SWIFT_VERSION", SWIFT_VERSION),
        ("TARGETED_DEVICE_FAMILY", "\"1,2\""),
    ]

    def settings(write, pairs):
        write("\t\t\tbuildSettings = {")
        for k, v in pairs:
            write(f"\t\t\t\t{k} = {v};")
        write("\t\t\t};")

    w("/* Begin XCBuildConfiguration section */")

    w(f"\t\t{cfg_p_debug} /* Debug */ = {{")
    w("\t\t\tisa = XCBuildConfiguration;")
    settings(w, project_common + [
        ("DEBUG_INFORMATION_FORMAT", "dwarf"),
        ("ENABLE_TESTABILITY", "YES"),
        ("GCC_DYNAMIC_NO_PIC", "NO"),
        ("GCC_OPTIMIZATION_LEVEL", "0"),
        ("GCC_PREPROCESSOR_DEFINITIONS", "(\n\t\t\t\t\t\"DEBUG=1\",\n\t\t\t\t\t\"$(inherited)\",\n\t\t\t\t)"),
        ("MTL_ENABLE_DEBUG_INFO", "INCLUDE_SOURCE"),
        ("ONLY_ACTIVE_ARCH", "YES"),
        ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "\"DEBUG $(inherited)\""),
        ("SWIFT_OPTIMIZATION_LEVEL", "\"-Onone\""),
    ])
    w("\t\t\tname = Debug;")
    w("\t\t};")

    w(f"\t\t{cfg_p_release} /* Release */ = {{")
    w("\t\t\tisa = XCBuildConfiguration;")
    settings(w, project_common + [
        ("DEBUG_INFORMATION_FORMAT", "\"dwarf-with-dsym\""),
        ("ENABLE_NS_ASSERTIONS", "NO"),
        ("MTL_ENABLE_DEBUG_INFO", "NO"),
        ("SWIFT_COMPILATION_MODE", "wholemodule"),
        ("VALIDATE_PRODUCT", "YES"),
    ])
    w("\t\t\tname = Release;")
    w("\t\t};")

    w(f"\t\t{cfg_t_debug} /* Debug */ = {{")
    w("\t\t\tisa = XCBuildConfiguration;")
    settings(w, target_common)
    w("\t\t\tname = Debug;")
    w("\t\t};")

    w(f"\t\t{cfg_t_release} /* Release */ = {{")
    w("\t\t\tisa = XCBuildConfiguration;")
    settings(w, target_common)
    w("\t\t\tname = Release;")
    w("\t\t};")

    w("/* End XCBuildConfiguration section */")
    w("")

    w("/* Begin XCConfigurationList section */")
    w(f"\t\t{cl_project} /* Build configuration list for PBXProject \"{PROJECT_NAME}\" */ = {{")
    w("\t\t\tisa = XCConfigurationList;")
    w("\t\t\tbuildConfigurations = (")
    w(f"\t\t\t\t{cfg_p_debug} /* Debug */,")
    w(f"\t\t\t\t{cfg_p_release} /* Release */,")
    w("\t\t\t);")
    w("\t\t\tdefaultConfigurationIsVisible = 0;")
    w("\t\t\tdefaultConfigurationName = Release;")
    w("\t\t};")
    w(f"\t\t{cl_target} /* Build configuration list for PBXNativeTarget \"{PROJECT_NAME}\" */ = {{")
    w("\t\t\tisa = XCConfigurationList;")
    w("\t\t\tbuildConfigurations = (")
    w(f"\t\t\t\t{cfg_t_debug} /* Debug */,")
    w(f"\t\t\t\t{cfg_t_release} /* Release */,")
    w("\t\t\t);")
    w("\t\t\tdefaultConfigurationIsVisible = 0;")
    w("\t\t\tdefaultConfigurationName = Release;")
    w("\t\t};")
    w("/* End XCConfigurationList section */")
    w("")

    w("\t};")
    w(f"\trootObject = {project} /* Project object */;")
    w("}")

    content = "\n".join(out) + "\n"
    proj_dir = os.path.join(ROOT, f"{PROJECT_NAME}.xcodeproj")
    os.makedirs(proj_dir, exist_ok=True)
    path = os.path.join(proj_dir, "project.pbxproj")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)
    print(f"写入 {path} ({len(content)} 字节)")

    write_scheme(proj_dir, native_target)
    print(f"源文件 {len(SOURCES)} 个，资源 {len(RESOURCES)} 个")


def write_scheme(proj_dir, target_id):
    name = PROJECT_NAME
    d = os.path.join(proj_dir, "xcshareddata", "xcschemes")
    os.makedirs(d, exist_ok=True)
    container = f"container:{name}.xcodeproj"
    xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{target_id}"
               BuildableName = "{name}.app"
               BlueprintName = "{name}"
               ReferencedContainer = "{container}">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "{name}.app"
            BlueprintName = "{name}"
            ReferencedContainer = "{container}">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "{name}.app"
            BlueprintName = "{name}"
            ReferencedContainer = "{container}">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
    p = os.path.join(d, f"{name}.xcscheme")
    with open(p, "w", encoding="utf-8", newline="\n") as f:
        f.write(xml)
    print(f"写入 {p}")


if __name__ == "__main__":
    build()
