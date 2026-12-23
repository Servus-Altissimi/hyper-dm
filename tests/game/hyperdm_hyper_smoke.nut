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
// The first place with open air all round, so that only the matter can be in the way.
local fwd = Vector(1, 0, 0);
local spot = null;
foreach (cls in [ "player", "info_player_*", "weapon_*", "item_*" ]) {
	local e = null;
	while (spot == null && (e = Entities.FindByClassname(e, cls)) != null)
		foreach (height in [ 400, 250, 120 ]) {
			local at = e.GetOrigin() + Vector(0, 0, height);
			local clear = true;
			foreach (side in [ 0, 300, -300 ]) {
				local by = at + Vector(0, side, 0);
				local air = { start = by - fwd * 90, end = by + fwd * 90, hullmin = Vector(-60, -60, -60), hullmax = Vector(60, 60, 60), mask = 33636363 };
				TraceHull(air);
				clear = clear && !("startsolid" in air) && air.fraction >= 1.0;
			}
			if (clear) {
				spot = at;
				break;
			}
		}
}
HyperSmoke("open air", spot != null);

NetProps.SetPropFloat(a, "m_HL2Local.m_flSuitPower", 10.0);
::HyperMotion.Refill();
HyperSmoke("suit refilled " + NetProps.GetPropFloat(a, "m_HL2Local.m_flSuitPower"), NetProps.GetPropFloat(a, "m_HL2Local.m_flSuitPower") == ::HyperMotion.SuitMax);
HyperSmoke("air accelerate", Convars.GetStr("sv_airaccelerate") == "30");

local M = ::HyperMatter;
local s = M.StateOf(a);
local up = Vector(0, 0, 1);
local st = M.NewStructure(a, Time());
local block = M.Place(a, s, st, spot, fwd, up, true, Time());
HyperSmoke("matter placed", block != null && block.IsValid());
if (block != null && block.IsValid()) {
	local centre = block.GetCenter();
	HyperSmoke("wall centred " + centre, (centre - spot).Length() < 4.0);
	local shot = { start = centre - fwd * 80, end = centre + fwd * 80, mask = 1174421507 };
	TraceLineEx(shot);
	HyperSmoke("matter stops shots", shot.hit && shot.enthit == block);
	local hull = { start = centre - fwd * 80 - Vector(0, 0, 20), end = centre + fwd * 80 - Vector(0, 0, 20),
	               hullmin = Vector(-16, -16, 0), hullmax = Vector(16, 16, 72), mask = 33636363 };
	TraceHull(hull);
	HyperSmoke("matter stops players", hull.hit && hull.enthit == block);
	local name = "hyperdm_smoke_matter";
	block.KeyValueFromString("targetname", name);
	local hurt = SpawnEntityFromTable("point_hurt", { origin = centre, DamageTarget = name, DamageRadius = 0, Damage = 20, DamageType = 2, DamageDelay = 0.2 });
	::HyperSmokeMatter <- { block = block, id = block.entindex(), hurt = hurt, a = a };
	hurt.AcceptInput("TurnOn", "", a, a);
	EntFireByHandle(hurt, "RunScriptCode", "::HyperSmokeChip()", 0.25, null, null);
}

function HyperSmokeChip() {
	local x = ::HyperSmokeMatter;
	local chipped = !x.block.IsValid() || (x.id in ::HyperMatter.Blocks && ::HyperMatter.Blocks[x.id].hp < ::HyperMatter.Health);
	printl("[HyperDM hyper smoke] " + (chipped ? "ok" : "FAIL") + " matter chipped by engine damage");
	EntFireByHandle(x.hurt, "RunScriptCode", "::HyperSmokeBreak()", 1.2, null, null);
}

function HyperSmokeBreak() {
	local x = ::HyperSmokeMatter;
	printl("[HyperDM hyper smoke] " + (!x.block.IsValid() ? "ok" : "FAIL") + " matter broken by engine damage");
	x.hurt.Kill();
}

local floor = M.NewStructure(a, Time());
local plank = M.Place(a, s, floor, spot + Vector(0, 300, 0), up, fwd, true, Time());
if (plank != null && plank.IsValid()) {
	local centre = spot + Vector(0, 300, 0);
	local drop = { start = centre + Vector(0, 0, 60), end = centre - Vector(0, 0, 60), mask = 1174421507 };
	TraceLineEx(drop);
	local rise = drop.pos.z - centre.z;
	HyperSmoke("plank lies flat " + rise, drop.hit && drop.enthit == plank && rise > 0.0 && rise < M.Thick * 0.5 + 3.0);
	local side = { start = centre - Vector(0, 0, 0) + M.Cross(fwd, up) * 80, end = centre, mask = 1174421507 };
	TraceLineEx(side);
	HyperSmoke("plank spans the width " + side.pos, side.hit && side.enthit == plank && (side.pos - centre).Length() > M.Width * 0.4);
}

local loose = M.Place(a, s, M.NewStructure(a, Time()), spot + Vector(0, -300, 0), fwd, up, true, Time());
HyperSmoke("gravity gun kept off matter", loose != null && loose.IsEFlagSet(1073741824));

M.Beam(a, s, a.GetOrigin() + fwd * 200);
HyperSmoke("beam built", s.beam != null && s.beam.beam.IsValid());
M.Beam(a, s, null);

local L = ::HyperLoot;
HyperSmoke("guns found " + L.Weapons(a).len(), L.Weapons(a).len() > 2);
L.Settle();
local gun = Entities.FindByClassname(null, "weapon_*");
HyperSmoke("guns never return", (NetProps.GetPropInt(gun, "m_spawnflags") & NO_RESPAWN) != 0);
local station = null;
foreach (cls in L.Chargers)
	station = station == null ? Entities.FindByClassname(null, cls) : station;
if (station != null)
	HyperSmoke("station charge readable", NetProps.HasProp(station, "m_iJuice"));
HyperSmoke("landing spot", ::HyperSupply.Landing() != null);
HyperSmoke("death view fields", NetProps.HasProp(a, "m_Local.m_iHideHUD"));

local drawn = ::HyperClarity.Draw(a, "canister", ::HyperClarity.WhiteSkin);
HyperSmoke("canister outline", drawn.outline.IsValid() && drawn.outline.GetModelName() == "models/hyperdm/outline_canister.mdl");
drawn.outline.Kill();

local P = ::HyperPrize;
HyperSmoke("great gun picked: " + P.Kind, P.Kind in P.Kinds);
HyperSmoke("waits for the canister", P.Home != null || P.Item == null && P.Holder == null);
local was = P.Kind;
foreach (name, kind in P.Kinds) {
	local weapon = SpawnEntityFromTable(kind.weapon, { origin = a.GetOrigin() + Vector(0, 0, 4000) });
	HyperSmoke(name + " has a gun", weapon != null && weapon.IsValid());
	if (weapon != null)
		weapon.Kill();
	if (P.Home != null)
		continue;
	P.Kind = name;
	P.Place(a.GetOrigin() + Vector(0, 0, 4000));
	HyperSmoke(name + " outline", P.Item.ents[1].GetModelName() == "models/hyperdm/outline_" + name + ".mdl");
	P.Clear();
}
P.Kind = was;
HyperSmoke("landing spots " + ::HyperSupply.Floors().len(), ::HyperSupply.Floors().len() > 4);

printl("[HyperDM hyper smoke] " + pass + " passed, " + fail + " failed");
