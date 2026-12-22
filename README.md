# Hyper Deathmatch

A Half-Life 2: Deathmatch server mod in VScript (Squirrel) that brings the
Hyper Dead 4 Lyfe movement kit and its gimmicks to deathmatch. Server side
only: players join with a stock client.

## Moves
All moves share one stamina bar (100, regen 30/s after 0.6 s), shown at the
bottom of the screen.

| input | move |
|---|---|
| double tap forward, or `+alt2` | dash (20); heavy shoulder charge when standing still (35); slide when crouched (15) |
| the same in the air | flying kick (25): 55 damage and a launch, a hit refunds it and bounces you back |
| jump in the air | double jump (15) |
| hold forward along a wall in the air | wall run (drains stamina), jump to wall jump |
| kick within 0.35 s of a wall run | wall kick: 1.5x speed, 2x damage |
| double tap left or right | side dive (30) with 0.25 s of invulnerability |

A dash, slide, charge or kick that passes a rocket, SMG grenade, frag
grenade, crossbow bolt or combine ball knocks it back where you look and
makes it yours.

## Gimmicks
- **Momentum:** base speed 1.1x, +20% after 4 s of running, +5% per kill (up
  to 6, for 10 s). A kill refunds 20 stamina.
- **HYPER:** 3 kills within 6 s gives 5 s of 1.3x speed, triple regen, a
  full bar, endless kicks and a trail.
- **Glory kill:** a player hurt to 25 health or less reels and sparks for
  3 s. A dash, charge, slide or kick finishes them: a blast that hurts and
  throws everyone near, 25 health (up to 150) and a full bar for you.
- **Death shockwave:** every death sends three rings 450u out from the body,
  throwing and hurting whoever stands in them.

## Server
```
python3 -m tools run              install the mod and start srcds (dm_lockdown, LAN address, port 27015)
python3 -m tools run --map dm_overwatch --port 27016 --players 12 --bots 4
python3 -m tools send "changelevel dm_runoff"   a console command over RCON
python3 -m tools smoke            run tests/game/hyperdm_smoke.nut on the live server (needs 2 players or bots)
python3 -m tools install          copy addon/ into the server's hl2mp/custom/hyperdm
python3 -m tools uninstall
python3 -m tools test             compile every script and run the unit suite
```
`HL2DM` is the dedicated server's folder (app 232370), `~/servers/hl2dm`
unless set. Install it with
`steamcmd +force_install_dir ~/servers/hl2dm +login anonymous +app_update 232370 validate +quit`.
`addon/cfg/hyperdm_server.cfg` holds the server settings and
`hyperdm_mapcycle.txt` the map cycle. The RCON password is generated into
`run/rcon_password`.

`run` restarts the server when it crashes. HL2DM's own bots crash the
server now and then after bot deaths (`Behavior<CHL2MPBot>::Update`, the stock
server without this mod does it too), so `--bots` is for practice.

Players bind the dash key with `bind mouse4 +alt2`; double tapping forward
works without a bind.

## Code
`addon/scripts/vscripts/mapspawn.nut` loads `hyperdm.nut` (knobs, state,
input, stamina, speed, events and the tick), which includes
`hyperdm_moves.nut` (dash, slide, charge, kick, double jump, dive, parry),
`hyperdm_wall.nut` (wall run and wall jump) and `hyperdm_fx.nut` (kills,
HYPER, glory kills, shockwaves, the HUD). Knobs sit at the top of
`hyperdm.nut`.
