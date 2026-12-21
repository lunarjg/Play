"""Regenerate a dependency-free Xcode project from the checked-in source files."""
from pathlib import Path
import hashlib, json, os
from xml.etree import ElementTree as ET

root = Path(__file__).resolve().parents[1]
os.chdir(root)
objects = {}
def identifier(key):
    return hashlib.sha1(key.encode()).hexdigest().upper()[:24]

def obj(key, isa, **fields):
    uid = identifier(key)
    objects[uid] = dict(isa=isa, **fields)
    return uid

def configurations(key, settings):
    configs = [obj(key+mode,"XCBuildConfiguration",name=mode,buildSettings=dict(settings,SWIFT_OPTIMIZATION_LEVEL="-Onone" if mode=="Debug" else "-O")) for mode in ("Debug","Release")]
    return obj(key+"configs","XCConfigurationList",buildConfigurations=configs,defaultConfigurationIsVisible="0",defaultConfigurationName="Release")

sources = sorted(str(p) for p in Path("Sources").rglob("*.swift"))
test_files = sorted(str(p) for p in Path("Tests").glob("*.swift"))
files = {}
bundled = ["Resources/Planner.icns","Resources/catalog.json","Resources/PlannerUpdate.py"]
widget_sources = sorted(str(p) for p in Path("Widget").glob("*.swift"))
widget_files = widget_sources + ["Widget/Info.plist", "Widget/Widget.entitlements"]
probe_files = sorted(str(p) for p in Path("Probe").iterdir() if p.suffix in (".swift",".plist",".entitlements"))
for path in probe_files+sources+test_files+widget_files+["Resources/Info.plist","Resources/Planner.entitlements"]+bundled:
    typ = "text.script.python" if path.endswith(".py") else "sourcecode.swift" if path.endswith(".swift") else ("image.icns" if path.endswith(".icns") else ("text.json" if path.endswith(".json") else "text.plist.xml"))
    if Path(path).exists():
        files[path] = obj(path,"PBXFileReference",lastKnownFileType=typ,path=path,sourceTree="<group>")

products, targets = [], []
proj_config = configurations("project",dict(MACOSX_DEPLOYMENT_TARGET="14.0",SDKROOT="macosx",SWIFT_VERSION="5.0",CLANG_ENABLE_MODULES="YES",SWIFT_TREAT_WARNINGS_AS_ERRORS="YES"))
signing = dict(CODE_SIGN_STYLE="Automatic", CODE_SIGN_IDENTITY="Apple Development", ENABLE_HARDENED_RUNTIME="YES")
for name, paths, is_app in [("WinterPlannerProbe",["Probe/Host.swift"],True),("WinterPlanner",sources,True),("CoreChecks",[p for p in sources if "/Core/" in p]+test_files,False)]:
    if not paths or (not is_app and not test_files):
        continue
    probe = name == "WinterPlannerProbe"
    product = ("Winter Planner Test.app" if probe else "Winter Planner.app") if is_app else name
    product_id = obj(product,"PBXFileReference",explicitFileType="wrapper.application" if is_app else "compiled.mach-o.executable",includeInIndex="0",path=product,sourceTree="BUILT_PRODUCTS_DIR")
    products.append(product_id)
    builds = [obj(name+p,"PBXBuildFile",fileRef=files[p]) for p in paths]
    phases = [obj(name+"sources","PBXSourcesBuildPhase",buildActionMask="2147483647",files=builds,runOnlyForDeploymentPostprocessing="0")]
    settings = dict(PRODUCT_NAME=product[:-4], **signing) if is_app else dict(PRODUCT_NAME=name, CODE_SIGN_IDENTITY="-", CODE_SIGN_STYLE="Manual")
    if probe:
        settings.update(INFOPLIST_FILE="Probe/Host-Info.plist",PRODUCT_BUNDLE_IDENTIFIER="io.github.lunarjg.WinterPlannerProbe",ENABLE_APP_SANDBOX="YES",CODE_SIGN_ENTITLEMENTS="Probe/Sandbox.entitlements")
    elif is_app:
        settings.update(EXECUTABLE_NAME="WinterPlanner",INFOPLIST_FILE="Resources/Info.plist",PRODUCT_BUNDLE_IDENTIFIER="io.github.lunarjg.WinterPlanner",ENABLE_HARDENED_RUNTIME="YES",CODE_SIGN_ENTITLEMENTS="Resources/Planner.entitlements")
        # The icon keeps its original build-file key so existing identifiers stay stable.
        resources = [obj("bundleicon" if p.endswith(".icns") else "bundle"+p,"PBXBuildFile",fileRef=files[p]) for p in bundled if p in files]
        phases += [obj("resources","PBXResourcesBuildPhase",buildActionMask="2147483647",files=resources,runOnlyForDeploymentPostprocessing="0")]
    target = obj(name+"target","PBXNativeTarget",name=name,productName=name,productReference=product_id,productType="com.apple.product-type."+("application" if is_app else "tool"),buildConfigurationList=configurations(name,settings),buildPhases=phases,buildRules=[],dependencies=[])
    targets.append(target)
    scheme = ET.Element("Scheme",LastUpgradeVersion="1600",version="1.7")
    action = ET.SubElement(scheme,"BuildAction",parallelizeBuildables="YES",buildImplicitDependencies="YES")
    entry = ET.SubElement(ET.SubElement(action,"BuildActionEntries"),"BuildActionEntry",**{"buildFor"+k:"YES" for k in ["Testing","Running","Profiling","Archiving","Analyzing"]})
    def ref(parent):
        ET.SubElement(parent,"BuildableReference",BuildableIdentifier="primary",BlueprintIdentifier=target,BuildableName=product,BlueprintName=name,ReferencedContainer="container:WinterPlanner.xcodeproj")
    ref(entry)
    launch = ET.SubElement(scheme,"LaunchAction",buildConfiguration="Debug",selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB",launchStyle="0",useCustomWorkingDirectory="NO",ignoresPersistentStateOnLaunch="NO",debugDocumentVersioning="YES",allowLocationSimulation="NO")
    ref(ET.SubElement(launch,"BuildableProductRunnable",runnableDebuggingMode="0"))
    ET.SubElement(scheme,"ArchiveAction",buildConfiguration="Release",revealArchiveInOrganizer="YES")
    ET.indent(scheme)
    ET.ElementTree(scheme).write(f"WinterPlanner.xcodeproj/xcshareddata/xcschemes/{name}.xcscheme",encoding="UTF-8",xml_declaration=True)
# Build and embed each extension only in its own host.
for probe in (False, True):
    host_name = "WinterPlannerProbe" if probe else "WinterPlanner"
    widget = host_name + "Widget"
    extension = obj(widget+"product", "PBXFileReference", explicitFileType="wrapper.app-extension",
                    includeInIndex="0", path=widget+".appex", sourceTree="BUILT_PRODUCTS_DIR")
    products.append(extension)
    paths = ["Probe/Widget.swift"] if probe else widget_sources + ["Sources/Core/PlannerAccent.swift", "Sources/Core/WidgetAgenda.swift", "Sources/Core/PlannerMonth.swift"]
    builds = [obj(widget+p, "PBXBuildFile", fileRef=files[p]) for p in paths]
    phase = obj(widget+"sources", "PBXSourcesBuildPhase", buildActionMask="2147483647",
                files=builds, runOnlyForDeploymentPostprocessing="0")
    settings = dict(PRODUCT_NAME=widget, PRODUCT_BUNDLE_IDENTIFIER="io.github.lunarjg."+host_name+".Widget",
                    LD_RUNPATH_SEARCH_PATHS="$(inherited) @executable_path/../Frameworks @executable_path/../../../../Frameworks",
                    INFOPLIST_FILE="Probe/Widget-Info.plist" if probe else "Widget/Info.plist",
                    CODE_SIGN_ENTITLEMENTS="Probe/Sandbox.entitlements" if probe else "Widget/Widget.entitlements",
                    ENABLE_APP_SANDBOX="YES", APPLICATION_EXTENSION_API_ONLY="YES", SKIP_INSTALL="YES", **signing)
    target = obj(widget+"target", "PBXNativeTarget", name=widget, productName=widget,
                 productReference=extension, productType="com.apple.product-type.app-extension",
                 buildConfigurationList=configurations(widget, settings),
                 buildPhases=[phase], buildRules=[], dependencies=[])
    targets.append(target)
    embedded = obj(widget+"embedded", "PBXBuildFile", fileRef=extension,
                   settings=dict(ATTRIBUTES=["RemoveHeadersOnCopy"]))
    copy_phase = obj(widget+"embed", "PBXCopyFilesBuildPhase", buildActionMask="2147483647",
                     name="Embed App Extensions", dstPath="", dstSubfolderSpec="13",
                     files=[embedded], runOnlyForDeploymentPostprocessing="0")
    host = next(objects[t] for t in targets if objects[t]["name"] == host_name)
    host["buildPhases"].append(copy_phase)
    proxy = obj(widget+"proxy", "PBXContainerItemProxy", containerPortal=identifier("project"),
                proxyType="1", remoteGlobalIDString=target, remoteInfo=widget)
    host["dependencies"].append(obj(widget+"dependency", "PBXTargetDependency", target=target, targetProxy=proxy))
pg = obj("products","PBXGroup",children=products,name="Products",sourceTree="<group>")
group = obj("group","PBXGroup",children=list(files.values())+[pg],sourceTree="<group>")
project = obj("project","PBXProject",attributes={"LastSwiftUpdateCheck":"1600","LastUpgradeCheck":"1600"},buildConfigurationList=proj_config,compatibilityVersion="Xcode 14.0",developmentRegion="en",hasScannedForEncodings="0",knownRegions=["en","Base"],mainGroup=group,productRefGroup=pg,projectDirPath="",projectRoot="",targets=targets)
def serialize(v, depth=0):
    if isinstance(v, dict):
        return "{\n"+"".join("\t"*(depth+1)+json.dumps(k)+" = "+serialize(x,depth+1)+";\n" for k,x in v.items())+"\t"*depth+"}"
    if isinstance(v, list):
        return "("+", ".join(serialize(x,depth) for x in v)+")"
    return json.dumps(v)
Path("WinterPlanner.xcodeproj/project.pbxproj").write_text("// !$*UTF8*$!\n"+serialize(dict(archiveVersion="1",classes={},objectVersion="56",objects=objects,rootObject=project))+"\n")
