# Makes an internal TestFlight group "QuantiCast team" that gets every build, and adds every
# App Store Connect user of the team to it, so TestFlight on their iPhone offers QuantiCast.
# Prints no names or emails.
import os, sys, json, time, urllib.request, urllib.error, jwt
API = "https://api.appstoreconnect.apple.com"
KID, ISS, P8 = os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip(), open(os.environ["ASC_KEY_PATH"]).read()
def call(m, p, b=None):
    now = int(time.time()); t = jwt.encode({"iss": ISS, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, P8, algorithm="ES256", headers={"kid": KID, "typ": "JWT"})
    r = urllib.request.Request(API + p, method=m, data=json.dumps(b).encode() if b is not None else None, headers={"Authorization": "Bearer " + t, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(r) as f: x = f.read(); return json.loads(x) if x else {}
    except urllib.error.HTTPError as e:
        print("::error::" + " ".join(f"{m} {p.split('?')[0]} -> {e.code} {e.read().decode()}".split())[:2000]); sys.exit(1)
app = call("GET", "/v1/apps?filter[bundleId]=com.quantisheet.quanticast")["data"][0]["id"]
groups = call("GET", f"/v1/apps/{app}/betaGroups?limit=50")["data"]
g = next((x for x in groups if x["attributes"].get("isInternalGroup")), None)
if not g:
    g = call("POST", "/v1/betaGroups", {"data": {"type": "betaGroups", "attributes": {"name": "QuantiCast team", "isInternalGroup": True, "hasAccessToAllBuilds": True},
             "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]
    print("::notice::Made the internal TestFlight group 'QuantiCast team' (gets every build)")
have = {t["attributes"].get("email", "").lower() for t in call("GET", f"/v1/betaGroups/{g['id']}/betaTesters?limit=200")["data"]}
users = call("GET", "/v1/users?limit=200")["data"]
added = 0
for u in users:
    a = u["attributes"]; email = (a.get("username") or "").lower()
    if not email or email in have: continue
    call("POST", "/v1/betaTesters", {"data": {"type": "betaTesters", "attributes": {"email": a.get("username"), "firstName": a.get("firstName"), "lastName": a.get("lastName")},
         "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": g["id"]}]}}}})
    added += 1
print(f"::notice::{len(users)} team user(s); {added} newly added to TestFlight, {len(have)} were already in the group")
print(f"group hasAccessToAllBuilds={g['attributes'].get('hasAccessToAllBuilds')}")
if not g["attributes"].get("hasAccessToAllBuilds"):
    bs = call("GET", f"/v1/builds?filter[app]={app}&filter[processingState]=VALID&sort=-uploadedDate&limit=1")["data"]
    if bs:
        call("POST", f"/v1/betaGroups/{g['id']}/relationships/builds", {"data": [{"type": "builds", "id": bs[0]["id"]}]})
        print(f"::notice::Build {bs[0]['attributes']['version']} added to the internal group")
else: print("::notice::The internal group gets every build automatically")
