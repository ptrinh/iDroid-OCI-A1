#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Preferences a macOS root gets from the container's environment, written before it boots.

mac-prefs.py ROOT STATE [screensaver-off] [motion] [wallpaper] [storage]

screensaver-off  No screen saver, for the user and at the login window. macOS's default one
                 plays an aerial film after some minutes without input; with no GPU and no
                 video decoder on the host that is VTDecoderXPCService at 0.9 of a core and
                 gpu-host at 0.7, for as long as nobody touches the desktop.
motion           Reduce Motion and no window, Dock or Finder animations.
wallpaper        One colour for the desktop (IDROID_MAC_WALLPAPER=#RRGGBB) in place of the
                 picture: nothing to decode or scale, and flat areas cost a remote viewer
                 next to nothing.
storage          Deletes apps, fonts, language data, unused wallpapers and logs from the root.
                 Not undone by taking the word away: only a reinstall brings them back.

Each is written once per root (a stamp in System/Library/Caches/idroid), so a later choice in
System Settings stays.
"""
import glob
import os
import plistlib
import re
import sys

USER = "darwin"
DEFAULT_UUID = "6B0E3C9A-1D27-4F2A-9C11-D27A00000001"
UUID = re.compile(r"[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}")


def merge(path, values):
    doc = {}
    try:
        with open(path, "rb") as f:
            doc = plistlib.load(f) or {}
    except FileNotFoundError:
        pass
    doc.update(values)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".idroid"
    with open(tmp, "wb") as f:
        plistlib.dump(doc, f, fmt=plistlib.FMT_BINARY)
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def host_uuids(prefs, state):
    found = {DEFAULT_UUID}
    try:
        with open(os.path.join(state, "device-identity.applied")) as f:
            found.update(w for w in f.read().upper().split() if UUID.fullmatch(w))
    except OSError:
        pass
    for p in glob.glob(os.path.join(prefs, "ByHost", "*.plist")):
        m = UUID.search(os.path.basename(p).upper())
        if m:
            found.add(m.group(0))
    return sorted(found)


def screensaver_off(root, state, prefs):
    for u in host_uuids(prefs, state):
        merge(os.path.join(prefs, "ByHost", f"com.apple.screensaver.{u}.plist"), {"idleTime": 0})
    merge(os.path.join(root, "Library/Preferences/com.apple.screensaver.plist"),
          {"loginWindowIdleTime": 0})
    os.chmod(os.path.join(root, "Library/Preferences/com.apple.screensaver.plist"), 0o644)


def motion(root, state, prefs):
    merge(os.path.join(prefs, "com.apple.universalaccess.plist"), {"reduceMotion": True})
    merge(os.path.join(prefs, "com.apple.Accessibility.plist"), {"ReduceMotionEnabled": 1})
    merge(os.path.join(prefs, ".GlobalPreferences.plist"), {
        "NSAutomaticWindowAnimationsEnabled": False,
        "NSWindowResizeTime": 0.001,
        "NSScrollAnimationEnabled": False,
    })
    merge(os.path.join(prefs, "com.apple.dock.plist"),
          {"launchanim": False, "expose-animation-duration": 0.1, "mineffect": "scale"})
    merge(os.path.join(prefs, "com.apple.finder.plist"), {"DisableAllAnimations": True})


STORAGE_APPS = [
    "Books", "Chess", "Clock", "Contacts", "Calendar", "FaceTime", "FindMy", "Freeform", "Home",
    "Image Playground", "iPhone Mirroring", "Mail", "Maps", "Messages", "Music", "News", "Notes",
    "Photo Booth", "Photos", "Podcasts", "Reminders", "Siri", "Stickies", "Stocks",
    "Time Machine", "Tips", "TV", "VoiceMemos", "Weather", "Automator", "Dictionary",
    "Image Capture", "QuickTime Player", "Journal",
]
STORAGE_UTILITIES = [
    "AirPort Utility", "Bluetooth File Exchange", "Boot Camp Assistant", "Grapher",
    "Migration Assistant", "VoiceOver Utility", "Audio MIDI Setup", "ColorSync Utility",
    "Digital Color Meter", "Print Center", "Script Editor", "Screen Sharing",
]
STORAGE_ASSETS = ["UAF_Siri_Understanding", "UAF_Siri_PlatformAssets", "SpotlightResources",
                  "TTSAXResourceModelAssets", "ContextKit"]
# Resources of frameworks whose code is in the dyld cache: picture and speech analysis
# models, Siri's interface, slideshows, ringtones, VoiceOver. AvatarKitContent is not here:
# the login window draws the account's picture from it, and without it SecurityAgent dies
# there and nobody can sign in.
STORAGE_FRAMEWORKS = ["MediaAnalysis", "CoreSceneUnderstanding", "CVNLP", "TextToSpeechMauiSupport",
                      "TuriCore", "CoreHandwriting", "VisualIntelligence", "SiriUI",
                      "Slideshows", "ToneLibrary", "ScreenReader"]
# The installer's seed of the Data volume (fwprep copies it once, at install), Siri's flow
# plugins, and Automator's actions (its app goes too).
STORAGE_SYSTEM = ["Templates/Data", "Assistant/FlowDelegatePlugins", "Automator"]
STORAGE_LOGS = ["private/var/db/diagnostics", "private/var/db/uuidtext", "private/var/db/analyticsd",
                "private/var/db/powerlog", "private/var/db/systemstats", "private/var/log/asl"]


# Supplemental fonts over 1 MB that stay: Arial, Times and the Chinese families.
KEPT_FONTS = ("Arial", "Times", "Songti", "STSong", "Kaiti", "STKaiti", "STFangsong", "STHeiti",
              "STXihei", "PingFang", "Baoli", "Hannotate", "HanziPen", "Hei", "Lantinghei",
              "Libian", "Weibei", "Xingkai", "Yuanti", "Yuppy", "Wawati", "Apple LiGothic",
              "Apple LiSung", "BiauKai", "LiHei", "LiSong", "LingWai", "SimSong", "华文", "儷")


def tree_bytes(path):
    if os.path.islink(path) or not os.path.isdir(path):
        try:
            return os.lstat(path).st_blocks * 512
        except OSError:
            return 0
    total = 0
    for base, dirs, files in os.walk(path):
        for n in files + dirs:
            try:
                total += os.lstat(os.path.join(base, n)).st_blocks * 512
            except OSError:
                pass
    return total


def storage(root, state, prefs):
    """Deletes apps, fonts and language data from the root for good: only a reinstall of
    macOS brings them back. Kept: Safari, App Store, System Settings, Preview, TextEdit,
    Calculator, Terminal, Activity Monitor, Disk Utility, Console, Shortcuts, Passwords,
    Apple Color Emoji, Arial, Times, Chinese fonts, the wallpaper in use, and the
    English, Vietnamese and Chinese language data."""
    import shutil
    doomed = []
    apps = os.path.join(root, "System/Applications")
    doomed += [os.path.join(apps, a + ".app") for a in STORAGE_APPS]
    doomed += [os.path.join(apps, "Utilities", a + ".app") for a in STORAGE_UTILITIES]
    lib = os.path.join(root, "System/Library")
    doomed += [os.path.join(lib, "AssetsV2", "com_apple_MobileAsset_" + a) for a in STORAGE_ASSETS]
    for b in glob.glob(os.path.join(lib, "LinguisticData", "RequiredAssets_*.bundle")):
        name = os.path.basename(b)
        if not name.startswith(("RequiredAssets_en", "RequiredAssets_vi", "RequiredAssets_zh")):
            doomed.append(b)
    fonts = os.path.join(lib, "Fonts")
    for f in glob.glob(os.path.join(fonts, "Supplemental", "*")):
        name = os.path.basename(f)
        if os.path.isfile(f) and os.path.getsize(f) > 1 << 20 and not name.startswith(KEPT_FONTS):
            doomed.append(f)
    for pat in ("Hiragino*", "ヒラギノ*", "AppleSDGothicNeo.ttc",
                "DecoTypeNastaleeqUrdu.ttc", "AquaKana.ttc", "ZitherIndia.otf"):
        doomed += glob.glob(os.path.join(fonts, pat))
    doomed += [os.path.join(lib, "PrivateFrameworks", f + ".framework") for f in STORAGE_FRAMEWORKS]
    doomed += [os.path.join(lib, d) for d in STORAGE_SYSTEM]
    for w in glob.glob(os.path.join(lib, "Desktop Pictures", "*")):
        if os.path.isfile(w) and os.path.getsize(w) > 1 << 20 and w.endswith((".heic", ".jpg", ".madesktop")):
            doomed.append(w)
    for w in glob.glob(os.path.join(lib, "Desktop Pictures", ".wallpapers", "*")):
        if os.path.basename(w) != "Sonoma Horizon":
            doomed.append(w)
    for d in STORAGE_LOGS:
        doomed += glob.glob(os.path.join(root, d, "*"))
    freed = gone = 0
    for path in doomed:
        if not os.path.lexists(path):
            continue
        freed += tree_bytes(path)
        if os.path.isdir(path) and not os.path.islink(path):
            shutil.rmtree(path, ignore_errors=True)
        else:
            os.unlink(path)
        gone += 1
    print(f"[idroid] storage trim: {gone} items removed, {freed / 1e9:.2f} GB")


def solid_png(rgb, size=64) -> bytes:
    import struct
    import zlib

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))
    row = b"\0" + bytes(rgb) * size
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(row * size, 9)) + chunk(b"IEND", b""))


def wallpaper(root, state, prefs):
    """The desktop picture becomes one colour (IDROID_MAC_WALLPAPER, "#RRGGBB"): a small PNG
    in /Library/Desktop Pictures that the wallpaper store's choices are pointed at. Returns
    False, to be tried again at the next start, while macOS has not made its store yet."""
    colour = os.environ.get("IDROID_MAC_WALLPAPER", "").strip().lstrip("#")
    if not re.fullmatch(r"[0-9A-Fa-f]{6}", colour):
        sys.exit("mac-prefs: IDROID_MAC_WALLPAPER must be #RRGGBB")
    index = os.path.join(os.path.dirname(prefs), "Application Support/com.apple.wallpaper/Store/Index.plist")
    try:
        with open(index, "rb") as f:
            doc = plistlib.load(f)
    except FileNotFoundError:
        return False
    rel = "Library/Desktop Pictures/iDroid Solid.png"
    picture = os.path.join(root, rel)
    os.makedirs(os.path.dirname(picture), exist_ok=True)
    with open(picture, "wb") as f:
        f.write(solid_png(bytes.fromhex(colour)))
    os.chmod(picture, 0o644)
    config = plistlib.dumps({"type": "imageFile", "url": {"relative": "file:///" + rel.replace(" ", "%20")}},
                            fmt=plistlib.FMT_BINARY)
    choice = {"Provider": "com.apple.wallpaper.choice.image", "Files": [], "Configuration": config}

    def repoint(node):
        if isinstance(node, dict):
            if isinstance(node.get("Choices"), list):
                node["Choices"] = [dict(choice)]
            for v in node.values():
                repoint(v)
        elif isinstance(node, list):
            for v in node:
                repoint(v)
    repoint(doc)
    tmp = index + ".idroid"
    with open(tmp, "wb") as f:
        plistlib.dump(doc, f, fmt=plistlib.FMT_BINARY)
    os.chmod(tmp, 0o600)
    os.replace(tmp, index)


def account(root, state, prefs):
    """The account and the Mac's name, from the environment, written at every start:
    IDROID_MAC_FULL_NAME (the name the login window and the menus show; the short name and
    the home folder stay "darwin"), IDROID_MAC_PASSWORD (login and sudo password; the hint
    that gives the default one away goes with it) and IDROID_MAC_COMPUTER_NAME (Sharing's
    computer name; its letters, digits and hyphens make the local host name)."""
    import hashlib
    full = os.environ.get("IDROID_MAC_FULL_NAME", "").strip()
    password = os.environ.get("IDROID_MAC_PASSWORD", "")
    computer = os.environ.get("IDROID_MAC_COMPUTER_NAME", "").strip()
    done = []
    if full or password:
        record = os.path.join(root, "private/var/db/dslocal/nodes/Default/users", USER + ".plist")
        try:
            with open(record, "rb") as f:
                user = plistlib.load(f)
        except FileNotFoundError:
            return False
        before = plistlib.dumps(user, fmt=plistlib.FMT_BINARY)
        if full:
            user["realname"] = [full]
        if password:
            shadow = {}
            for blob in user.get("ShadowHashData", []):
                try:
                    shadow = plistlib.loads(blob).get("SALTED-SHA512-PBKDF2", {})
                except Exception:
                    shadow = {}
            salt, rounds = shadow.get("salt"), shadow.get("iterations")
            have = shadow.get("entropy")
            if not (salt and rounds and have and
                    hashlib.pbkdf2_hmac("sha512", password.encode(), salt, rounds, len(have)) == have):
                salt, rounds = os.urandom(32), 40000
                entropy = hashlib.pbkdf2_hmac("sha512", password.encode(), salt, rounds, 128)
                user["ShadowHashData"] = [plistlib.dumps(
                    {"SALTED-SHA512-PBKDF2": {"entropy": entropy, "iterations": rounds, "salt": salt}},
                    fmt=plistlib.FMT_BINARY)]
                user["passwd"] = ["********"]
                user["authentication_authority"] = [
                    ";ShadowHash;HASHLIST:<SALTED-SHA512-PBKDF2,SRP-RFC5054-4096-SHA512-PBKDF2>"]
                done.append("password")
            if user.get("hint"):
                user["hint"] = [""]
        if plistlib.dumps(user, fmt=plistlib.FMT_BINARY) != before:
            tmp = record + ".idroid"
            with open(tmp, "wb") as f:
                plistlib.dump(user, f, fmt=plistlib.FMT_BINARY)
            os.chmod(tmp, 0o600)
            os.replace(tmp, record)
            if full:
                done.append("full name")
    if computer:
        local = re.sub(r"[^A-Za-z0-9-]+", "-", computer).strip("-")[:63] or "Mac"
        path = os.path.join(root, "Library/Preferences/SystemConfiguration/preferences.plist")
        try:
            with open(path, "rb") as f:
                doc = plistlib.load(f)
        except (FileNotFoundError, plistlib.InvalidFileException):
            doc = {}
        system = doc.setdefault("System", {})
        names = system.setdefault("System", {})
        hosts = system.setdefault("Network", {}).setdefault("HostNames", {})
        if names.get("ComputerName") != computer or hosts.get("LocalHostName") != local:
            names["ComputerName"] = computer
            names["ComputerNameEncoding"] = 0x08000100   # UTF-8
            names["HostName"] = local
            hosts["LocalHostName"] = local
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as f:
                plistlib.dump(doc, f)
            done.append("computer name")
    if done:
        print("[idroid] macOS account step: " + ", ".join(done) + " set")


STEPS = {"screensaver-off": screensaver_off, "motion": motion, "storage": storage,
         "wallpaper": wallpaper, "account": account}
# Steps that follow the environment at every start, so they are not stamped.
EVERY_START = {"account"}


def main(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    root, state, wanted = argv[1], argv[2], argv[3:]
    home = os.path.join(root, "Users", USER)
    if not os.path.isdir(home):
        return  # no user yet: the next start writes them
    prefs = os.path.join(home, "Library/Preferences")
    stamps = os.path.join(root, "System/Library/Caches/idroid")
    for name in wanted:
        if name not in STEPS:
            sys.exit(f"mac-prefs: unknown step {name!r}")
        if name in EVERY_START:
            STEPS[name](root, state, prefs)
            continue
        stamp = os.path.join(stamps, f"mac-prefs-{name}.version")
        if os.path.exists(stamp):
            continue
        if STEPS[name](root, state, prefs) is False:
            continue
        os.makedirs(stamps, exist_ok=True)
        with open(stamp, "w") as f:
            f.write("1\n")
        print(f"[idroid] macOS preference step applied: {name}")


if __name__ == "__main__":
    main(sys.argv)
