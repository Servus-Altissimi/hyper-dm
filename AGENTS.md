# Agents

Hyper Lyfe Deathmatch: a Half-Life 2: Deathmatch overhaul in VScript (Squirrel)
that runs on the server only. See `README.md` for what it is and
`docs/features.md` for each feature and its knobs.

## Layout
- `addon/scripts/vscripts/hyperdm_<feature>.nut`: one feature each. `hyperdm.nut`
  is the core, `mapspawn.nut` the loader.
- `addon/scripts/weapon_*.txt`: the game's weapon scripts with other numbers.
- `tools/`: build, server, test and asset code (`python3 -m tools`). `tools/vrad`
  bakes the light of the relit maps.
- `tests/`: `test_*.nut` run against the mock of the game API in `mock.nut`,
  `tests/game` runs on a live server.
- `run/`: everything built or downloaded. Never commit it.

## Commands
```
python3 -m tools test       must pass before any change is done
python3 -m tools run        install and start a server
python3 -m tools smoke --port 27050
```
The tests need `sq` (Squirrel 3.1) and Python 3.

## Rules
- Everything has to work for a stock client. What only the pack can show needs
  a plain version for everyone else.
- A feature registers with `::HyperDM.Register` and keeps its knobs at the top
  of its table. A changed knob or behaviour also changes `docs/features.md`.
- `hyperdm_puddles.nut`, `hyperdm_showers.nut` and `hyperdm_windows.nut` are
  written by `tools/puddles.py`, `tools/rain.py` and `tools/shafts.py`. Change
  the tool, not the file.
- Players keep what they once downloaded: a changed download needs a new name,
  a changed map a new number.
- No comments in code. Same-line braces (`function X::f() {`). No em or en
  dashes anywhere.
- Balance numbers come from playtesting. Do not change them on reasoning from
  the source.

## Engine notes
- An empty server hibernates and drops its bots.
- `sv_infinite_aux_power` is a cheat cvar and cannot be set on a normal server.
- `sk_plr_dmg_*` do nothing; damage is in the weapon scripts.
- Many bots joining at once crash the stock server, so they join one at a time.
- The maps ship without navigation meshes; the ones in `addon/maps` are ours.
