const SURF_ANYSKY = 6;

::HyperSupply <- {
	Id = "supply",
	// Seconds to the first drop, and from one drop to the next.
	First = [ 90.0, 150.0 ],
	Every = [ 180.0, 270.0 ],
	Warn = 8.0,
	NeedHumans = true,
	Title = "SUPPLY INCOMING",
	Voice = "npc/overwatch/radiovoice/reinforcementteamscode3.wav",
	Sounds = [ "npc/env_headcrabcanister/launch.wav", "npc/env_headcrabcanister/incoming.wav", "npc/env_headcrabcanister/explosion.wav",
	           "npc/env_headcrabcanister/hiss.wav", "ambient/levels/canals/headcrab_canister_open1.wav" ],
	Channel = 3,
	TextY = 0.17,
	TextColor = "255 176 60",

	Flight = 3.0,
	Damage = 150,
	Radius = 160,
	Smoke = 45,
	Pitch = 70,
	SkyFar = 8000.0,
	LowRoof = 250.0,
	// Without open sky it takes one of this many highest roofs.
	Pick = 6,
	// Unpacks this long after the planned impact if the canister never reports it.
	Late = 3.0,
	Linger = 60.0,
	MaxFloors = 40,
	Room = 64.0,
	Contents = [ "weapon_rpg", "weapon_crossbow", "weapon_ar2", "weapon_cubemap", "weapon_shotgun", "weapon_357", "weapon_cubemap", "item_healthkit", "item_battery" ],
	Scatter = 260.0,

	Phase = "wait",
	At = 0.0,
	Spot = null,
	Can = null
}

function HyperSupply::Precache() {
	PrecacheSound(Voice);
	foreach (path in Sounds)
		PrecacheSound(path);
	PrecacheModel("models/props_combine/headcrabcannister01a.mdl");
}

function HyperSupply::Announce(text, voice) {
	foreach (p in ::HyperDM.Players()) {
		if (IsPlayerABot(p))
			continue;
		::HyperDM.Text(p, Channel, text, 4.0, -1.0, TextY, TextColor);
		EmitSoundOnClient(voice, p);
	}
}

function HyperSupply::Trace(start, end) {
	local t = { start = start, end = end, mask = HyperMask.BRUSH };
	TraceLineEx(t);
	return t;
}

// The clearest way down to a spot, as the canister flies it: { yaw, reach, sky }.
function HyperSupply::Way(at) {
	local best = null;
	for (local yaw = 0; yaw < 360; yaw += 30) {
		local path = Trace(at + Vector(0, 0, 8), at + QAngle(-Pitch, yaw, 0).Forward() * SkyFar);
		local sky = !path.hit || ("surface_flags" in path && (path.surface_flags & SURF_ANYSKY) != 0);
		local way = { yaw = yaw, reach = path.fraction * SkyFar, sky = sky };
		if (best == null || (way.sky && !best.sky) || (way.sky == best.sky && way.reach > best.reach))
			best = way;
	}
	return best;
}

function HyperSupply::Roomy(at) {
	foreach (side in [ Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0) ])
		if (Trace(at + Vector(0, 0, 40), at + Vector(0, 0, 40) + side * Room).hit)
			return false;
	return true;
}

// The floor under everything the map hands out, where there is room around it.
function HyperSupply::Floors() {
	local floors = [];
	foreach (cls in [ "weapon_*", "item_*", "info_player_*" ]) {
		local e = null;
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			if (e.GetOwner() != null)
				continue;
			local floor = Trace(e.GetOrigin() + Vector(0, 0, 16), e.GetOrigin() - Vector(0, 0, 256));
			if (floor.hit && Roomy(floor.pos))
				floors.append(floor.pos);
		}
	}
	return floors;
}

// Under the open sky where a map has it. Elsewhere the canister comes through the highest roof there is.
function HyperSupply::Landing() {
	local spots = [];
	local floors = Floors();
	// A big map has far more than are needed, and each takes a dozen traces.
	while (floors.len() > MaxFloors)
		floors.remove(RandomInt(0, floors.len() - 1));
	foreach (floor in floors) {
		local way = Way(floor);
		if (way.sky || way.reach > LowRoof)
			spots.append({ pos = floor, yaw = way.yaw, reach = way.reach, sky = way.sky });
	}
	if (spots.len() == 0)
		return null;
	spots.sort(function(a, b) { return a.sky != b.sky ? (a.sky ? -1 : 1) : b.reach <=> a.reach; });
	local good = 0;
	while (good < spots.len() && spots[good].sky == spots[0].sky && (spots[0].sky || good < Pick))
		good++;
	return spots[RandomInt(0, good - 1)];
}

function HyperSupply::Fire() {
	Can = SpawnEntityFromTable("env_headcrabcanister", { origin = Spot.pos, angles = QAngle(-Pitch, Spot.yaw, 0), HeadcrabType = 0,
	                                                     HeadcrabCount = 0, FlightSpeed = 3000, FlightTime = Flight, StartingHeight = 0,
	                                                     Damage = Damage, DamageRadius = Radius, SmokeLifetime = Smoke, spawnflags = 0 });
	Can.ValidateScriptScope();
	Can.GetScriptScope().Landed <- function() { ::HyperSupply.Land(Time()); };
	Can.ConnectOutput("OnImpacted", "Landed");
	Can.AcceptInput("FireCanister", "", null, null);
	EntFireByHandle(Can, "Kill", "", Linger, null, null);
}

function HyperSupply::Land(now) {
	if (Phase != "flight")
		return;
	Phase = "wait";
	At = now + RandomFloat(Every[0], Every[1]);
	Unpack();
	::HyperPrize.Arrive(Spot.pos, Spot.yaw);
	if (Can.IsValid())
		::HyperClarity.Draw(Can, "canister", ::HyperClarity.WhiteSkin);
}

function HyperSupply::Unpack() {
	foreach (i, cls in Contents) {
		local a = 6.2832 * i / Contents.len();
		local out = Vector(cos(a), sin(a), 0);
		local ent = ::HyperLoot.Drop(cls, Spot.pos + out * 40 + Vector(0, 0, 60), out * Scatter);
		ent.SetPhysVelocity(out * Scatter + Vector(0, 0, 200));
	}
}

function HyperSupply::Tick(now) {
	if (::HyperWin.Winner != null)
		return;
	if (Phase == "wait") {
		if (At == 0.0)
			At = now + RandomFloat(First[0], First[1]);
		if (now < At || (NeedHumans && ::HyperDM.Humans() == 0))
			return;
		Spot = Landing();
		Phase = Spot == null ? "wait" : "warn";
		At = now + Warn;
		if (Spot != null)
			Announce(Title, Voice);
	} else if (Phase == "warn" && now >= At) {
		Phase = "flight";
		At = now + Flight + Late;
		Fire();
	} else if (Phase == "flight" && now >= At)
		Land(now);
}

::HyperDM.Register(HyperSupply);
