#!/usr/bin/env python3
"""Writes StudioLab.xcodeproj. Every source file under StudioLab is added by itself."""
from pathlib import Path
R = Path(__file__).resolve().parent.parent
n = iter(range(1, 999)); uid = lambda: f'5AB0000000000000{next(n):08X}'
kinds = {'.swift': 'sourcecode.swift', '.cpp': 'sourcecode.cpp.cpp', '.hpp': 'sourcecode.cpp.h', '.h': 'sourcecode.c.h', '.json': 'text.json', '.xcassets': 'folder.assetcatalog'}
objs, groups, src, res = [], [], [], []
for g in ['App', 'Views', 'Engine', 'Resources']:
    kids = []
    for p in sorted((R / 'StudioLab' / g).iterdir()):
        if p.suffix not in kinds: continue
        f = uid(); kids.append((f, p.name)); objs.append(f'\t\t{f} /* {p.name} */ = {{isa = PBXFileReference; lastKnownFileType = {kinds[p.suffix]}; path = "{p.name}"; sourceTree = "<group>"; }};')
        if p.suffix in ('.swift', '.cpp', '.json', '.xcassets'):
            b = uid(); (src if p.suffix in ('.swift', '.cpp') else res).append((b, p.name)); objs.append(f'\t\t{b} /* {p.name} */ = {{isa = PBXBuildFile; fileRef = {f}; }};')
    gid = uid(); groups.append((gid, g)); objs.append(f'\t\t{gid} /* {g} */ = {{isa = PBXGroup; children = (' + ' '.join(f'{i} /* {t} */,' for i, t in kids) + f'); path = {g}; sourceTree = "<group>"; }};')
P, T, APP, MAIN, GRP, PRD, SRC, RES, FRW, CLP, CLT, PD, PR, TD, TR = (uid() for _ in range(15))
common = 'CLANG_ENABLE_MODULES = YES; CLANG_CXX_LANGUAGE_STANDARD = "gnu++17"; CLANG_CXX_LIBRARY = "libc++"; SWIFT_VERSION = 5.0; IPHONEOS_DEPLOYMENT_TARGET = 17.0; SDKROOT = iphoneos; TARGETED_DEVICE_FAMILY = "1"; ALWAYS_SEARCH_USER_PATHS = NO; ENABLE_USER_SCRIPT_SANDBOXING = YES; SWIFT_EMIT_LOC_STRINGS = NO; GCC_WARN_INHIBIT_ALL_WARNINGS = YES;'
target = 'PRODUCT_NAME = STUDIOLAB; PRODUCT_MODULE_NAME = StudioLab; PRODUCT_BUNDLE_IDENTIFIER = app.studiolab.studio; MARKETING_VERSION = 1.0; CURRENT_PROJECT_VERSION = 1; ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; GENERATE_INFOPLIST_FILE = YES; INFOPLIST_FILE = "StudioLab-Info.plist"; SWIFT_OBJC_BRIDGING_HEADER = "StudioLab/App/StudioLab-Bridging.h"; CODE_SIGN_STYLE = Automatic; LD_RUNPATH_SEARCH_PATHS = "$(inherited) @executable_path/Frameworks"; INFOPLIST_KEY_CFBundleDisplayName = STUDIOLAB; INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES; INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"; INFOPLIST_KEY_UIUserInterfaceStyle = Dark; INFOPLIST_KEY_NSMicrophoneUsageDescription = "STUDIOLAB records your voice and instruments into your project. Recordings stay on this iPhone."; INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.music"; INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO; ENABLE_PREVIEWS = NO; SWIFT_STRICT_CONCURRENCY = minimal;'
q = lambda l: ''.join(f'{i} /* {t} */, ' for i, t in l); nl = '\n'
out = f'''// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{}};
	objectVersion = 77;
	objects = {{
{nl.join(objs)}
		{APP} /* STUDIOLAB.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = STUDIOLAB.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{MAIN} = {{isa = PBXGroup; children = ({GRP}, {PRD}); sourceTree = "<group>"; }};
		{GRP} /* StudioLab */ = {{isa = PBXGroup; children = ({q(groups)}); path = StudioLab; sourceTree = "<group>"; }};
		{PRD} /* Products */ = {{isa = PBXGroup; children = ({APP}); name = Products; sourceTree = "<group>"; }};
		{SRC} = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({q(src)}); runOnlyForDeploymentPostprocessing = 0; }};
		{RES} = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({q(res)}); runOnlyForDeploymentPostprocessing = 0; }};
		{FRW} = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};
		{T} /* StudioLab */ = {{isa = PBXNativeTarget; buildConfigurationList = {CLT}; buildPhases = ({SRC}, {FRW}, {RES}); buildRules = (); dependencies = (); name = StudioLab; productName = StudioLab; productReference = {APP}; productType = "com.apple.product-type.application"; }};
		{P} = {{isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 2600; }}; buildConfigurationList = {CLP}; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base); mainGroup = {MAIN}; productRefGroup = {PRD}; projectDirPath = ""; projectRoot = ""; targets = ({T}); }};
		{PD} = {{isa = XCBuildConfiguration; buildSettings = {{{common} ONLY_ACTIVE_ARCH = YES; GCC_OPTIMIZATION_LEVEL = 2; SWIFT_OPTIMIZATION_LEVEL = "-Onone"; SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG; ENABLE_TESTABILITY = YES; }}; name = Debug; }};
		{PR} = {{isa = XCBuildConfiguration; buildSettings = {{{common} GCC_OPTIMIZATION_LEVEL = 3; SWIFT_OPTIMIZATION_LEVEL = "-O"; SWIFT_COMPILATION_MODE = wholemodule; VALIDATE_PRODUCT = YES; }}; name = Release; }};
		{TD} = {{isa = XCBuildConfiguration; buildSettings = {{{target}}}; name = Debug; }};
		{TR} = {{isa = XCBuildConfiguration; buildSettings = {{{target}}}; name = Release; }};
		{CLP} = {{isa = XCConfigurationList; buildConfigurations = ({PD}, {PR}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};
		{CLT} = {{isa = XCConfigurationList; buildConfigurations = ({TD}, {TR}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};
	}};
	rootObject = {P};
}}
'''
(R / 'StudioLab.xcodeproj').mkdir(exist_ok=True); (R / 'StudioLab.xcodeproj/project.pbxproj').write_text(out); print('wrote project:', len(src), 'sources,', len(res), 'resources')
