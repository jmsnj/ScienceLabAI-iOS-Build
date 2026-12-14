"""Run from the project root. Pass --remote to recheck official downloads."""
from pathlib import Path
import json, re, hashlib, sys, plistlib, subprocess, concurrent.futures, xml.etree.ElementTree as ET
project = Path("ScienceLabAI.xcodeproj")
pbx = (project/"project.pbxproj").read_text()
assert re.findall(r'IPHONEOS_DEPLOYMENT_TARGET = "?([0-9.]+)',pbx)==['16.0']*4
assert "TARGETED_DEVICE_FAMILY = \"1,2\"" in pbx
assert 'path = LabContent;' in pbx and 'path = Resources;' not in pbx
assert 'appendingPathComponent("LabContent")' in Path('Core/LabStore.swift').read_text()
for folder in ("App","AI","Core","Features"):
    for f in Path(folder).glob("*.swift"):
        assert pbx.count('path = "' + str(f) + '"')==1,f
for xml in project.rglob("*.xcscheme"):
    for ref in ET.parse(xml).iter("BuildableReference"):
        assert ref.attrib["BlueprintIdentifier"] in pbx
plistlib.loads(Path("App/Info.plist").read_bytes())
refs = json.loads(Path("LabContent/Knowledge/library.json").read_text())
items = [json.loads(p.read_text()) for p in Path("LabContent/Manifests").glob("*.json")]
assert len(items)==len({i["id"] for i in items})==20
assert all(i["tag"] in {r["tag"] for r in refs} for i in items)
assert len([i for i in items if i["bundled"]])==3
def check(item):
    assert item["url"].startswith("https://")
    if item["bundled"]:
        path=Path("LabContent/Simulations")/item["id"]/"index.html"
        assert hashlib.sha256(path.read_bytes()).hexdigest()==item["sha256"]
    if not item["offline"] or "--remote" not in sys.argv: return
    for r in (item,item["previous"]):
        assert r["url"].startswith("https://phet.colorado.edu/sims/html/"+item["id"]+"/"+r["version"]+"/")
        data=subprocess.check_output(["curl","--max-time","60","--retry","2","-fsSL",r["url"]])
        assert hashlib.sha256(data).hexdigest()==r["sha256"],r["url"]
        assert b"CC BY-NC 4.0" in data[:2200]
        print("verified",item["id"],r["version"],flush=True)
with concurrent.futures.ThreadPoolExecutor(4) as pool:list(pool.map(check,items))
print("PASS · deployment settings, sources, scheme, metadata and resource hashes")
