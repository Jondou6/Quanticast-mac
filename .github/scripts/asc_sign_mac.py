# Mac App Store signing through the App Store Connect API, in the same way as asc_sign.py does for iPhone and iPad:
#   setup:   makes this run's own Apple Distribution and Mac Installer certificates and two Mac App Store profiles.
#   cleanup: revokes those certificates and deletes those profiles, and touches nothing else on the account.
# Never prints secrets. Writes $RUNNER_TEMP/signing-mac/{app.p12,installer.p12,state.json,<bundle id>.provisionprofile}.
import os, sys, time, json, base64, subprocess, urllib.request, urllib.error, pathlib, jwt
from cryptography import x509
from cryptography.x509.oid import NameOID
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa

API = "https://api.appstoreconnect.apple.com"
KID, ISS = os.environ["ASC_KEY_ID"].strip(), os.environ["ASC_ISSUER_ID"].strip()
P8 = open(os.environ["ASC_KEY_PATH"]).read()
IDS = ["com.quantisheet.quanticast", "com.quantisheet.quanticast.safari"]
OUT = pathlib.Path(os.environ["RUNNER_TEMP"]) / "signing-mac"; OUT.mkdir(exist_ok=True)
TAG = "QuantiClip Mac CI " + os.environ.get("GITHUB_RUN_ID", str(int(time.time())))
state = {"certificates": [], "profiles": []}
def save(): json.dump(state, open(OUT / "state.json", "w"))

def call(method, path, body=None, ok=()):
    now = int(time.time())
    tok = jwt.encode({"iss": ISS, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, P8, algorithm="ES256", headers={"kid": KID, "typ": "JWT"})
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None, headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r: raw = r.read(); return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        txt = e.read().decode()
        if e.code in ok: return {}
        print(f"::error title=App Store Connect::{method} {path.split('?')[0]} -> {e.code} {' '.join(txt.split())[:900]}"); raise SystemExit(1)

def certificate(kind, name):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = x509.CertificateSigningRequestBuilder().subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, TAG)])).sign(key, hashes.SHA256())
    d = call("POST", "/v1/certificates", {"data": {"type": "certificates", "attributes": {"certificateType": kind, "csrContent": csr.public_bytes(serialization.Encoding.PEM).decode()}}})["data"]
    state["certificates"].append(d["id"]); save()
    k, c = OUT / f"{name}.key", OUT / f"{name}.pem"
    k.touch(mode=0o600); k.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption()))
    c.write_bytes(x509.load_der_x509_certificate(base64.b64decode(d["attributes"]["certificateContent"])).public_bytes(serialization.Encoding.PEM))
    subprocess.run(["/usr/bin/openssl", "pkcs12", "-export", "-inkey", k, "-in", c, "-out", OUT / f"{name}.p12", "-passout", "env:P12_PASSWORD"], check=True); k.unlink()
    print(f"made a {kind} certificate"); return d["id"]

def setup():
    app = certificate("DISTRIBUTION", "app"); certificate("MAC_INSTALLER_DISTRIBUTION", "installer")
    for ident in IDS:
        match = [d for d in call("GET", f"/v1/bundleIds?filter[identifier]={ident}&limit=50")["data"] if d["attributes"]["identifier"] == ident]
        if not match: print(f"::error::{ident} is not registered at developer.apple.com"); raise SystemExit(1)
        p = call("POST", "/v1/profiles", {"data": {"type": "profiles", "attributes": {"name": f"{TAG} {ident}", "profileType": "MAC_APP_STORE"}, "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": match[0]["id"]}}, "certificates": {"data": [{"type": "certificates", "id": app}]}}}})["data"]
        state["profiles"].append(p["id"]); save()
        (OUT / f"{ident}.provisionprofile").write_bytes(base64.b64decode(p["attributes"]["profileContent"])); print("made a Mac App Store profile for", ident)

def cleanup():
    try: s = json.load(open(OUT / "state.json"))
    except FileNotFoundError: return
    for i in s["profiles"]: call("DELETE", f"/v1/profiles/{i}", ok=(404,))
    for i in s["certificates"]: call("DELETE", f"/v1/certificates/{i}", ok=(404,))
    print("revoked this run's certificates and deleted its profiles")

{"setup": setup, "cleanup": cleanup}[sys.argv[1]]()
