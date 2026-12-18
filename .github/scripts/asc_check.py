# Tells which App Store Connect API calls the key can make, as GitHub annotations. Prints no secrets.
import os, time, json, urllib.request, urllib.error, jwt
kid, iss, key = os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip(), open(os.environ["ASC_KEY_PATH"]).read()
def token(individual):
    now = int(time.time()); claims = {"iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    claims.update({"sub": "user"} if individual else {"iss": iss})
    return jwt.encode(claims, key, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})
def get(path, individual=False):
    r = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, headers={"Authorization": "Bearer " + token(individual)})
    try:
        with urllib.request.urlopen(r) as f: return f.status, json.load(f)
    except urllib.error.HTTPError as e:
        body = e.read().decode()[:300]; return e.code, body
print(f"key id length {len(kid)}, issuer id length {len(iss)} (team keys: 36), key starts with BEGIN PRIVATE KEY: {key.strip().startswith('-----BEGIN PRIVATE KEY-----')}")
for p in ["/v1/apps?filter[bundleId]=com.quantisheet.quanticast", "/v1/bundleIds?filter[identifier]=com.quantisheet.quanticast&limit=20", "/v1/certificates?limit=5", "/v1/devices?limit=1"]:
    code, body = get(p)
    if code == 200:
        names = [d.get("attributes", {}).get(k) for d in body.get("data", []) for k in ("identifier", "bundleId", "certificateType", "name") if d.get("attributes", {}).get(k)]
        print(f"::notice title=API key (team)::{p.split('?')[0]} -> 200 {names[:10]}")
    else:
        print(f"::warning title=API key (team)::{p.split('?')[0]} -> {code} {body}")
code, body = get("/v1/apps?limit=1", individual=True)
print(f"::notice title=API key (individual form)::/v1/apps -> {code}")
