import json,plistlib,subprocess
p=plistlib.loads(subprocess.run(["defaults","export","dev.opendive.app","-"],capture_output=True).stdout)
d=json.loads(p["preferences"]); d["model"]="lmstudio:scripted"; d["consent"]={"provider":"lmstudio","date":820000000}; d["strongerModel"]=None
subprocess.run(["defaults","write","dev.opendive.app","preferences","-data",json.dumps(d).encode().hex()],check=True); print(d["model"], p.get("setup"))
