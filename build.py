"""Package the mod for extraction into the game's root directory."""
from pathlib import Path
import re
import zipfile

root = Path(__file__).resolve().parent
folder = Path("DS/Binaries/Win64/ue4ss/Mods/FirstPersonPOV")
mod = root / "mod" / folder
script = mod / "Scripts/main.lua"
version = re.search(r'local VERSION = "([\d.]+)"', script.read_text(encoding="utf-8"))[1]
dist = root / "dist"
dist.mkdir(exist_ok=True)
out = dist / f"DragonSword-FirstPersonPOV-{version}.zip"
files = {
    "Scripts/main.lua": script,
    "enabled.txt": mod / "enabled.txt",
    "settings.txt": mod / "settings.txt",
    "README.md": root / "README.md",
    "LICENSE.txt": root / "LICENSE",
}

# The installed preset and built-in fallbacks should give the same view.
source = script.read_text(encoding="utf-8").split("local Config = {", 1)[1].split("}", 1)[0]
defaults = dict(re.findall(r'^\s*(\w+)\s*=\s*"?([\w.-]+)"?,', source, re.M))
preset = (mod / "settings.txt").read_text(encoding="utf-8")
values = dict(re.findall(r'^(\w+)\s*=\s*([\w.-]+)', preset, re.M))
if not defaults or values != defaults:
    raise SystemExit("settings.txt and the Lua defaults differ")
if preset.splitlines()[0] != f"# FirstPersonPOV {version}":
    raise SystemExit("settings.txt version does not match the script")

with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for name, path in files.items():
        z.write(path, (folder / name).as_posix())
with zipfile.ZipFile(out) as z:
    assert z.testzip() is None
    for name, path in files.items():
        assert z.read((folder / name).as_posix()) == path.read_bytes()
print(f"Verified {out.name}")
