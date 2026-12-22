"""Sign both installers and feeds with the project's Sparkle key."""
import json
import os
import plistlib
import subprocess
from email.utils import formatdate
from pathlib import Path
from xml.etree import ElementTree as ET

info = plistlib.loads(Path("App/Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
tag = "v" + version
if tag != os.environ["GITHUB_REF_NAME"]:
    raise SystemExit("Tag must match Info.plist")
base = f"https://github.com/xuyanggao81-gif/naiwa-notch/releases/download/{tag}/"
key = os.environ.pop("SPARKLE_PRIVATE_KEY").strip().encode() + b"\n"
site = Path("build/site")
site.mkdir(exist_ok=True)
dist = Path("build/dist")
mac = dist / "Naifrog-universal.dmg"
windows = dist / "Naifrog-Windows-x64.exe"
tool = "build/sparkle/bin/sign_update"

def sign(path):
    args = [tool, "--ed-key-file", "-"]
    signature = subprocess.check_output(args + ["-p", path], input=key).decode().strip()
    verify = args + ["--verify", path]
    if path.suffix != ".xml":
        verify.append(signature)
    subprocess.run(verify, input=key, check=True)
    return signature

feed = site / "windows.json"
feed.write_text(json.dumps(dict(Version=version, Signature=sign(windows))))
(site / "windows.json.sig").write_text(sign(feed))
rss = ET.Element("rss", {"version": "2.0", "xmlns:sparkle": "http://www.andymatuschak.org/xml-namespaces/sparkle"})
channel = ET.SubElement(rss, "channel")
ET.SubElement(channel, "title").text = "Naifrog"
ET.SubElement(channel, "sparkle:bundleIdentifier").text = info["CFBundleIdentifier"]
item = ET.SubElement(channel, "item")
for name, value in {
    "title": "Naifrog " + tag,
    "sparkle:version": info["CFBundleVersion"],
    "sparkle:shortVersionString": version,
    "sparkle:minimumSystemVersion": info["LSMinimumSystemVersion"],
    "pubDate": formatdate(usegmt=True),
    "description": Path("build/notes.md").read_text()
}.items():
    ET.SubElement(item, name).text = value
item.find("description").set("sparkle:format", "plain-text")
ET.SubElement(item, "enclosure", {"url": base + mac.name, "length": str(mac.stat().st_size),
              "type": "application/octet-stream", "sparkle:edSignature": sign(mac)})
xml = site / "appcast.xml"
ET.indent(rss)
ET.ElementTree(rss).write(xml, encoding="utf-8", xml_declaration=True)
sign(xml)
