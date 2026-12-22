# Hyper Deathmatch

Server-side VScript (Squirrel) mods for Half-Life 2: Deathmatch. Players join with a stock client. This branch, `hyper`, is an over-the-top Team Deathmatch built on `enhanced` (HL2DM run the way its players keep asking for: labelled bots, spawn protection, hitsounds, a death recap, chat commands). `docs/design.md` has the research and the design behind both.

## Hyper

| feature | what it does | knobs (`hyperdm_<feature>.nut`) |
|---|---|---|
| ice | The stunstick is the **Ice Gun** from the cancelled Episode Three. Primary fire projects a blue beam and builds ice blocks where it lands; secondary builds a ramp of ice from your feet toward where you look, and keeps extruding while you move, so you can ride it across gaps. The beam on an enemy frosts them: slowed, tinted blue, 6 damage a second, then frozen solid for 1.2 s, and the next hit on a frozen player lands twice. Ice meter 100, 8 per block, refills after 0.5 s. Ice is translucent ice-blue barriers: walls stand 112 wide and 49 tall, ramp pieces lie flat as planks. Each piece has 80 health against real weapons, melts after 10 s, cap 24 per player | `Range`, `Cost`, `Refill`, `Health`, `Life`, `Cap`, `FreezeRate`, `FrozenTime` |
| grav | The gravity gun shoves enemies (650 force, 10 damage), launches you off any surface you punt within 128 units, and pulls ice blocks loose so it can throw them | `PuntForce`, `PuntDamage`, `JumpForce`, `JumpCooldown` |
| motion | Endless sprint (suit power refilled every tick), sprint speed 380, air acceleration 30; your own rockets and grenades heal back 75% of their damage and throw you further, for rocket and grenade jumps | `Cvars`, `EndlessSprint`, `SelfHeal`, `SelfKnock` |
| director | Every 90 s (first after 60 s) Overwatch announces one 20 s event in its own voice: supply drop (headcrab canisters crash in and leave health, armour and a power weapon), low gravity, citadel surge (gravity gun punts hit for 35, twice as hard and twice as far; the real super gravity gun is a cheat cvar) or blackout (dense dark fog, flashlights on) | `Every`, `Warn`, `Last`, `Events` |
| bounty | Overwatch calls out 3, 5 and 8 kill streaks and their end; the frag leader carries a glowing bounty marker (line of sight only) worth an extra frag, full health and armour; players 5 frags behind the leader heal back 20% of damage | `Streaks`, `MinLead`, `BountyFrags`, `CatchupGap`, `CatchupShare` |

## Enhanced features (inherited)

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
