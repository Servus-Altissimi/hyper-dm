local H = ::HyperDM;
local pass = 0;
local fail = 0;

function Smoke(name, ok) {
	if (ok)
		pass++;
	else {
		fail++;
		printl("[HyperDM smoke] FAIL " + name);
	}
}

function Has(obj, names) {
	local missing = [];
	foreach (n in names) {
		try { obj[n]; } catch (e) { missing.append(n); }
	}
	return missing;
}

local bots = [];
local p = null;
while ((p = Entities.FindByClassname(p, "player")) != null)
	if (p.IsAlive())
		bots.append(p);
Smoke("two live players", bots.len() >= 2);
local a = bots[0];
local b = bots[1];

local missing = Has(a, [ "IsValid", "IsAlive", "GetTeam", "GetMoveType", "entindex", "GetFlags", "GetOrigin", "GetAbsVelocity",
                         "SetAbsVelocity", "EyeAngles", "GetHealth", "SetHealth", "TakeDamage", "SetGravity", "SetFriction",
                         "IsPlayer", "GetOwner", "SetOwner", "SetAbsAngles", "KeyValueFromString", "AcceptInput",
                         "ValidateScriptScope", "GetScriptScope", "Kill", "GetMoveParent" ]);
Smoke("player methods, missing: " + missing.len() + " " + (missing.len() > 0 ? missing[0] : ""), missing.len() == 0);
missing = Has(getroottable(), [ "SpawnEntityFromTable", "AddThinkToEnt", "GetPlayerFromUserID", "EmitSoundOn", "ScreenFade",
                                "ScreenShake", "EntFireByHandle", "TraceLineEx", "IsPlayerABot", "PrecacheSound", "PrecacheModel",
                                "Convars", "NetProps", "__CollectGameEventCallbacks" ]);
Smoke("globals, missing: " + missing.len() + " " + (missing.len() > 0 ? missing[0] : ""), missing.len() == 0);

Smoke("tick running", fabs(Time() - H.LastTick) < 0.5);
local ticks = 0;
local t = null;
while ((t = Entities.FindByName(t, "hyperdm_tick")) != null)
	ticks++;
Smoke("one tick entity, found " + ticks, ticks == 1);
Smoke("hud entity", H.Hud != null && H.Hud.IsValid());
Smoke("speed applied, lag " + H.GetLag(a), H.GetLag(a) >= H.BaseSpeed - 0.01);
local teamplay = null;
try { teamplay = Convars.GetBool("mp_teamplay"); } catch (e) { teamplay = "throws " + e; }
Smoke("teamplay readable: " + teamplay, typeof teamplay == "bool");

local trace = { start = a.GetOrigin() + Vector(0, 0, 36), end = a.GetOrigin() + Vector(0, 0, -200), ignore = a, mask = 33570827 };
TraceLineEx(trace);
Smoke("trace hits floor", trace.hit);

local origin = a.GetOrigin();
b.SetAbsOrigin(origin + Vector(50, 0, 0));
local sa = H.StateOf(a);
local before = b.GetHealth() + NetProps.GetPropInt(b, "m_ArmorValue");
sa.kick = true;
sa.kickDir = Vector(1, 0, 0);
sa.hits = {};
sa.parried = {};
sa.kickLaunch = false;
H.KickCheck(a, sa);
local after = b.GetHealth() + NetProps.GetPropInt(b, "m_ArmorValue");
Smoke("kick damages, " + before + " to " + after, after < before);
Smoke("kick launches, vx " + b.GetAbsVelocity().x, b.GetAbsVelocity().x > 100.0);
Smoke("kicker bounces", !sa.kick && a.GetAbsVelocity().z > 100.0);

b.SetAbsOrigin(origin + Vector(50, 0, 0));
b.SetHealth(20);
H.StartReel(b, H.StateOf(b));
local health = a.GetHealth();
sa.move = "dash";
sa.moveDir = Vector(1, 0, 0);
sa.hits = {};
sa.parried = {};
local shocks = H.Shocks.len();
H.MoveCheck(a, sa);
H.EndMove(a, sa);
Smoke("glory kills", !b.IsAlive());
Smoke("glory heals, " + health + " to " + a.GetHealth(), a.GetHealth() > health);
Smoke("death shockwave queued", H.Shocks.len() > shocks);

local rocket = SpawnEntityFromTable("rpg_missile", { origin = origin + Vector(0, 0, 120) });
Smoke("rocket spawned", rocket != null && rocket.IsValid());
if (rocket != null && rocket.IsValid()) {
	H.Deflect(a, rocket, "rpg_missile", Vector(1, 0, 0));
	Smoke("rocket owned", rocket.GetOwner() == a);
	Smoke("rocket sent, vx " + rocket.GetAbsVelocity().x, rocket.GetAbsVelocity().x >= H.ParryMin - 1.0);
	rocket.Kill();
}

H.Scored(a);
H.Scored(a);
H.Scored(a);
Smoke("hyper", H.Hyper(sa, Time()));
Smoke("trail on player", sa.trail != null && sa.trail.IsValid() && sa.trail.GetMoveParent() == a);

printl("[HyperDM smoke] " + pass + " passed, " + fail + " failed");
