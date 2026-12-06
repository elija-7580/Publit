#!/usr/bin/env python3
"""Signs an unsigned Publit archive for the App Store and packs the IPA.

Why not Xcode's export: the account name contains a non-ASCII letter (Á). codesign writes it
into the designated requirement in a decomposed Unicode form, and App Store Connect then
rejects every binary ("Code failed to satisfy specified code requirement(s)", ITMS-90035).
Here each bundle gets an explicit designated requirement that names the team, not the
certificate's common name.

Usage: ci-sign.py <Publit.app> <profiles dir> <identity SHA-1> <out.ipa>
Profiles dir: app/widgets/watch/share .mobileprovision, optionally watchwidgets (complications).
"""
import os, plistlib, shutil, subprocess, sys, tempfile

TEAM = "3D6S8GFSGK"
app, profiles, identity, out = sys.argv[1:5]

def profile(name):
    path = os.path.join(profiles, name + ".mobileprovision")
    raw = subprocess.run(["security", "cms", "-D", "-i", path], check=True, capture_output=True).stdout
    return path, plistlib.loads(raw)

def entitlements(prof, extra):
    e = prof["Entitlements"]
    ent = {k: e[k] for k in ("application-identifier", "com.apple.developer.team-identifier", "beta-reports-active") if k in e}
    # The watch app and its complications share an App Group (#222), when the profile has it. Without it
    # they are signed as before and the complication offers the nearest stop only.
    groups = [g for g in e.get("com.apple.security.application-groups", []) if g == "group.io.github.elija7580.publit.watch"]
    if groups:
        ent["com.apple.security.application-groups"] = groups
    ent["get-task-allow"] = False
    ent.update(extra)
    return ent

# The certificate's common name, precomposed (NFC) exactly as in the certificate: "Á" is c3 81.
CN_NFC = "Apple Distribution: ELIU\u00c1 SAMUEL I. FRIEDRICH-ULRICH (3D6S8GFSGK)".encode()
CN_ASCII = "Apple Distribution: ELIU@@ SAMUEL I. FRIEDRICH-ULRICH (3D6S8GFSGK)".encode()
assert len(CN_NFC) == len(CN_ASCII)

def requirement(bid):
    """Xcode's usual designated requirement, compiled with an ASCII stand-in of the same byte
    length, then patched to the precomposed name (csreq/codesign would store it decomposed)."""
    work = tempfile.mkdtemp()
    text = os.path.join(work, "req.txt")
    blob = os.path.join(work, "req.bin")
    with open(text, "w") as f:
        f.write('designated => identifier "%s" and anchor apple generic and certificate leaf[subject.CN] = "%s" '
                'and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */\n' % (bid, CN_ASCII.decode()))
    subprocess.run(["csreq", "-r", text, "-b", blob], check=True)
    data = open(blob, "rb").read()
    assert data.count(CN_ASCII) == 1, "placeholder not found once"
    open(blob, "wb").write(data.replace(CN_ASCII, CN_NFC))
    return blob

def sign(bundle, name, extra=None):
    path, prof = profile(name)
    shutil.copy(path, os.path.join(bundle, "embedded.mobileprovision"))
    with open(os.path.join(bundle, "Info.plist"), "rb") as f:
        bid = plistlib.load(f)["CFBundleIdentifier"]
    ent = entitlements(prof, extra or {})
    assert ent["application-identifier"] == f"{TEAM}.{bid}", (ent["application-identifier"], bid)
    req = requirement(bid)
    # Nested code first: frameworks and loose dylibs inside this bundle.
    fw = os.path.join(bundle, "Frameworks")
    if os.path.isdir(fw):
        for item in sorted(os.listdir(fw)):
            if item.endswith((".framework", ".dylib")):
                subprocess.run(["codesign", "-f", "-s", identity, "--timestamp", os.path.join(fw, item)], check=True)
    with tempfile.NamedTemporaryFile(suffix=".plist", delete=False) as t:
        plistlib.dump(ent, t)
    subprocess.run(["codesign", "-f", "-s", identity, "--timestamp", "--generate-entitlement-der",
                    "--entitlements", t.name, "--requirements", req, bundle], check=True)
    subprocess.run(["codesign", "--verify", "--strict", bundle], check=True)
    print(f"signed {bid}: {sorted(ent)}")

def sign_watch_plugins(watch):
    """The complications (an extension inside the watch app), signed first. Without their profile
    (watchwidgets.mobileprovision) or when signing fails they are left out, so the build still ships."""
    plugins = os.path.join(watch, "PlugIns")
    for p in sorted(os.listdir(plugins)) if os.path.isdir(plugins) else []:
        path = os.path.join(plugins, p)
        try:
            if not os.path.exists(os.path.join(profiles, "watchwidgets.mobileprovision")):
                raise RuntimeError("no profile")
            sign(path, "watchwidgets")
        except Exception as e:
            print(f"warning: leaving out {p} ({e})")
            shutil.rmtree(path)
    if os.path.isdir(plugins) and not os.listdir(plugins):
        os.rmdir(plugins)

for w in sorted(os.listdir(os.path.join(app, "Watch"))) if os.path.isdir(os.path.join(app, "Watch")) else []:
    sign_watch_plugins(os.path.join(app, "Watch", w))
    sign(os.path.join(app, "Watch", w), "watch")
plugins = os.path.join(app, "PlugIns")
for p in sorted(os.listdir(plugins)) if os.path.isdir(plugins) else []:
    sign(os.path.join(plugins, p), "share" if "Share" in p else "widgets")
APP_EXTRA = {"com.apple.developer.healthkit": True, "com.apple.developer.healthkit.access": []}
# CarPlay (driving task): only when the profile carries it, i.e. once the capability is on for the App ID.
CARPLAY = "com.apple.developer.carplay-driving-task"
if profile("app")[1]["Entitlements"].get(CARPLAY):
    APP_EXTRA[CARPLAY] = True
else:
    print("warning: app profile without CarPlay; signing without it")
# iCloud key-value storage ("Sync with iCloud", #59): only when the profile carries it, i.e. once iCloud is on for
# the App ID. Then Info.plist gets PublitICloudSync, which shows the switch in Settings → Data; without it the app
# never touches iCloud, so a build without the capability still ships and works.
KVSTORE = "com.apple.developer.ubiquity-kvstore-identifier"
if profile("app")[1]["Entitlements"].get(KVSTORE):
    with open(os.path.join(app, "Info.plist"), "rb") as f:
        info = plistlib.load(f)
    APP_EXTRA[KVSTORE] = f"{TEAM}.{info['CFBundleIdentifier']}"
    info["PublitICloudSync"] = True
    with open(os.path.join(app, "Info.plist"), "wb") as f:
        plistlib.dump(info, f, fmt=plistlib.FMT_BINARY)
else:
    print("warning: app profile without iCloud; signing without it (no \"Sync with iCloud\")")
sign(app, "app", APP_EXTRA)

work = tempfile.mkdtemp()
os.makedirs(os.path.join(work, "Payload"))
subprocess.run(["ditto", app, os.path.join(work, "Payload", os.path.basename(app))], check=True)
subprocess.run(["bash", "-c", f'cd "{work}" && zip -qry "{os.path.abspath(out)}" Payload'], check=True)
print("ipa", out)
