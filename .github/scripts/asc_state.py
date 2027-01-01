# Read only: reports where the Mac version stands in App Store Connect. Changes nothing, prints no secrets or contact details.
import os, time, json, urllib.request, urllib.error, jwt
KID, ISS, KEY = os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip(), os.environ["ASC_KEY_P8"]
def get(path):
    now = int(time.time()); tok = jwt.encode({"iss": ISS, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, KEY, algorithm="ES256", headers={"kid": KID, "typ": "JWT"})
    try:
        with urllib.request.urlopen(urllib.request.Request("https://api.appstoreconnect.apple.com" + path, headers={"Authorization": "Bearer " + tok}), timeout=60) as r: return json.load(r).get("data") or []
    except urllib.error.HTTPError as e:
        print(f"  {path.split('?')[0]} -> {e.code} {'' if e.code == 404 else e.read().decode()[:300]}"); return []
app = get("/v1/apps?filter[bundleId]=com.quantisheet.quanticast")[0]["id"]
for v in get(f"/v1/apps/{app}/appStoreVersions?limit=20"):
    a = v["attributes"]; print(f"VERSION {a['platform']} {a['versionString']} {a.get('appVersionState') or a.get('appStoreState')} release={a.get('releaseType')} copyright={a.get('copyright')!r}")
    if a["platform"] != "MAC_OS": continue
    b = get(f"/v1/appStoreVersions/{v['id']}/build"); print("  build attached:", b["attributes"]["version"] if b else "none")
    for l in get(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations"):
        x = l["attributes"]; print(f"  [{x['locale']}] support={x.get('supportUrl')} marketing={x.get('marketingUrl')}\n  keywords={x.get('keywords')}\n  promo={x.get('promotionalText')}\n  whatsNew={x.get('whatsNew')}\n  description={json.dumps(x.get('description'))}")
        for s in get(f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets"):
            shots = get(f"/v1/appScreenshotSets/{s['id']}/appScreenshots"); print("  screenshots", s["attributes"]["screenshotDisplayType"], [(c["attributes"]["fileName"], (c["attributes"].get("imageAsset") or {}).get("width"), (c["attributes"].get("imageAsset") or {}).get("height"), (c["attributes"].get("assetDeliveryState") or {}).get("state")) for c in shots])
    d = get(f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail"); d = d["attributes"] if d else {}
    print("  review contact set:", all(d.get(k) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")), "| review notes:", json.dumps(d.get("notes")))
for i in get(f"/v1/apps/{app}/appInfos"):
    print("APP INFO", i["attributes"].get("state") or i["attributes"].get("appStoreState"))
    for l in get(f"/v1/appInfos/{i['id']}/appInfoLocalizations"): x = l["attributes"]; print(f"  [{x['locale']}] name={x.get('name')!r} subtitle={x.get('subtitle')!r} privacy={x.get('privacyPolicyUrl')}")
print("MAC BUILDS", [(b["attributes"]["version"], b["attributes"]["processingState"]) for b in get(f"/v1/builds?filter[app]={app}&filter[preReleaseVersion.platform]=MAC_OS&limit=20")])
print("REVIEW SUBMISSIONS", [(s["attributes"]["platform"], s["attributes"]["state"]) for s in get(f"/v1/reviewSubmissions?filter[app]={app}&filter[platform]=MAC_OS,IOS&limit=20")])
print("BUNDLE IDS", [(b["attributes"]["identifier"], b["attributes"]["platform"]) for b in get("/v1/bundleIds?filter[identifier]=com.quantisheet.quanticast&limit=50")])
print("CERTIFICATES", [(c["attributes"]["certificateType"], c["attributes"].get("expirationDate", "")[:10]) for c in get("/v1/certificates?limit=100")])
