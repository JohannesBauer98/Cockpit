"""Render the iPhone screen catalog in English and German and write an offline gallery."""
import argparse
from hashlib import sha256
from html import escape
from pathlib import Path
import plistlib
import re
import struct
import subprocess
import time
from uuid import UUID, uuid4

from .toolchain import disposable_simulator, verify_app
from .. import ROOT
from ..toolchain import macos_sdk, swift_environment, swiftpm_command


def mac_renderer():
    common = swiftpm_command("build", macos_sdk()) + ["--configuration", "debug"]
    env = swift_environment()
    subprocess.run(common + ["--product", "CockpitPhonePreview"], check=True, env=env, cwd=ROOT)
    location = subprocess.check_output(common + ["--show-bin-path"], env=env, cwd=ROOT, text=True)
    return Path(location.strip().splitlines()[-1]) / "CockpitPhonePreview"


def simctl(*args, check=True, quiet=False):
    return subprocess.run(["xcrun", "simctl", *map(str, args)], check=check,
                          stdout=subprocess.DEVNULL if quiet else None,
                          stderr=subprocess.DEVNULL if quiet else None)


def capture_simulator(device, app, folder, scenes, languages):
    if not app or not (app / "Info.plist").is_file():
        raise SystemExit("Pass the built simulator .app with --app.")
    with (app / "Info.plist").open("rb") as info:
        bundle_id = plistlib.load(info).get("CFBundleIdentifier")
    if not bundle_id:
        raise SystemExit(f"The app bundle at {app} has no CFBundleIdentifier.")
    simctl("bootstatus", device, "-b")
    simctl("install", device, app)
    simctl("status_bar", device, "override", "--time", "9:41", "--dataNetwork", "wifi",
           "--wifiMode", "active", "--wifiBars", "3", "--cellularMode", "active", "--cellularBars",
           "4", "--batteryState", "discharging", "--batteryLevel", "100")
    container = Path(subprocess.check_output(
        ["xcrun", "simctl", "get_app_container", device, bundle_id, "data"], text=True).strip())
    command = container / "tmp/cockpit-capture-command"
    pending = command.with_suffix(".tmp")
    ready = container / "tmp/cockpit-capture-ready"
    try:
        for language in languages:
            target = folder / language
            target.mkdir(parents=True, exist_ok=True)
            command.unlink(missing_ok=True)
            ready.unlink(missing_ok=True)
            simctl("launch", "--terminate-running-process", device, bundle_id, "--phone-capture",
                   "-interfaceLanguage", language, "-AppleLanguages", f"({language})",
                   "-AppleLocale", "de_DE" if language == "de" else "en_GB")
            for scene in scenes:
                token = str(uuid4())
                pending.write_text(f"{token} {scene}", encoding="utf-8")
                pending.replace(command)
                deadline = time.monotonic() + 25
                while time.monotonic() < deadline:
                    if ready.is_file():
                        reply = ready.read_text(encoding="utf-8")
                        if reply == token:
                            break
                        if reply.startswith(token + " "):
                            raise RuntimeError(f"{scene}: {reply[len(token) + 1:]}")
                    time.sleep(0.12)
                else:
                    raise RuntimeError(f"The app did not render {scene} ({language}).")
                simctl("io", device, "screenshot", target / f"{scene}.png", quiet=True)
                print(f"{language}/{scene}.png", flush=True)
    finally:
        for file in (command, pending, ready):
            file.unlink(missing_ok=True)
        simctl("status_bar", device, "clear", check=False, quiet=True)


def gallery(folder, scenes, languages, simulator):
    title = "Cockpit · iPhone"
    evidence = ("Captured from the app running in Apple’s iOS Simulator." if simulator else
                "Rendered from the SwiftUI source on macOS at iPhone size. System controls differ on iOS.")
    sections = []
    for language in languages:
        seen = {}
        images = []
        for scene in scenes:
            relative = f"{language}/{scene}.png"
            data = (folder / relative).read_bytes()
            if (len(data) < 45 or not data.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR")
                    or not data.endswith(b"IEND\xae\x42\x60\x82")):
                raise ValueError(f"Expected a complete PNG at {relative}")
            width, height = struct.unpack_from(">II", data, 16)
            if not (width > 0 and height > 0) or simulator and width >= height:
                raise ValueError(f"Unexpected screenshot dimensions at {relative}: {width}×{height}")
            digest = sha256(data).hexdigest()
            if digest in seen:
                print(f"Review identical captures: {seen[digest]} and {relative}", flush=True)
            seen[digest] = relative
            caption = escape(scene.replace("-", " ").title())
            images.append(f'<figure><a href="{relative}"><img loading="lazy" src="{relative}" '
                          f'alt="{caption} ({language})"></a><figcaption>{caption}</figcaption></figure>')
        sections.append(f'<section id="{language}"><h2>{language.upper()} · {len(scenes)} screens</h2>'
                        f'<div class="grid">{"".join(images)}</div></section>')
    links = " · ".join(f'<a href="#{lang}">{lang.upper()}</a>' for lang in languages)
    (folder / "index.html").write_text(f'''<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>{title}</title>
<style>
  *{{box-sizing:border-box}} body{{background:#f0f3ee;color:#132b27;font:16px system-ui;margin:0;padding:32px}}
  h1{{margin:0;font-size:44px}} h2{{margin-top:36px}} a{{color:#205e52}}
  .grid{{display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:22px}}
  figure{{background:#fff;border-radius:18px;margin:0;padding:12px;box-shadow:0 3px 14px #132b2712}}
  img{{width:100%;height:auto;border-radius:12px;display:block;background:#ecefed}}
  figcaption{{font-weight:650;padding:10px 4px 2px}}
</style>
<h1>{title}</h1><p>{escape(evidence)} Synthetic portfolio data.</p><nav>{links}</nav>
{"".join(sections)}</html>
''', encoding="utf-8")
    print(f"Gallery: {folder / 'index.html'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / ".local/phone-gallery")
    devices = parser.add_mutually_exclusive_group()
    devices.add_argument("--simulator", type=UUID, help="UDID of a dedicated iPhone simulator")
    devices.add_argument("--create", action="store_true", help="Create and remove a disposable iPhone simulator")
    parser.add_argument("--app", type=Path, help="Path to the simulator .app; defaults to the debug build")
    parser.add_argument("--language", action="append", choices=["de", "en"])
    parser.add_argument("--scene", action="append", help="Capture only the selected screen")
    parser.add_argument("--renderer", type=Path, help="Reuse an already built CockpitPhonePreview")
    args = parser.parse_args()
    simulator = bool(args.simulator or args.create)
    scenes = args.scene
    if scenes and (len(scenes) != len(set(scenes)) or not all(re.fullmatch(r"[a-z][a-z-]*", s) for s in scenes)):
        parser.error("Choose distinct scene IDs.")
    # The simulator app validates each explicit scene via its debug capture protocol.
    # Only the macOS preview and the full gallery need the renderer's scene catalog.
    if not simulator or not scenes:
        binary = args.renderer.resolve() if args.renderer else mac_renderer()
        available = subprocess.check_output([binary, "--list-scenes"], text=True).splitlines()
        scenes = scenes or available
        if not set(scenes).issubset(available):
            parser.error("Choose scene IDs from CockpitPhonePreview --list-scenes.")
    languages = args.language or ["de", "en"]
    folder = args.output.resolve()
    if simulator:
        app = args.app.resolve() if args.app else verify_app("iphonesimulator")
        with disposable_simulator(args.simulator) as device:
            capture_simulator(device, app, folder, scenes, languages)
    else:
        for language in languages:
            subprocess.run([binary, ROOT / "src/reference/fixtures/synthetic.xml", folder / language, language, *scenes],
                           check=True, cwd=ROOT)
    gallery(folder, scenes, languages, simulator)
