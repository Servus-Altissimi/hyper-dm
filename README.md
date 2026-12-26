<p align="center"><img src="art/logo/readme_logo.svg" alt="Hyper Lyfe Deathmatch" width="720"></p>
<p align="center"><a href="https://hyperlyfe.hs.vc"><img src="https://img.shields.io/badge/Hyper%20Lyfe-Website-1b2838?style=for-the-badge" alt="The Hyper Lyfe website"></a></p>

# Hyper Lyfe Deathmatch

Hyper Lyfe Deathmatch is a Half-Life 2: Deathmatch overhaul written in VScript.
It runs entirely on the server, so anyone can join with the stock game.

Two teams of six fight over the guns on the map. A gun that is taken does not
come back, and whoever dies drops what they carried, so weapons travel around
until a headcrab canister crashes in with new ones. The first canister
of a match brings one great gun, and everyone sees who has it through the walls.

The gravity gun is for everything: shove players, launch yourself off a wall,
or throw the last body at the next one. A match is won at 100 points, and it
ends with a look at the whole map from outside, starting at the worst pile of
bodies.

| great gun | fire | alt fire |
|---|---|---|
| tau cannon | five shots a second that bounce off walls | charge up and shoot through walls |
| gluon gun | a beam that bursts whoever it kills | |
| materializer | a ray that turns its kills into statues | lay a ribbon of matter and surf on it |
| portal gun | the blue portal | the orange one |

## Features
- **Movement:** sprint without tiring, dash sideways with a double tap, and
  jump on your own rockets and grenades.
- **Portals:** players, bullets, props, bodies, rockets and energy balls go
  through and keep their speed, and you can see through from any angle.
- **Bodies:** they stay on the map. Lift one with the gravity gun and it breaks
  apart on whatever you throw it at.
- **Stunstick:** hold the second trigger to charge it, let go to lunge.
- **Bots:** they fill both teams, carry `[BOT]` in their name and leave as
  people join.
- **Feedback:** a sound for a hit, a headshot and a kill, damage arcs, and a
  recap of who killed you and what health they had left.
- **Chat commands:** `!help`, `!fov`, `!model`, `!rtv`, `!team`, `!votekick`.
- **Models:** Hatsune Miku and an HECU grunt for the Combine, Kasane Teto and
  the first Gordon for the Resistance.

[`docs/features.md`](docs/features.md) describes every feature and its knobs.

## Layout
```
addon/               what the server loads: scripts, settings, navigation meshes, sounds
  scripts/vscripts/  the mod, one file per feature
art/                 sources of the logo, HUD, kill feed and shaders
client/              settings for your own game
host/                a Docker server and the website
tools/               build, run, test and asset generation (python3 -m tools)
tests/               unit suites, a mock of the game API and checks for a live server
```

`mapspawn.nut` loads `hyperdm.nut`, the core: the tick, player helpers and the
feature registry. Every feature registers itself with `::HyperDM.Register`.

## Requirements
- a Half-Life 2: Deathmatch dedicated server
- Python 3, numpy, scipy, Pillow and fontTools
- `sq`, the Squirrel 3.1 interpreter, for the tests
- for the graphics pack only: Wine, `rsvg-convert`, `potrace`, and g++ with
  Embree 4 to relight the maps

## Server
```
steamcmd +force_install_dir ~/servers/hl2dm +login anonymous +app_update 232370 validate +quit
python3 -m tools run              install the mod and start the server on port 27015
python3 -m tools send "status"    a console command over RCON
python3 -m tools install          only copy the mod into the server
python3 -m tools uninstall
```

`HL2DM` is the server's folder, `~/servers/hl2dm` unless set. The settings are in
`addon/cfg/hyperdm_server.cfg` and `hyperdm_match.cfg`, the maps in
`hyperdm_mapcycle.txt`. The RCON password is generated into `run/rcon_password`.

To change a knob without editing the mod, put `scripts/vscripts/hyperdm_local.nut`
in any folder under `custom/`:

```
::HyperBots.Fill = 16;
```

It loads after the features and before they start.

## Graphics pack
`python3 -m tools pack` builds the new guns, particles, HUD and relit maps into
`run/pack`. It takes them from the mods listed under Credits, which are not in
this repository; `tools/pack.py` has the folders it looks in at the top.
Without the pack the mod works, with the guns the game ships.

`python3 -m tools client` installs the pack into your own game, in
`hl2mp/custom/hyperdm_fx`. Delete that folder to undo it.

Two things to know when you change it:
- The game never downloads shaders. A material that needs one covers the screen
  in white for a stock client, so it has to stay out of `pack.needs()`.
- Players keep the first copy of a file they download. A changed file needs a
  new name, and a changed map a new number in `hyperdm_mapcycle.txt` and
  `HyperChat.Maps`. `python3 -m tools public` refuses to build otherwise.

## Tests
```
python3 -m tools test                  compile every script and run the unit suites
python3 -m tools smoke --port 27050    run tests/game on a live server
python3 -m tools soak --minutes 10     let bots fight and count crashes and kills
```

## Known engine limits
- The game's own bots crash the server now and then, mostly when many join at
  once. The mod adds one every two seconds, and `tools run` restarts the server.
- An empty server hibernates and drops its bots. They return when someone joins.
- The `sk_plr_dmg_*` cvars do nothing. Gun damage comes from
  `addon/scripts/weapon_*.txt`, which only the server needs.

## Credits
| what | who |
|---|---|
| Guns, particles | Half-Life 2: MMod, by Gunship Mark II, Fooltaurus and the HL2MMod team |
| Teto | model by arue, port by dewobedil |
| Miku | model by どっと, port by dewobedil, fixes by 8sianDude and SilverToaster |
| Tau cannon | Raising the Bar: Redux, by Val, Silent and Kris |
| Gluon gun | MMod Classic by silent-, texture by Ghost623671, off sound by KrIsCrEeP |
| Portal gun | Aperture Science Handheld Portal Device, Portal 2 version, by Brandonbine |
| AK47 | Improved HL2 Beta Weapons, by Deadly///Bullet.357UA |
| Organs | GibSplat 2, by Rama and GalaxyHighMarshal |
| Blood | Blood Pools Redux, Realistic Blood |
| Leaves | Improved Deciduous Textures, by Nuxandar |
| Projectile light | Dynamic Light (Projectiles), by Hds46 |
| Font | Poppins, by the Poppins Project Authors, under the OFL in `client/resource` |
| Everything else | Half-Life 2 and Half-Life, by Valve |
