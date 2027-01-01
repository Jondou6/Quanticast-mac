# Puts the uploaded Mac build and the pictures in Store/mac into the Mac App Store draft. It never submits anything for review.
# Usage: asc_draft_mac.py <version> <build>
import os, sys, time, json, hashlib, pathlib, urllib.request, urllib.error, jwt
KID, ISS, KEY = os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip(), os.environ["ASC_KEY_P8"]
VERSION, BUILD = sys.argv[1:3]
def stop(why): print(f"::error::{why}"); raise SystemExit(1)
def call(method, path, body=None):
    now = int(time.time()); tok = jwt.encode({"iss": ISS, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, KEY, algorithm="ES256", headers={"kid": KID, "typ": "JWT"})
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method, data=json.dumps(body).encode() if body else None, headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r: raw = r.read(); return (json.loads(raw) if raw else {}).get("data")
    except urllib.error.HTTPError as e: stop(f"{method} {path.split('?')[0]} -> {e.code} {' '.join(e.read().decode().split())[:600]}")
def link(kind, i): return {"data": {"type": kind, "id": i}}

app = call("GET", "/v1/apps?filter[bundleId]=com.quantisheet.quanticast")[0]["id"]
draft = [v for v in call("GET", f"/v1/apps/{app}/appStoreVersions?filter[platform]=MAC_OS&limit=20") if v["attributes"]["versionString"] == VERSION]
if not draft or draft[0]["attributes"].get("appVersionState") != "PREPARE_FOR_SUBMISSION": stop(f"There is no open Mac draft for {VERSION}")
draft = draft[0]["id"]

for turn in range(80): # Apple takes a few minutes to process a build
    b = call("GET", f"/v1/builds?filter[app]={app}&filter[preReleaseVersion.platform]=MAC_OS&filter[preReleaseVersion.version]={VERSION}&filter[version]={BUILD}&limit=1")
    s = b[0]["attributes"]["processingState"] if b else "not there yet"
    if s == "VALID": break
    if s in ("FAILED", "INVALID"): stop(f"Apple could not process the build: {s}")
    if turn % 4 == 0: print("build:", s)
    time.sleep(30)
else: stop("Apple is still processing the build")
call("PATCH", f"/v1/appStoreVersions/{draft}/relationships/build", link("builds", b[0]["id"])); print(f"attached build {BUILD} to the {VERSION} draft")

for l in call("GET", f"/v1/appStoreVersions/{draft}/appStoreVersionLocalizations"):
    sets = [s for s in call("GET", f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets") if s["attributes"]["screenshotDisplayType"] == "APP_DESKTOP"]
    set_ = sets[0] if sets else call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_DESKTOP"}, "relationships": {"appStoreVersionLocalization": link("appStoreVersionLocalizations", l["id"])}}})
    have = {s["attributes"]["fileName"] for s in call("GET", f"/v1/appScreenshotSets/{set_['id']}/appScreenshots")}
    for f in sorted(pathlib.Path("Store/mac").glob("*.png")):
        if f.name in have: print("already there:", f.name); continue
        d = f.read_bytes(); s = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots", "attributes": {"fileName": f.name, "fileSize": len(d)}, "relationships": {"appScreenshotSet": link("appScreenshotSets", set_["id"])}}})
        for o in s["attributes"]["uploadOperations"]:
            urllib.request.urlopen(urllib.request.Request(o["url"], method=o["method"], data=d[o["offset"]:o["offset"] + o["length"]], headers={h["name"]: h["value"] for h in o["requestHeaders"]}), timeout=120).read()
        call("PATCH", f"/v1/appScreenshots/{s['id']}", {"data": {"type": "appScreenshots", "id": s["id"], "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(d).hexdigest()}}})
        for _ in range(40):
            st = call("GET", f"/v1/appScreenshots/{s['id']}")["attributes"]["assetDeliveryState"]
            if st["state"] in ("COMPLETE", "FAILED"): break
            time.sleep(5)
        if st["state"] != "COMPLETE": stop(f"{f.name}: {st}")
        print(f"added {f.name} [{l['attributes']['locale']}]")
