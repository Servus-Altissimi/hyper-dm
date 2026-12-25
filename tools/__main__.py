import argparse
import bz2
import hashlib
import os
import secrets
import shutil
import socket
import statistics
import struct
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from tools import assets as asset_files
from tools import dials, footprint, order, pack, rain, rays, relief, sign, slot
from tools.bundle import bundle, pictures

ROOT = Path(__file__).resolve().parent.parent
ADDON = ROOT / "addon"
RUN = ROOT / "run"
GAME = Path(os.environ.get("HL2DM", Path.home() / "servers/hl2dm"))
TARGET = GAME / "hl2mp/custom/hyperdm"
FX = GAME / "hl2mp/custom/hyperdm_fx"
CLIENT = Path(os.environ.get("HL2DM_CLIENT", Path.home() / ".steam/steam/steamapps/common/Half-Life 2 Deathmatch"))
PUBLISHED = ROOT / "host/published.txt"
DOWNLOADS = "http://hyperlyfe.hs.vc/dl"
# 12 against 12; the bot manager always keeps one slot free for a human.
SLOTS = 25
SQ = os.environ.get("SQ", "sq")
# hyper_<name of the stock map><version>
MAPS = (ADDON / "cfg/hyperdm_mapcycle.txt").read_text().split()
# Hundreds of small files download slowly one by one, so they go inside the maps. Anything larger downloads once for all maps.
LOOSE = 100_000


def needed(custom):
    """What a player without the pack lacks, by its path in the game."""
    files = {name: custom / "hyperdm" / name for name in asset_files.downloads()}
    if pack.PACK.exists():
        files = {name: custom / "hyperdm_fx" / name for name in pack.needs()} | files
    return files


def place(custom):
    """Puts the mod, the pack and the maps in a custom folder. Returns what a player without the pack downloads, by its path in the game."""
    mod, fx = custom / "hyperdm", custom / "hyperdm_fx"
    for folder in (mod, fx):
        if folder.exists():
            shutil.rmtree(folder)
    shutil.copytree(ADDON, mod, ignore=shutil.ignore_patterns("*.nav"))
    (mod / "maps").mkdir(exist_ok=True)
    if pack.PACK.exists():
        shutil.copytree(pack.PACK, fx)
        # The server times and numbers animations, so it goes by the guns every player has.
        for name in order.stock():
            (fx / name).unlink(missing_ok=True)
    files = needed(custom)
    # The relief of walls is shared by the maps, so it stays outside them whatever its size. The footprint, the beams, the dials and the sign came after the maps were out.
    loose = {name: path for name, path in files.items() if path.stat().st_size >= LOOSE or name.endswith("_n.vtf") or name.startswith((footprint.NAME, rays.NAME, dials.NAME, dials.HOME, sign.NAME, sign.HOME))}
    inside = {name: path.read_bytes() for name, path in files.items() if name not in loose}
    inside |= slot.files()
    maps = {}
    for name in MAPS:
        spot = name.removeprefix("hyper_").rstrip("0123456789")
        stock = f"dm_{spot}"
        lit = RUN / f"maps/{stock}.bsp"
        source = lit if lit.exists() else GAME / f"hl2mp/maps/{stock}.bsp"
        out = mod / f"maps/{name}.bsp"
        wet = rain.files() if spot in rain.MAPS else {}
        body = bundle(source.read_bytes(), name, inside | wet | {f"maps/{name}_particles.txt": pack.manifest(p for p in wet if p.endswith(".pcf")).encode()})
        out.write_bytes(body)
        shutil.copyfile(ADDON / f"maps/{stock}.nav", out.with_suffix(".nav"))
        # Files download one by one, so a map asks only for the walls it has.
        walls = pictures(body, relief.BUMPS)
        out.with_suffix(".res").write_text(asset_files.res(path for path in loose if path in walls or not path.startswith(f"materials/{relief.BUMPS}/")))
        maps[f"maps/{name}.bsp"] = out
    return maps | loose


def install(_args):
    place(TARGET.parent)
    print(f"installed {TARGET}")


def squeeze(job):
    source, out = job
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(bz2.compress(source.read_bytes()))


def print_of(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()[:16]


def stale(files):
    """Downloads that changed since they were published under the same name. Players keep the first one they got."""
    then = dict(reversed(line.split(" ", 1)) for line in PUBLISHED.read_text().splitlines())
    return [name for name, path in files.items() if then.get(name, print_of(path)) != print_of(path)]


def public(_args):
    """Builds the public server's mod in run/public, and in run/public/dl the files its players download."""
    if unknown := [name for name in MAPS if name not in (ADDON / "scripts/vscripts/hyperdm_chat.nut").read_text()]:
        sys.exit("the votes in hyperdm_chat.nut miss " + ", ".join(unknown))
    out = RUN / "public"
    if out.exists():
        shutil.rmtree(out)
    custom = out / "hl2mp/custom"
    files = place(custom)
    if white := [name for name, path in needed(custom).items() if name.endswith(".vmt") and "$pixshader" in path.read_text()]:
        sys.exit("needs a shader, which the game does not download:\n" + "\n".join(white))
    if old := stale(files):
        sys.exit("changed under a name players already have, so rename these, and for a map raise the number in hyperdm_mapcycle.txt:\n" + "\n".join(old))
    (out / "published.txt").write_text("".join(f"{print_of(path)} {name}\n" for name, path in sorted(files.items())))
    config = custom / "hyperdm/cfg/hyperdm_server.cfg"
    config.write_text(config.read_text().replace('sv_downloadurl ""', f'sv_downloadurl "{DOWNLOADS}"'))
    with ThreadPoolExecutor() as pool:
        list(pool.map(squeeze, [(source, out / "dl" / f"{name}.bz2") for name, source in files.items()]))
    print(f"built {out}: {len(files)} downloads, {sum(f.stat().st_size for f in (out / 'dl').rglob('*.bz2')) / 1e6:.1f} MB")


def build_pack(_args):
    pack.build()


def client(_args):
    out = CLIENT / "hl2mp/custom/hyperdm_fx"
    if out.exists():
        shutil.rmtree(out)
    shutil.copytree(pack.PACK, out)
    (out / "cfg").mkdir(exist_ok=True)
    shutil.copyfile(ROOT / "client/autoexec.cfg", out / "cfg/autoexec.cfg")
    print(f"installed {out}")


def assets(args):
    for path in asset_files.build(args.only):
        print(f"built {path.relative_to(ROOT)}")


def uninstall(_args):
    for folder in (TARGET, FX):
        if folder.exists():
            shutil.rmtree(folder)
    print(f"removed {TARGET}")


def lan_ip():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.connect(("192.0.2.1", 9))
        return s.getsockname()[0]


def command(ip, port, players, game_map, dev, extra=(), insecure=False):
    cmd = [str(GAME / "srcds_linux64"), "-game", "hl2mp", "-console", "-norestart", "-condebug",
           "+ip", ip, "-port", str(port), "+maxplayers", str(players),
           "+exec", "hyperdm_server", *extra,
           # The engine resets some settings after +exec; this one runs at every map start.
           "+servercfgfile", "hyperdm_match.cfg",
           "+rcon_password", password(), "+map", game_map]
    if dev:
        cmd.insert(5, "-dev")
    if insecure:
        cmd.insert(5, "-insecure")
    return cmd


def cvars(pairs):
    extra = []
    for pair in pairs or []:
        name, _, value = pair.partition("=")
        extra += [f"+{name}", value]
    return tuple(extra)


def environment():
    return dict(os.environ, LD_LIBRARY_PATH=f"{GAME / 'bin/linux64'}:{GAME}")


def run(args):
    install(args)
    with open(TARGET / "cfg/hyperdm_match.cfg", "a") as f:
        for pair in args.cvar or []:
            name, _, value = pair.partition("=")
            f.write(f'{name} "{value}"\n')
    ip = args.ip or lan_ip()
    print(f"server at {ip}:{args.port}", flush=True)
    cmd = command(ip, args.port, args.players, args.map, args.dev, cvars(args.cvar), args.insecure)
    while True:
        proc = subprocess.Popen(cmd, env=environment(), cwd=GAME)
        try:
            add_bots(args.port, proc, args.bots)
            code = proc.wait()
        except KeyboardInterrupt:
            proc.terminate()
            proc.wait()
            return
        if code == 0:
            return
        print(f"server exited with {code}, restarting", flush=True)
        time.sleep(2)


def password():
    path = RUN / "rcon_password"
    if not path.exists():
        RUN.mkdir(exist_ok=True)
        path.write_text(secrets.token_hex(12))
        path.chmod(0o600)
    return path.read_text().strip()


def packet(sock, kind, body, ident=1):
    data = struct.pack("<ii", ident, kind) + body.encode() + b"\0\0"
    sock.sendall(struct.pack("<i", len(data)) + data)


def receive(sock):
    size = struct.unpack("<i", read(sock, 4))[0]
    data = read(sock, size)
    ident, kind = struct.unpack("<ii", data[:8])
    return ident, kind, data[8:-2].decode(errors="replace")


def read(sock, n):
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise ConnectionError("server closed the rcon connection")
        buf += chunk
    return buf


def rcon(port, line):
    with socket.create_connection((lan_ip(), port), timeout=10) as sock:
        packet(sock, 3, password())
        while True:
            ident, kind, _ = receive(sock)
            if kind == 2:
                break
        if ident == -1:
            sys.exit("rcon password rejected")
        packet(sock, 2, line, 2)
        packet(sock, 0, "", 3)
        out = []
        while True:
            ident, _, body = receive(sock)
            if ident == 3:
                return "".join(out)
            out.append(body)


def send(args):
    print(rcon(args.port, " ".join(args.command)), end="")


def smoke(args):
    log = GAME / "hl2mp/console.log"
    offset = log.stat().st_size if log.exists() else 0
    for path in sorted((ROOT / "tests/game").glob("*.nut")):
        shutil.copy(path, TARGET / "scripts/vscripts" / path.name)
        rcon(args.port, f"script_execute {path.stem}")
    time.sleep(3)
    with open(log, errors="replace") as f:
        f.seek(offset)
        lines = [line.rstrip() for line in f if "smoke]" in line]
    print("\n".join(dict.fromkeys(lines)) if lines else f"no smoke output in {log}")


def add_bots(port, proc, count):
    if count > 0 and ready(port, proc, 90):
        for _ in range(count):
            rcon(port, "hl2mp_bot_add")


def ready(port, proc, wait):
    until = time.time() + wait
    while time.time() < until and proc.poll() is None:
        try:
            rcon(port, "echo ready")
            return True
        except OSError:
            time.sleep(1)
    return False


def crashtest(args):
    if args.port == 27015:
        sys.exit("crashtest needs a spare port, 27015 is the play server")
    kill_dir = GAME / "hl2mp/custom/zz_crashtest/scripts/vscripts"
    kill_dir.mkdir(parents=True, exist_ok=True)
    (kill_dir / "hyperdm_crashkill.nut").write_text(KILL_SCRIPT)
    (kill_dir / "hyperdm_local.nut").write_text("::HyperBots.WaitForHumans = false;\n")
    aside = GAME / "hyperdm.crashtest"
    if aside.exists() and not TARGET.exists():
        aside.rename(TARGET)
    if args.stock and TARGET.exists():
        TARGET.rename(aside)
    elif not args.stock:
        install(args)
    RUN.mkdir(exist_ok=True)
    results = []
    try:
        for i in range(1, args.runs + 1):
            cmd = command(lan_ip(), args.port, SLOTS, args.map, False, (STOCK_TDM if args.stock else ()) + cvars(args.cvar))
            name = "stock" if args.stock else "mod"
            with open(RUN / f"crashtest_{name}_{i}.log", "w") as out:
                proc = subprocess.Popen(cmd, env=environment(), cwd=GAME, stdout=out, stderr=subprocess.STDOUT)
                kills = 0
                crashed = False
                misses = 0
                if not ready(args.port, proc, 90):
                    print(f"run {i}: server never answered", flush=True)
                    proc.kill()
                    proc.wait()
                    continue
                add_bots(args.port, proc, 1)
                time.sleep(15)
                while kills < args.kills and not crashed:
                    try:
                        rcon(args.port, "script_execute hyperdm_crashkill")
                        kills += 1
                        misses = 0
                    except OSError:
                        misses += 1
                        if misses >= 3:
                            crashed = True
                            break
                    for _ in range(5):
                        time.sleep(1)
                        if proc.poll() is not None:
                            crashed = True
                            break
                state = "hung after" if crashed and proc.poll() is None else ("crashed after" if crashed else "survived")
                print(f"run {i}: {state} {kills} kills", flush=True)
                results.append(kills)
                proc.terminate()
                try:
                    proc.wait(5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
    finally:
        if aside.exists():
            aside.rename(TARGET)
        shutil.rmtree(GAME / "hl2mp/custom/zz_crashtest")
    if results:
        print(f"median {statistics.median(results)} of {sorted(results)}", flush=True)


def soak(args):
    if args.port == 27015:
        sys.exit("soak needs a spare port, 27015 is the play server")
    aside = GAME / "hyperdm.crashtest"
    if aside.exists() and not TARGET.exists():
        aside.rename(TARGET)
    local = GAME / "hl2mp/custom/zz_soak/scripts/vscripts"
    local.mkdir(parents=True, exist_ok=True)
    (local / "hyperdm_local.nut").write_text(f"::HyperBots.WaitForHumans = false;\n::HyperBots.Fill = {args.bots};\n"
                                             "if (\"HyperSupply\" in getroottable()) {\n\t::HyperSupply.NeedHumans = false;\n}\n")
    if args.stock and TARGET.exists():
        TARGET.rename(aside)
    elif not args.stock:
        install(args)
    extra = (STOCK_TDM + ("+hl2mp_bot_quota", str(args.bots)) if args.stock else ()) + cvars(args.cvar)
    cmd = command(lan_ip(), args.port, SLOTS, args.map, False, extra)
    name = "stock" if args.stock else "mod"
    log = RUN / f"soak_{name}_{args.port}.log"
    deadline = time.time() + args.minutes * 60
    crashes = 0
    try:
        with open(log, "w") as out:
            while time.time() < deadline:
                proc = subprocess.Popen(cmd, env=environment(), cwd=GAME, stdout=out, stderr=subprocess.STDOUT)
                if ready(args.port, proc, 90):
                    add_bots(args.port, proc, 1)
                while proc.poll() is None and time.time() < deadline:
                    time.sleep(1)
                if proc.poll() is None:
                    proc.terminate()
                    try:
                        proc.wait(5)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait()
                    break
                crashes += 1
                print(f"crash {crashes} at {args.minutes * 60 - (deadline - time.time()):.0f} s", flush=True)
    finally:
        if aside.exists():
            aside.rename(TARGET)
        shutil.rmtree(GAME / "hl2mp/custom/zz_soak")
    kills = sum(1 for line in open(log, errors="replace") if '" killed "' in line)
    print(f"{name}: {crashes} crashes and {kills} kills in {args.minutes} min", flush=True)


STOCK_TDM = ("+mp_teamplay", "1", "+hl2mp_bot_quota_mode", "fill", "+hl2mp_bot_quota", "8", "+hl2mp_bot_join_after_player", "0")

KILL_SCRIPT = """local p = null;
while ((p = Entities.FindByClassname(p, "player")) != null)
	if (p.IsAlive()) {
		p.TakeDamage(500, 0, null);
		break;
	}
"""


def test(_args):
    failed = 0
    for path in sorted((ADDON / "scripts/vscripts").glob("*.nut")):
        out = subprocess.run([SQ, "-c", "-o", os.devnull, str(path)], capture_output=True, text=True)
        if out.returncode != 0 or "error" in (out.stdout + out.stderr).lower():
            print(f"FAIL {path.name}: {(out.stdout + out.stderr).strip()}")
            failed += 1
    for path in (ROOT / "addon").rglob("*"):
        if path.is_file() and path.suffix in (".nut", ".cfg", ".txt", ".md"):
            text = path.read_text()
            if "\u2014" in text or "\u2013" in text:
                print(f"FAIL {path.name}: em or en dash")
                failed += 1
    suites = sorted((ROOT / "tests").glob("test_*.nut"))
    for suite in suites:
        out = subprocess.run([SQ, str(suite)], capture_output=True, text=True, cwd=ROOT / "tests")
        text = out.stdout + out.stderr
        if out.returncode != 0 or "FAIL" in text or "ERROR" in text:
            print(f"FAIL {suite.name}:\n{text.strip()}")
            failed += 1
        else:
            print(f"ok   {suite.name}: {text.strip().splitlines()[-1] if text.strip() else ''}")
    print("all passed" if failed == 0 else f"{failed} failed")
    sys.exit(1 if failed else 0)


def main():
    parser = argparse.ArgumentParser(prog="python3 -m tools")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("install").set_defaults(func=install)
    sub.add_parser("public").set_defaults(func=public)
    sub.add_parser("uninstall").set_defaults(func=uninstall)
    sub.add_parser("pack").set_defaults(func=build_pack)
    sub.add_parser("client").set_defaults(func=client)
    sub.add_parser("test").set_defaults(func=test)
    p = sub.add_parser("assets")
    p.add_argument("only", nargs="*")
    p.set_defaults(func=assets)
    p = sub.add_parser("smoke")
    p.add_argument("--port", type=int, default=27015)
    p.set_defaults(func=smoke)
    p = sub.add_parser("crashtest")
    p.add_argument("--port", type=int, default=27030)
    p.add_argument("--map", default=MAPS[0])
    p.add_argument("--kills", type=int, default=30)
    p.add_argument("--runs", type=int, default=5)
    p.add_argument("--stock", action="store_true")
    p.add_argument("--cvar", action="append", metavar="NAME=VALUE", help="extra server cvar, repeatable")
    p.set_defaults(func=crashtest)
    p = sub.add_parser("soak")
    p.add_argument("--port", type=int, default=27030)
    p.add_argument("--map", default=MAPS[0])
    p.add_argument("--minutes", type=float, default=10)
    p.add_argument("--bots", type=int, default=24)
    p.add_argument("--stock", action="store_true")
    p.add_argument("--cvar", action="append", metavar="NAME=VALUE", help="extra server cvar, repeatable")
    p.set_defaults(func=soak)
    p = sub.add_parser("run")
    p.add_argument("--map", default=MAPS[0])
    p.add_argument("--ip", help="address to bind, the LAN address by default")
    p.add_argument("--port", type=int, default=27015)
    p.add_argument("--players", type=int, default=SLOTS)
    p.add_argument("--bots", type=int, default=0)
    p.add_argument("--dev", action="store_true")
    p.add_argument("--insecure", action="store_true", help="no VAC, so a client started outside Steam can join")
    p.add_argument("--cvar", action="append", metavar="NAME=VALUE", help="extra server cvar, repeatable")
    p.set_defaults(func=run)
    p = sub.add_parser("send")
    p.add_argument("--port", type=int, default=27015)
    p.add_argument("command", nargs="+")
    p.set_defaults(func=send)
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
