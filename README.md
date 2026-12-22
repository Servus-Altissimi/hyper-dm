# Hyper Deathmatch

Server-side VScript (Squirrel) mods for Half-Life 2: Deathmatch. Players join with a stock client. This branch, `enhanced`, is HL2DM run the way its players keep asking for: Team Deathmatch filled with honestly labelled bots, spawn protection, hitsounds, a death recap and chat commands, with weapons, maps, movement and the gravity gun left vanilla. The `hyper` branch builds an over-the-top mode on top of it. `docs/design.md` has the research and the design behind both.

## Features

| feature | what it does | knobs (`hyperdm_<feature>.nut`) |
|---|---|---|
| bots | Team Deathmatch filled to 8 players with bots named `[BOT] Kleiner` and so on; each human who joins replaces a bot. Bots join once a human is on, since an empty server hibernates and drops them, and they join one every 4 s, since many bots joining at once crash the stock server | `Fill`, `Prefix`, `Names`, `Difficulty`, `WaitForHumans`, `RampEvery` |
| spawn | 2 s of spawn protection (translucent, ended early by firing); humans spawn at the team spawn point farthest from enemies and out of their sight | `Guard`, `GuardAlpha`, `Safe`, `SafeBots`, `SeenPenalty`, `Margin` |
| feedback | hitsound and kill sound for the attacker; a death recap: killer, weapon, their health and armour left, the damage you dealt them | `HitSound`, `KillSound`, `HitGap`, `Recap` |
| chat | `!help`, `!fov 75 to 110`, `!model <name>` or `!model list`, `!rtv` and a map vote by chatting a number; a welcome line, a tip on each of the first 3 deaths, an `fps_max` warning | `FovMin`, `FovMax`, `Maps`, `VoteRatio`, `VoteTime`, `Tips`, `FpsMax` |
| clarity | short trails on crossbow bolts, rockets and grenades; a team-coloured arrow over every player in Team Deathmatch, depth-tested so it never shows through walls | `Trails`, `Markers`, `TeamColors` |
| balance | the stunstick deals 10 extra damage per hit: it hits for 40 and swings half as fast as the crowbar (25), so this brings its kill time in line | `Bonus` |

Server owners can override any knob without editing the mod: put a `scripts/vscripts/hyperdm_local.nut` in any `custom/` folder, for example `::HyperBots.Fill = 12;`. It loads after the features and before they start.

## Server

```
python3 -m tools run                         install the mod and start srcds on the LAN address, port 27015, restarting after crashes
python3 -m tools run --map dm_overwatch --port 27016 --players 12 --dev
python3 -m tools send "changelevel dm_runoff"   a console command over RCON (--port for another server)
python3 -m tools smoke --port 27050           run tests/game/*.nut on a live server and print the results
python3 -m tools crashtest [--stock]          kill a bot every 5 s until the server crashes, 5 runs, on port 27030
python3 -m tools soak [--stock] [--minutes 10] [--bots 8]   let bots fight and count crashes and kills
python3 -m tools install | uninstall
python3 -m tools test                        compile every script and run the unit suite
```

`HL2DM` is the dedicated server's folder (app 232370), `~/servers/hl2dm` unless set. Install it with `steamcmd +force_install_dir ~/servers/hl2dm +login anonymous +app_update 232370 validate +quit`. `addon/cfg/hyperdm_server.cfg` holds the server settings, `hyperdm_mapcycle.txt` the map cycle; the RCON password is generated into `run/rcon_password`.

## Known engine limits

- HL2DM's own bots crash the server now and then (`Behavior<CHL2MPBot>::Update`), on deaths and when bots are added or kicked; the stock server does it too. With 8 bots joining Team Deathmatch at once the stock server crashed every 8 to 9 seconds; the ramp brings that down to a few crashes at fill time. `tools run` restarts the server within seconds.
- `sv_infinite_aux_power` is a cheat cvar, so it cannot be set on a normal server.
- Gun damage is built in: the `sk_plr_dmg_*` cvars do nothing and there is no damage hook, so damage can only be raised, never lowered.
- An empty server hibernates and drops its bots; they return when someone joins.

## Code

`addon/scripts/vscripts/mapspawn.nut` loads `hyperdm.nut`, the core: the tick, player helpers, HUD text and the feature registry. Each feature is one file with its knobs at the top and registers itself with `::HyperDM.Register`. Tests: `tests/test_enhanced.nut` against the mock in `tests/mock.nut`, and `tests/game/hyperdm_smoke.nut` on a live server.
