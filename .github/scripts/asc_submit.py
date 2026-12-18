# Fills in the App Store listing from iOS/AppStore/listing.json through the App Store Connect API,
# uploads the screenshots, picks the newest processed build and, with --submit, sends it to App Review.
# Every step reports as a GitHub annotation. Prints no secrets or contact details.
import os, sys, time, json, hashlib, pathlib, urllib.request, urllib.error, jwt

API = "https://api.appstoreconnect.apple.com"
KID, ISS = os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip()
P8 = open(os.environ["ASC_KEY_PATH"]).read()
ROOT = pathlib.Path(__file__).resolve().parents[2]
L = json.load(open(ROOT / "iOS/AppStore/listing.json"))
SUBMIT = "--submit" in sys.argv

def note(m): print(f"::notice::{m}", flush=True)
def warn(m): print(f"::warning::{' '.join(str(m).split())}", flush=True)
def flat(m): return " ".join(str(m).split())
def fail(m): print(f"::error::{flat(m)[:3000]}", flush=True); raise SystemExit(1)

class ApiError(Exception):
    def __init__(self, code, body): self.code, self.body = code, body; super().__init__(f"{code} {body[:2500]}")

def call(method, path, body=None):
    now = int(time.time())
    tok = jwt.encode({"iss": ISS, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, P8, algorithm="ES256", headers={"kid": KID, "typ": "JWT"})
    url = path if path.startswith("http") else API + path
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            raw = r.read(); return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raise ApiError(e.code, e.read().decode())

def get(path):
    try: return call("GET", path)
    except ApiError as e:
        if e.code == 404: return None
        raise

# Yes/no age-rating questions Apple may add; QuantiCast's answer to each is No.
ALLOW_REQUIRED_FALSE = {"ageRatingDeclarations": ("socialMedia", "messagingAndChat", "userGeneratedContent", "advertising", "ageAssurance",
    "parentalControls", "healthOrWellnessTopics", "lootBox", "gambling", "unrestrictedWebAccess", "contests")}

def patch_attrs(kind, rid, attrs, what):
    """PATCH, dropping attributes Apple says it doesn't know, so a renamed field can't stop the run."""
    attrs = dict(attrs)
    for _ in range(12):
        try:
            call("PATCH", f"/v1/{kind}/{rid}", {"data": {"type": kind, "id": rid, "attributes": attrs}}); return
        except ApiError as e:
            drop = []
            try:
                for err in json.loads(e.body).get("errors", []):
                    ptr = (err.get("source") or {}).get("pointer", "")
                    if ptr.startswith("/data/attributes/") and ("UNKNOWN" in err.get("code", "") or "not allowed" in err.get("detail", "").lower()):
                        drop.append(ptr.rsplit("/", 1)[1])
            except ValueError: pass
            need = []
            try:
                for err in json.loads(e.body).get("errors", []):
                    ptr = (err.get("source") or {}).get("pointer", "")
                    if err.get("code", "").endswith("ATTRIBUTE.REQUIRED") and ptr.startswith("/data/attributes/"): need.append(ptr.rsplit("/", 1)[1])
            except ValueError: pass
            need = [n for n in need if n not in attrs and n in ALLOW_REQUIRED_FALSE.get(kind, ())]
            if need:
                warn(f"{what}: Apple also asks for {', '.join(need)}; answering No")
                for n in need: attrs[n] = False
                continue
            drop = [d for d in drop if d in attrs]
            if not drop: fail(f"{what}: {e}")
            warn(f"{what}: Apple does not take {', '.join(drop)}; leaving those out")
            for d in drop: attrs.pop(d)
    fail(f"{what}: too many rejected fields")

# ---- the app and its build
apps = call("GET", f"/v1/apps?filter[bundleId]={L['bundleId']}")["data"]
if not apps: fail(f"No app {L['bundleId']} in App Store Connect")
app = apps[0]["id"]

build = None
for i in range(40):
    bs = call("GET", f"/v1/builds?filter[app]={app}&filter[preReleaseVersion.version]={L['version']}&sort=-uploadedDate&limit=5")["data"]
    valid = [b for b in bs if b["attributes"].get("processingState") == "VALID" and not b["attributes"].get("expired")]
    if valid: build = valid[0]; break
    if not bs: fail(f"No build of version {L['version']} uploaded yet")
    print(f"newest build {bs[0]['attributes'].get('version')} is {bs[0]['attributes'].get('processingState')}; waiting", flush=True); time.sleep(30)
if not build: fail("The build did not finish processing in 20 minutes")
print(f"Build {build['attributes']['version']} ({L['version']}) is processed")
warn(f"Build {build['attributes']['version']}: usesNonExemptEncryption={build['attributes'].get('usesNonExemptEncryption')}")
if build["attributes"].get("usesNonExemptEncryption") is None:
    try: patch_attrs("builds", build["id"], {"usesNonExemptEncryption": False}, "export compliance")
    except SystemExit: warn("Could not set export compliance on the build")

# ---- app-level information
try: patch_attrs("apps", app, {"contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"}, "content rights")
except SystemExit: warn("Could not set the content rights answer")

infos = call("GET", f"/v1/apps/{app}/appInfos")["data"]
editable = [i for i in infos if (i["attributes"].get("state") or i["attributes"].get("appStoreState")) not in ("READY_FOR_DISTRIBUTION", "READY_FOR_SALE", "REPLACED_WITH_NEW_INFO")] or infos
info = editable[0]["id"]
call("PATCH", f"/v1/appInfos/{info}", {"data": {"type": "appInfos", "id": info, "relationships": {
    "primaryCategory": {"data": {"type": "appCategories", "id": L["primaryCategory"]}},
    "secondaryCategory": {"data": {"type": "appCategories", "id": L["secondaryCategory"]}}}}})
print(f"Categories: {L['primaryCategory']}, {L['secondaryCategory']}")

locs = call("GET", f"/v1/appInfos/{info}/appInfoLocalizations")["data"]
loc = next((x for x in locs if x["attributes"]["locale"] == L["locale"]), None)
if loc:
    patch_attrs("appInfoLocalizations", loc["id"], {k: L[k] for k in ("name", "subtitle", "privacyPolicyUrl") if L.get(k)}, "name, subtitle and privacy policy")
    note(f"Name {L.get('name') or loc['attributes'].get('name')!r}, subtitle and privacy policy set")
else: fail(f"No {L['locale']} app information; the app's primary language may differ")

age = get(f"/v1/appInfos/{info}/ageRatingDeclaration")
if age and age.get("data"):
    none = "NONE"
    patch_attrs("ageRatingDeclarations", age["data"]["id"], {
        "alcoholTobaccoOrDrugUseOrReferences": none, "contests": none, "gamblingSimulated": none, "gunsOrOtherWeapons": none,
        "horrorOrFearThemes": none, "matureOrSuggestiveThemes": none, "medicalOrTreatmentInformation": none,
        "profanityOrCrudeHumor": none, "sexualContentGraphicAndNudity": none, "sexualContentOrNudity": none,
        "violenceCartoonOrFantasy": none, "violenceRealistic": none, "violenceRealisticProlongedGraphicOrSadistic": none,
        "gambling": False, "unrestrictedWebAccess": False, "lootBox": False, "messagingAndChat": False,
        "parentalControls": False, "ageAssurance": False, "userGeneratedContent": False, "healthOrWellnessTopics": False,
        "advertising": False, "socialMedia": False, "kidsAgeBand": None}, "age rating")
    note("Age rating answers set (no objectionable content)")
else: warn("No age rating declaration found")

# ---- price (free) and availability (everywhere), only if not set yet
if True:  # always (re)set: Apple returns a schedule stub even when no price was ever set
    pts = call("GET", f"/v1/apps/{app}/appPricePoints?filter[territory]=USA&limit=200")["data"]
    free = next((p for p in pts if float(p["attributes"].get("customerPrice") or 1) == 0), None)
    if not free: fail("No free price point found")
    call("POST", "/v1/appPriceSchedules", {"data": {"type": "appPriceSchedules", "relationships": {
        "app": {"data": {"type": "apps", "id": app}}, "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
        "manualPrices": {"data": [{"type": "appPrices", "id": "${p0}"}]}}},
        "included": [{"type": "appPrices", "id": "${p0}", "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}}}]})
    note("Price set to free")
if not get(f"/v1/apps/{app}/appAvailabilityV2"):
    terr = call("GET", "/v1/territories?limit=200")["data"]
    call("POST", "/v2/appAvailabilities", {"data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app}},
                          "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": "${" + t["id"] + "}"} for t in terr]}}},
        "included": [{"type": "territoryAvailabilities", "id": "${" + t["id"] + "}", "attributes": {"available": True},
                      "relationships": {"territory": {"data": {"type": "territories", "id": t["id"]}}}} for t in terr]})
    note(f"Available in all {len(terr)} territories")
else: note("Availability already set")

# ---- the version
vers = call("GET", f"/v1/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=20")["data"]
open_states = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY")
st = lambda v: v["attributes"].get("appVersionState") or v["attributes"].get("appStoreState")
ver = next((v for v in vers if st(v) in open_states), None)
if not ver:
    waiting = [f"{v['attributes']['versionString']} {st(v)}" for v in vers]
    if any("WAITING_FOR_REVIEW" in w or "IN_REVIEW" in w for w in waiting): note(f"Already with App Review: {waiting}"); raise SystemExit(0)
    ver = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": L["version"]},
               "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]
vid = ver["id"]
patch_attrs("appStoreVersions", vid, {"versionString": L["version"], "copyright": L["copyright"], "releaseType": L["releaseType"]}, "version")
call("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build", {"data": {"type": "builds", "id": build["id"]}})
note(f"Version {L['version']} uses build {build['attributes']['version']}; release {L['releaseType']}")

vlocs = call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]
vloc = next((x for x in vlocs if x["attributes"]["locale"] == L["locale"]), None)
text = {k: L[k] for k in ("description", "keywords", "promotionalText", "supportUrl", "marketingUrl")}
if vloc: patch_attrs("appStoreVersionLocalizations", vloc["id"], text, "description")
else:
    vloc = call("POST", "/v1/appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations", "attributes": dict(text, locale=L["locale"]),
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})["data"]
print("Description, keywords, promotional text and links set")

# ---- screenshots: replace each set with the pictures in its folder
sets = call("GET", f"/v1/appStoreVersionLocalizations/{vloc['id']}/appScreenshotSets?limit=50")["data"]
for kind, folder in L["screenshots"].items():
    files = sorted((ROOT / folder).glob("*.png"))
    if not files: fail(f"No screenshots in {folder}")
    s = next((x for x in sets if x["attributes"]["screenshotDisplayType"] == kind), None)
    if not s:
        s = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets", "attributes": {"screenshotDisplayType": kind},
                 "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": vloc["id"]}}}}})["data"]
    for old in call("GET", f"/v1/appScreenshotSets/{s['id']}/appScreenshots?limit=50")["data"]:
        call("DELETE", f"/v1/appScreenshots/{old['id']}")
    ids = []
    for f in files:
        data = f.read_bytes()
        shot = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots", "attributes": {"fileName": f.name, "fileSize": len(data)},
                    "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": s["id"]}}}}})["data"]
        for op in shot["attributes"]["uploadOperations"]:
            part = data[op["offset"]:op["offset"] + op["length"]]
            req = urllib.request.Request(op["url"], method=op["method"], data=part, headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
            urllib.request.urlopen(req, timeout=120).read()
        patch_attrs("appScreenshots", shot["id"], {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}, f"screenshot {f.name}")
        ids.append(shot["id"])
    for _ in range(40):
        states = [((call("GET", f"/v1/appScreenshots/{i}")["data"]["attributes"].get("assetDeliveryState") or {}).get("state")) for i in ids]
        if all(x == "COMPLETE" for x in states): break
        if any(x == "FAILED" for x in states):
            errs = [call("GET", f"/v1/appScreenshots/{i}")["data"]["attributes"]["assetDeliveryState"].get("errors") for i in ids]
            fail(f"Apple rejected a {kind} screenshot: {errs}")
        time.sleep(5)
    else: fail(f"{kind} screenshots did not finish processing")
    note(f"{len(ids)} screenshots uploaded for {kind}")

# ---- App Review information; the contact is copied from QuantiSheet's own listing
contact = {}
for qs in call("GET", "/v1/apps?filter[bundleId]=com.quantisheet.app")["data"]:
    for v in call("GET", f"/v1/apps/{qs['id']}/appStoreVersions?limit=10")["data"]:
        d = get(f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail")
        a = (d or {}).get("data", {}).get("attributes", {}) if d else {}
        if a.get("contactEmail") and a.get("contactPhone"):
            contact = {k: a.get(k) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")}; break
    if contact: break
review = dict(contact, demoAccountRequired=False, notes=L["reviewNotes"])
cur = get(f"/v1/appStoreVersions/{vid}/appStoreReviewDetail")
if cur and cur.get("data"): patch_attrs("appStoreReviewDetails", cur["data"]["id"], review, "App Review information")
else: call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": review,
          "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
note("App Review notes set" + (", contact copied from QuantiSheet" if contact else "; NO contact found on QuantiSheet's listing"))
if not contact: warn("App Review needs a contact name, phone and email; none was found to copy")

if not SUBMIT: note("Listing filled in. Not submitted (fill-only run)."); raise SystemExit(0)

# ---- submit
subs = call("GET", f"/v1/reviewSubmissions?filter[app]={app}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW&limit=5")["data"]
sub = subs[0]["id"] if subs else call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]["id"]
items = call("GET", f"/v1/reviewSubmissions/{sub}/items")["data"]
if not items:
    try:
        call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub}}, "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
    except ApiError as e:
        for err in json.loads(e.body).get("errors", []):
            print(f"::error title=Not ready for review::{err.get('detail') or err.get('title')}"[:900])
            for where, a in (err.get("meta") or {}).get("associatedErrors", {}).items():
                for x in a: print(f"::error title=Missing::{where} {x.get('code')} {x.get('detail') or x.get('title')} {flat(json.dumps(x.get('meta') or x.get('source') or ''))}"[:900])
        raise SystemExit(1)
try: call("PATCH", f"/v1/reviewSubmissions/{sub}", {"data": {"type": "reviewSubmissions", "id": sub, "attributes": {"submitted": True}}})
except ApiError as e:
    for err in json.loads(e.body).get("errors", []): print(f"::error title=Submit refused::{err.get('detail') or err.get('title')}"[:900])
    raise SystemExit(1)
note(f"QuantiCast {L['version']} (build {build['attributes']['version']}) was submitted to App Review")
