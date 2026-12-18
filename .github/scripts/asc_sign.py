# App Store signing for CI through the App Store Connect API, without Xcode's cloud signing.
#   setup:   makes a fresh Apple Distribution certificate (key made here, never leaves the runner),
#            makes sure each bundle ID has App Groups, makes an App Store profile for each and installs it.
#   cleanup: revokes that certificate and deletes those profiles (uploaded builds are not affected).
# Never prints secrets. Writes $RUNNER_TEMP/signing/{dist.p12,state.json,profiles.json}.
import os, sys, time, json, base64, plistlib, subprocess, urllib.request, urllib.error, pathlib, jwt
from cryptography import x509
from cryptography.x509.oid import NameOID
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa

API = "https://api.appstoreconnect.apple.com"
KID, ISS = os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip()
P8 = open(os.environ["ASC_KEY_PATH"]).read()
GROUP = "group.com.quantisheet.quanticast"
IDS = ["com.quantisheet.quanticast", "com.quantisheet.quanticast.broadcast", "com.quantisheet.quanticast.safari"]
OUT = pathlib.Path(os.environ["RUNNER_TEMP"]) / "signing"; OUT.mkdir(exist_ok=True)
TAG = "QuantiCast CI " + os.environ.get("GITHUB_RUN_ID", str(int(time.time())))

def call(method, path, body=None, ok=(200, 201, 204)):
    now = int(time.time())
    tok = jwt.encode({"iss": ISS, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, P8, algorithm="ES256", headers={"kid": KID, "typ": "JWT"})
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read(); return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        txt = e.read().decode()
        if e.code in ok: return e.code, {}
        print(f"::error title=App Store Connect::{method} {path.split('?')[0]} -> {e.code} {txt[:600]}"); raise SystemExit(1)

def setup():
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = x509.CertificateSigningRequestBuilder().subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, TAG)])).sign(key, hashes.SHA256())
    _, r = call("POST", "/v1/certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": csr.public_bytes(serialization.Encoding.PEM).decode()}}})
    cert_id = r["data"]["id"]; json.dump({"certificate": cert_id, "profiles": []}, open(OUT / "state.json", "w"))
    der = base64.b64decode(r["data"]["attributes"]["certificateContent"])
    (OUT / "key.pem").write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption()))
    (OUT / "cert.pem").write_bytes(x509.load_der_x509_certificate(der).public_bytes(serialization.Encoding.PEM))
    pw = os.environ["P12_PASSWORD"]
    # macOS's own openssl writes a .p12 the keychain always accepts
    subprocess.run(["/usr/bin/openssl", "pkcs12", "-export", "-inkey", OUT / "key.pem", "-in", OUT / "cert.pem", "-out", OUT / "dist.p12", "-passout", "pass:" + pw], check=True)
    (OUT / "key.pem").unlink()
    print(f"made certificate {r['data']['attributes'].get('name')} ({cert_id})")

    state = json.load(open(OUT / "state.json")); profiles = {}
    pdir = [pathlib.Path.home() / "Library/MobileDevice/Provisioning Profiles", pathlib.Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"]
    for d in pdir: d.mkdir(parents=True, exist_ok=True)
    for ident in IDS:
        _, r = call("GET", f"/v1/bundleIds?filter[identifier]={ident}&filter[platform]=IOS&include=bundleIdCapabilities&limit=50")
        match = [d for d in r["data"] if d["attributes"]["identifier"] == ident]
        if match: bid = match[0]["id"]
        else:
            _, c = call("POST", "/v1/bundleIds", {"data": {"type": "bundleIds", "attributes": {"identifier": ident, "name": "QuantiCast " + ident.split(".")[-1], "platform": "IOS"}}})
            bid = c["data"]["id"]; print("registered", ident)
        caps = [i["attributes"].get("capabilityType") for i in r.get("included", []) if i["type"] == "bundleIdCapabilities"
                and i["id"].startswith(bid)] if match else []
        if "APP_GROUPS" not in caps:
            call("POST", "/v1/bundleIdCapabilities", {"data": {"type": "bundleIdCapabilities", "attributes": {"capabilityType": "APP_GROUPS"},
                 "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}}}}, ok=(200, 201, 409))
            print("turned on App Groups for", ident)
        name = f"{TAG} {ident}"
        _, p = call("POST", "/v1/profiles", {"data": {"type": "profiles", "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
              "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}, "certificates": {"data": [{"type": "certificates", "id": cert_id}]}}}})
        state["profiles"].append(p["data"]["id"]); json.dump(state, open(OUT / "state.json", "w"))
        content = base64.b64decode(p["data"]["attributes"]["profileContent"])
        info = plistlib.loads(subprocess.run(["security", "cms", "-D"], input=content, capture_output=True, check=True).stdout)
        for d in pdir: (d / f"{info['UUID']}.mobileprovision").write_bytes(content)
        groups = info.get("Entitlements", {}).get("com.apple.security.application-groups", [])
        print(f"profile {name}: groups {groups}")
        if GROUP not in groups:
            print(f"::warning title=App group::The App Store profile for {ident} does not list {GROUP} (it has {groups}). "
                  f"Fix once at developer.apple.com > Identifiers > {ident} > App Groups > Configure > tick {GROUP}.")
        profiles[ident] = name
    json.dump(profiles, open(OUT / "profiles.json", "w"))

def cleanup():
    try: state = json.load(open(OUT / "state.json"))
    except FileNotFoundError: return
    for pid in state["profiles"]: call("DELETE", f"/v1/profiles/{pid}", ok=(200, 204, 404))
    call("DELETE", f"/v1/certificates/{state['certificate']}", ok=(200, 204, 404))
    print("revoked the run's certificate and deleted its profiles")

{"setup": setup, "cleanup": cleanup}[sys.argv[1]]()
