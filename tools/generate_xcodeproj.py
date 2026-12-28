#!/usr/bin/env python3
"""在 Windows 上确定性生成 VivoPods.xcodeproj/project.pbxproj。

新增 Swift 文件后，把它加入 APP_SOURCES 或 KIT_SOURCES 并重跑本脚本即可。
运行：python tools/generate_xcodeproj.py
"""

from __future__ import annotations

import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
XCODEPROJ = ROOT / "VivoPodsApp" / "VivoPods.xcodeproj"

APP_SOURCES = ["VivoPodsApp.swift", "BLECentralManager.swift", "ContentView.swift", "BatteryPopupView.swift"]
KIT_SOURCES = ["VivoProtocol.swift"]


def oid(key: str) -> str:
    return "AA" + hashlib.md5(key.encode("utf-8")).hexdigest()[:22].upper()


def q(value: str) -> str:
    return '"' + value.replace('"', '\\"') + '"'


def file_ref(name: str, group: str, path: str | None = None) -> str:
    ident = oid(f"fileref:{group}:{name}")
    path_part = f"path = {q(path or name)}; " if (path or name) else ""
    return f"\t\t{ident} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; {path_part}sourceTree = \"<group>\"; }};"


def build_file(source_id: str, name: str) -> tuple[str, str]:
    ident = oid(f"buildfile:{name}")
    return ident, f"\t\t{ident} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {source_id} /* {name} */; }};"


def main() -> None:
    XCODEPROJ.mkdir(parents=True, exist_ok=True)

    project_id = oid("project")
    root_group = oid("group:root")
    app_group = oid("group:app")
    kit_group = oid("group:kit")
    products_group = oid("group:products")
    target_id = oid("target:vivopods")
    app_product_id = oid("product:vivopods.app")
    sources_phase = oid("phase:sources")
    frameworks_phase = oid("phase:frameworks")
    resources_phase = oid("phase:resources")
    project_cfg_list = oid("cfglist:project")
    target_cfg_list = oid("cfglist:target")
    proj_debug = oid("cfg:project:debug")
    proj_release = oid("cfg:project:release")
    target_debug = oid("cfg:target:debug")
    target_release = oid("cfg:target:release")

    # Kit 组的 path 已经是 ../Sources/VivoPodsKit（相对 VivoPodsApp 目录），
    # 组内文件引用只需写文件名，否则会拼出 Sources/Sources/... 双重路径。
    all_sources = [(name, "VivoPods", name) for name in APP_SOURCES] + [
        (name, "VivoPodsKit", name) for name in KIT_SOURCES
    ]
    refs = {}
    for name, group, path in all_sources:
        refs[name] = oid(f"fileref:{group}:{name}")
    plist_id = oid("fileref:VivoPods:Info.plist")

    file_refs = [
        file_ref(name, group, path) for name, group, path in all_sources
    ] + [
        f"\t\t{plist_id} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};",
        f"\t\t{app_product_id} /* VivoPods.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = VivoPods.app; sourceTree = BUILT_PRODUCTS_DIR; }};",
    ]

    build_files = []
    build_file_ids = []
    for name, _, _ in all_sources:
        bid, line = build_file(refs[name], name)
        build_files.append(line)
        build_file_ids.append(bid)

    app_group_children = ", ".join(
        f"{refs[name]} /* {name} */" for name in APP_SOURCES
    ) + f", {plist_id} /* Info.plist */"
    kit_group_children = ", ".join(
        f"{refs[name]} /* {name} */" for name in KIT_SOURCES
    )

    common_project_settings = (
        "ALWAYS_SEARCH_USER_PATHS = NO; "
        "CLANG_ENABLE_MODULES = YES; "
        "CLANG_ENABLE_OBJC_ARC = YES; "
        "CLANG_ENABLE_OBJC_WEAK = YES; "
        "COPY_PHASE_STRIP = NO; "
        "ENABLE_STRICT_OBJC_MSGSEND = YES; "
        "GCC_NO_COMMON_BLOCKS = YES; "
        "GCC_WARN_UNDECLARED_SELECTOR = YES; "
        "IPHONEOS_DEPLOYMENT_TARGET = 16.0; "
        "SDKROOT = iphoneos; "
        "SWIFT_VERSION = 5.0; "
        "VALIDATE_PRODUCT = YES;"
    )

    def target_settings(debug: bool) -> str:
        return (
            "CODE_SIGN_STYLE = Automatic; "
            "CURRENT_PROJECT_VERSION = 1; "
            "DEVELOPMENT_TEAM = \"\"; "
            "ENABLE_PREVIEWS = YES; "
            "GENERATE_INFOPLIST_FILE = NO; "
            "INFOPLIST_FILE = VivoPods/Info.plist; "
            "IPHONEOS_DEPLOYMENT_TARGET = 16.0; "
            "MARKETING_VERSION = 0.1.0; "
            "PRODUCT_BUNDLE_IDENTIFIER = com.vivopods.ios; "
            "PRODUCT_NAME = \"$(TARGET_NAME)\"; "
            "SDKROOT = iphoneos; "
            "SUPPORTED_PLATFORMS = \"iphoneos iphonesimulator\"; "
            "SWIFT_EMIT_LOC_STRINGS = YES; "
            "SWIFT_OPTIMIZATION_LEVEL = " + ('"-Onone"; ' if debug else '"-O"; ') +
            "TARGETED_DEVICE_FAMILY = \"1,2\";"
        )

    content = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files)}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
{chr(10).join(file_refs)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{frameworks_phase} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{root_group} = {{
			isa = PBXGroup;
			children = (
				{app_group} /* VivoPods */,
				{kit_group} /* VivoPodsKit */,
				{products_group} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{app_group} /* VivoPods */ = {{
			isa = PBXGroup;
			children = (
				{app_group_children}
			);
			path = VivoPods;
			sourceTree = "<group>";
		}};
		{kit_group} /* VivoPodsKit */ = {{
			isa = PBXGroup;
			children = (
				{kit_group_children}
			);
			path = ../Sources/VivoPodsKit;
			sourceTree = "<group>";
		}};
		{products_group} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{app_product_id} /* VivoPods.app */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{target_id} /* VivoPods */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {target_cfg_list} /* Build configuration list for PBXNativeTarget "VivoPods" */;
			buildPhases = (
				{sources_phase} /* Sources */,
				{frameworks_phase} /* Frameworks */,
				{resources_phase} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = VivoPods;
			productName = VivoPods;
			productReference = {app_product_id} /* VivoPods.app */;
			productType = "com.apple.product-type.application";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{project_id} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
				TargetAttributes = {{
					{target_id} = {{
						CreatedOnToolsVersion = 16.0;
					}};
				}};
			}};
			buildConfigurationList = {project_cfg_list} /* Build configuration list for PBXProject "VivoPods" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = {root_group};
			productRefGroup = {products_group} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{target_id} /* VivoPods */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{resources_phase} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{sources_phase} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{', '.join(f'{bid} /* {name} in Sources */' for bid, (name, _, _) in zip(build_file_ids, all_sources))}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		{proj_debug} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				{common_project_settings}
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				GCC_PREPROCESSOR_DEFINITIONS = ("DEBUG=1", "$(inherited)");
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
			}};
			name = Debug;
		}};
		{proj_release} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				{common_project_settings}
				SWIFT_OPTIMIZATION_LEVEL = "-O";
				MTL_ENABLE_DEBUG_INFO = NO;
			}};
			name = Release;
		}};
		{target_debug} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				{target_settings(True)}
			}};
			name = Debug;
		}};
		{target_release} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				{target_settings(False)}
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{project_cfg_list} /* Build configuration list for PBXProject "VivoPods" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{proj_debug} /* Debug */,
				{proj_release} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{target_cfg_list} /* Build configuration list for PBXNativeTarget "VivoPods" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{target_debug} /* Debug */,
				{target_release} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {project_id} /* Project object */;
}}
"""
    out = XCODEPROJ / "project.pbxproj"
    out.write_text(content, encoding="utf-8", newline="\n")
    print(f"Generated {out} ({len(content)} bytes)")

    scheme_dir = XCODEPROJ / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)
    ref = (
        f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target_id}" '
        f'BuildableName="VivoPods.app" BlueprintName="VivoPods" '
        f'ReferencedContainer="container:VivoPods.xcodeproj"/>'
    )
    scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">
            {ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"/>
   <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {ref}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
      <BuildableProductRunnable runnableDebuggingMode="0">
         {ref}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration="Debug"/>
   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
"""
    scheme_out = scheme_dir / "VivoPods.xcscheme"
    scheme_out.write_text(scheme, encoding="utf-8", newline="\n")
    print(f"Generated {scheme_out}")


if __name__ == "__main__":
    main()
