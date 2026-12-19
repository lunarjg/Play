"""Regenerate a dependency-free Xcode project from the checked-in source files."""
from pathlib import Path
import hashlib, json, os
from xml.etree import ElementTree as ET

root = Path(__file__).resolve().parents[1]
os.chdir(root)
objects = {}
def obj(key, isa, **fields):
    uid = hashlib.sha1(key.encode()).hexdigest().upper()[:24]
    objects[uid] = dict(isa=isa, **fields)
    return uid

def configurations(key, settings):
    configs = [obj(key+mode,"XCBuildConfiguration",name=mode,buildSettings=dict(settings,SWIFT_OPTIMIZATION_LEVEL="-Onone" if mode=="Debug" else "-O")) for mode in ("Debug","Release")]
    return obj(key+"configs","XCConfigurationList",buildConfigurations=configs,defaultConfigurationIsVisible="0",defaultConfigurationName="Release")

sources = sorted(str(p) for p in Path("Sources").rglob("*.swift"))
test_files = sorted(str(p) for p in Path("Tests").glob("*.swift"))
files = {}
bundled = ["Resources/Planner.icns","Resources/catalog.json"]
widget_sources = sorted(str(p) for p in Path("Widget").glob("*.swift"))
widget_files = widget_sources + ["Widget/Info.plist", "Widget/Widget.entitlements"]
for path in sources+test_files+widget_files+["Resources/Info.plist","Resources/Planner.entitlements"]+bundled:
    typ = "sourcecode.swift" if path.endswith(".swift") else ("image.icns" if path.endswith(".icns") else ("text.json" if path.endswith(".json") else "text.plist.xml"))
    if Path(path).exists():
        files[path] = obj(path,"PBXFileReference",lastKnownFileType=typ,path=path,sourceTree="<group>")

products, targets = [], []
proj_config = configurations("project",dict(MACOSX_DEPLOYMENT_TARGET="14.0",SDKROOT="macosx",SWIFT_VERSION="5.0",CLANG_ENABLE_MODULES="YES",SWIFT_TREAT_WARNINGS_AS_ERRORS="YES"))
for name, paths, is_app in [("WinterPlanner",sources,True),("CoreChecks",[p for p in sources if "/Core/" in p]+test_files,False)]:
    if not paths or (not is_app and not test_files):
        continue
    product = "Winter Planner.app" if is_app else name
    product_id = obj(product,"PBXFileReference",explicitFileType="wrapper.application" if is_app else "compiled.mach-o.executable",includeInIndex="0",path=product,sourceTree="BUILT_PRODUCTS_DIR")
    products.append(product_id)
    builds = [obj(name+p,"PBXBuildFile",fileRef=files[p]) for p in paths]
    phases = [obj(name+"sources","PBXSourcesBuildPhase",buildActionMask="2147483647",files=builds,runOnlyForDeploymentPostprocessing="0")]
    settings = dict(PRODUCT_NAME="Winter Planner" if is_app else name,CODE_SIGN_IDENTITY="-",CODE_SIGN_STYLE="Manual")
    if is_app:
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
# Embed a separately signed WidgetKit extension in Contents/PlugIns.
widget = "WinterPlannerWidget"
extension = obj(widget+"product", "PBXFileReference", explicitFileType="wrapper.app-extension",
                includeInIndex="0", path=widget+".appex", sourceTree="BUILT_PRODUCTS_DIR")
products.append(extension)
widget_build = [obj(widget+p, "PBXBuildFile", fileRef=files[p]) for p in widget_sources + ["Sources/Core/WidgetAgenda.swift", "Sources/Core/PlannerMonth.swift"]]
widget_phase = obj(widget+"sources", "PBXSourcesBuildPhase", buildActionMask="2147483647",
                   files=widget_build, runOnlyForDeploymentPostprocessing="0")
widget_settings = dict(PRODUCT_NAME=widget, PRODUCT_BUNDLE_IDENTIFIER="io.github.lunarjg.WinterPlanner.Widget",
                       INFOPLIST_FILE="Widget/Info.plist", CODE_SIGN_ENTITLEMENTS="Widget/Widget.entitlements",
                       CODE_SIGN_IDENTITY="-", CODE_SIGN_STYLE="Manual", ENABLE_APP_SANDBOX="YES",
                       APPLICATION_EXTENSION_API_ONLY="YES", SKIP_INSTALL="YES", ENABLE_HARDENED_RUNTIME="YES")
widget_target = obj(widget+"target", "PBXNativeTarget", name=widget, productName=widget,
                    productReference=extension, productType="com.apple.product-type.app-extension",
                    buildConfigurationList=configurations(widget, widget_settings),
                    buildPhases=[widget_phase], buildRules=[], dependencies=[])
targets.append(widget_target)
embedded = obj("embeddedWidget", "PBXBuildFile", fileRef=extension,
               settings=dict(ATTRIBUTES=["RemoveHeadersOnCopy"]))
copy_phase = obj("embedExtensions", "PBXCopyFilesBuildPhase", buildActionMask="2147483647",
                 name="Embed App Extensions", dstPath="", dstSubfolderSpec="13",
                 files=[embedded], runOnlyForDeploymentPostprocessing="0")
host = objects[targets[0]]
host["buildPhases"].append(copy_phase)
host["dependencies"].append(obj("widgetDependency", "PBXTargetDependency", target=widget_target))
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
