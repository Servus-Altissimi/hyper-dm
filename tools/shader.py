import os
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "art/shaders"
COMPILER = Path(__file__).with_name("shader.c")
PS_2_B = 0xFFFF0201
END = 0xFFFFFFFF
MATERIAL = '''"screenspace_general"
{
	"$pixshader" "hyperdm_%s_ps20"
	"$basetexture" "%s"
	"$texture1" "_rt_SmallFB0"
	"$linearread_basetexture" "1"
	"$linearread_texture1" "1"
	"$linearwrite" "1"
	"$x360appchooser" "1"
	"$ignorez" "1"
%s}
'''
# Asks the game for a copy of the frame as it is when this is drawn.
FRESH = '''	"$copyalpha" "1"
	"$fresh" "32768"
	"Proxies"
	{
		"Equals" { "srcVar1" "$fresh" "resultVar" "$flags2" }
		"CurrentTime" { "resultVar" "$c0_w" }
	}
'''
# In the order of the registers in art/shaders/post.hlsl.
POST = {"sharpness": 0.15, "vignette": 0.14, "grain": 0.012, "time": 0}
UNPACKED = 1 << 31


def compiler(folder):
    """Wine's own shader compiler behind a small program."""
    out = folder / "compile"
    subprocess.run(["winegcc", "-m64", "-o", out, COMPILER], check=True)
    return out.with_suffix(".exe")


def compile(tool, source):
    out = source.with_suffix(".o")
    done = subprocess.run(["wine", tool, source.name, out.name, "ps_2_b"], cwd=source.parent, capture_output=True, text=True, env=os.environ | {"WINEDEBUG": "-all", "DISPLAY": ""})
    if not out.exists():
        raise RuntimeError(f"{source.name}: {done.stderr}")
    code = out.read_bytes()
    return struct.pack("<I", PS_2_B) + code[4:]


def wrap(code):
    """One pixel shader as the game's file of one combination, not packed."""
    block = struct.pack("<II", 0, len(code)) + code
    start = 28 + 16 + 4
    head = struct.pack("<iiiIIII", 6, 1, 1, 0, 0, 2, 0)
    table = struct.pack("<IIII", 0, start, END, start + 4 + len(block) + 4) + struct.pack("<I", 0)
    return head + table + struct.pack("<I", UNPACKED | len(block)) + block + struct.pack("<I", END)


def material(name, extra="", texture="_rt_FullFrameFB"):
    return MATERIAL % (name, texture, extra)


def post(values=POST):
    knobs = "".join(f'\t"$c{i // 4}_{"xyzw"[i % 4]}" "{float(value)}"\n' for i, value in enumerate(values.values()))
    return material("post", knobs + FRESH)


def build(pack):
    out = pack / "shaders/fxc"
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        folder = Path(folder)
        tool = compiler(folder)
        for path in ART.iterdir():
            (folder / path.name).write_bytes(path.read_bytes())
        for path in sorted(ART.glob("*.hlsl")):
            (out / f"hyperdm_{path.stem}_ps20b.vcs").write_bytes(wrap(compile(tool, folder / path.name)))
    # Takes the place of the plain picture in addon/materials that everyone else downloads.
    (pack / "materials/hyperdm/screen2").mkdir(parents=True, exist_ok=True)
    (pack / "materials/hyperdm/screen2/picture.vmt").write_text(post())
