local pass = 0;
local fail = 0;

function HyperSmoke(name, ok) {
	if (ok)
		pass++;
	else {
		fail++;
		printl("[HyperDM hyper smoke] FAIL " + name);
	}
}

local H = ::HyperDM;
local bots = [];
foreach (p in H.Players())
	if (p.IsAlive() && p.GetTeam() > 1)
		bots.append(p);
HyperSmoke("players " + bots.len(), bots.len() >= 2);
local a = bots[0];
local b = bots[1];
local yaw = a.EyeAngles().y;
local fwd = Vector(cos(yaw * 0.0174533), sin(yaw * 0.0174533), 0);

NetProps.SetPropFloat(a, "m_HL2Local.m_flSuitPower", 10.0);
::HyperMotion.Refill();
HyperSmoke("suit refilled " + NetProps.GetPropFloat(a, "m_HL2Local.m_flSuitPower"), NetProps.GetPropFloat(a, "m_HL2Local.m_flSuitPower") == ::HyperMotion.SuitMax);
HyperSmoke("air accelerate", Convars.GetStr("sv_airaccelerate") == "30");

local s = ::HyperIce.StateOf(a);
s.meter = ::HyperIce.MeterMax;
local spot = a.GetOrigin() + fwd * 120 + Vector(0, 0, 400);
local block = ::HyperIce.Place(a, s, spot, QAngle(0, yaw, 0), Time());
HyperSmoke("ice placed", block != null && block.IsValid());
if (block != null && block.IsValid()) {
	local centre = block.GetCenter();
	local shot = { start = centre - fwd * 80, end = centre + fwd * 80, mask = 1174421507 };
	TraceLineEx(shot);
	HyperSmoke("ice stops shots", shot.hit && shot.enthit == block);
	local hull = { start = centre - fwd * 80 - Vector(0, 0, 20), end = centre + fwd * 80 - Vector(0, 0, 20),
	               hullmin = Vector(-16, -16, 0), hullmax = Vector(16, 16, 72), mask = 33636363 };
	TraceHull(hull);
	HyperSmoke("ice stops players", hull.hit && hull.enthit == block);
	local name = "hyperdm_smoke_ice";
	block.KeyValueFromString("targetname", name);
	local hurt = SpawnEntityFromTable("point_hurt", { origin = centre, DamageTarget = name, DamageRadius = 0, Damage = 20, DamageType = 2, DamageDelay = 0.2 });
	::HyperSmokeIce <- { block = block, id = block.entindex(), hurt = hurt, a = a };
	hurt.AcceptInput("TurnOn", "", a, a);
	EntFireByHandle(hurt, "RunScriptCode", "::HyperSmokeChip()", 0.25, null, null);
}

function HyperSmokeChip() {
	local x = ::HyperSmokeIce;
	local chipped = !x.block.IsValid() || (x.id in ::HyperIce.Blocks && ::HyperIce.Blocks[x.id].hp < ::HyperIce.Health);
	printl("[HyperDM hyper smoke] " + (chipped ? "ok" : "FAIL") + " ice chipped by engine damage");
	EntFireByHandle(x.hurt, "RunScriptCode", "::HyperSmokeShatter()", 1.2, null, null);
}

function HyperSmokeShatter() {
	local x = ::HyperSmokeIce;
	printl("[HyperDM hyper smoke] " + (!x.block.IsValid() ? "ok" : "FAIL") + " ice shattered by engine damage");
	x.hurt.Kill();
}

local loose = ::HyperIce.Place(a, s, spot + Vector(0, 140, 0), QAngle(0, yaw, 0), Time());
HyperSmoke("ice loosened", loose != null && ::HyperIce.Loosen(loose));
if (loose != null && loose.IsValid())
	::HyperIce.Shatter(loose, false);

::HyperIce.Beam(a, s, true, a.GetOrigin() + fwd * 200);
HyperSmoke("beam built", s.beam != null && s.beam.IsValid());
::HyperIce.Beam(a, s, false, null);

local t = ::HyperIce.StateOf(b);
t.frost = 1.0;
t.frozenUntil = Time() + 0.5;
::HyperIce.Lag(b, t, Time());
HyperSmoke("frozen lag " + NetProps.GetPropFloat(b, "m_flLaggedMovementValue"), NetProps.GetPropFloat(b, "m_flLaggedMovementValue") < 0.5);
t.frost = 0.0;
t.frozenUntil = 0.0;
::HyperIce.Lag(b, t, Time());
HyperSmoke("lag restored", fabs(NetProps.GetPropFloat(b, "m_flLaggedMovementValue") - t.engineLag) < 0.01);

local D = ::HyperDirector;
D.Start_lowgrav(Time());
HyperSmoke("event cvar saved", "sv_gravity" in D.Saved);
D.Stop_lowgrav();
D.Start_blackout(Time());
HyperSmoke("blackout fog", Entities.FindByName(null, "hyperdm_blackout") != null);
D.Stop_blackout();
HyperSmoke("landings " + D.Landings().len(), D.Landings().len() > 0);
D.Start_canister(Time());
HyperSmoke("canisters fired", D.Spawned.len() > 0);
D.Stop_canister();
D.Start_citadel(Time());
D.Stop_citadel();

::HyperBounty.Mark(a);
HyperSmoke("bounty marker", ::HyperBounty.Marker != null && ::HyperBounty.Marker.IsValid());
::HyperBounty.Unmark();

printl("[HyperDM hyper smoke] " + pass + " passed, " + fail + " failed");
