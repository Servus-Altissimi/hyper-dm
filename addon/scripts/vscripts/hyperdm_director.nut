::HyperDirector <- {
	Id = "director",
	First = 60.0,
	Every = 90.0,
	Warn = 5.0,
	Last = 20.0,
	NeedHumans = true,
	Events = [ "canister", "lowgrav", "citadel", "blackout" ],
	Titles = { canister = "SUPPLY DROP", lowgrav = "LOW GRAVITY", citadel = "CITADEL SURGE", blackout = "BLACKOUT" },
	Voices = {
		canister = "npc/overwatch/radiovoice/reinforcementteamscode3.wav",
		lowgrav = "npc/overwatch/radiovoice/recalibratesocioscan.wav",
		citadel = "npc/overwatch/radiovoice/allteamsrespondcode3.wav",
		blackout = "npc/overwatch/radiovoice/lockdownlocationsacrificecode.wav",
		over = "npc/overwatch/radiovoice/sociostabilizationrestored.wav"
	},
	Channel = 5,
	TextY = 0.12,
	TextColor = "120 200 255",

	Gravity = 250,
	Canisters = 3,
	CanisterDamage = 150,
	CanisterRadius = 160,
	CanisterFlight = 2.0,
	SkyClear = 1024.0,
	Supplies = [ "item_healthkit", "item_battery" ],
	Weapons = [ "weapon_rpg", "weapon_crossbow", "weapon_ar2", "weapon_shotgun", "weapon_357" ],
	SupplyLife = 30.0,
	FogColor = "8 10 18",
	FogEnd = 650.0,

	Phase = "idle",
	Current = null,
	PhaseEnds = 0.0,
	Previous = null,
	Saved = {},
	Pending = [],
	Spawned = []
}

function HyperDirector::Precache() {
	foreach (name, path in Voices)
		PrecacheSound(path);
}

function HyperDirector::Announce(title, voice, hold) {
	foreach (p in ::HyperDM.Players()) {
		if (IsPlayerABot(p))
			continue;
		::HyperDM.Text(p, Channel, title, hold, -1.0, TextY, TextColor);
		if (voice != null)
			EmitSoundOnClient(voice, p);
	}
}

function HyperDirector::Pick() {
	local options = [];
	foreach (name in Events)
		if (name != Previous)
			options.append(name);
	return options.len() > 0 ? options[RandomInt(0, options.len() - 1)] : Events[0];
}

function HyperDirector::Tick(now) {
	foreach (i, job in clone Pending)
		if (now >= job.at) {
			Pending.remove(Pending.find(job));
			try { job.run(); } catch (e) { ::HyperDM.Log("director job failed: " + e); }
		}
	if (Phase == "idle") {
		if (PhaseEnds == 0.0)
			PhaseEnds = now + First;
		if (now < PhaseEnds || (NeedHumans && ::HyperDM.Humans() == 0))
			return;
		Current = Pick();
		Phase = "warn";
		PhaseEnds = now + Warn;
		Announce(Titles[Current] + " IN " + Warn.tointeger(), Voices[Current], Warn);
	} else if (Phase == "warn" && now >= PhaseEnds) {
		Phase = "live";
		PhaseEnds = now + Last;
		Announce(Titles[Current], null, 2.0);
		try { this["Start_" + Current](now); } catch (e) { ::HyperDM.Log("event " + Current + " failed to start: " + e); }
	} else if (Phase == "live" && now >= PhaseEnds) {
		try { this["Stop_" + Current](); } catch (e) { ::HyperDM.Log("event " + Current + " failed to stop: " + e); }
		Announce(Titles[Current] + " OVER", Voices.over, 2.0);
		Previous = Current;
		Current = null;
		Phase = "idle";
		PhaseEnds = now + Every;
	}
}

function HyperDirector::Cvar(name, value) {
	if (!(name in Saved))
		Saved[name] <- Convars.GetStr(name);
	SendToServerConsole(name + " " + value);
}

function HyperDirector::Restore() {
	foreach (name, value in Saved)
		SendToServerConsole(name + " " + value);
	Saved.clear();
}

function HyperDirector::Cleanup() {
	foreach (e in Spawned)
		if (e != null && e.IsValid())
			e.Kill();
	Spawned.clear();
}

function HyperDirector::Start_lowgrav(now) {
	Cvar("sv_gravity", Gravity);
}

function HyperDirector::Stop_lowgrav() {
	Restore();
}

function HyperDirector::Start_citadel(now) {
	::HyperGrav.Surge = true;
}

function HyperDirector::Stop_citadel() {
	::HyperGrav.Surge = false;
}

function HyperDirector::Start_blackout(now) {
	local fog = SpawnEntityFromTable("env_fog_controller", { targetname = "hyperdm_blackout", fogenable = 1, fogblend = 0, fogcolor = FogColor,
	                                                         fogcolor2 = FogColor, fogstart = 64.0, fogend = FogEnd, fogmaxdensity = 0.97 });
	Spawned.append(fog);
	foreach (p in ::HyperDM.Players()) {
		p.AcceptInput("SetFogController", "hyperdm_blackout", null, null);
		NetProps.SetPropInt(p, "m_fEffects", NetProps.GetPropInt(p, "m_fEffects") | 4);
	}
}

function HyperDirector::Stop_blackout() {
	local original = Entities.FindByClassname(null, "env_fog_controller");
	while (original != null && original.GetName() == "hyperdm_blackout")
		original = Entities.FindByClassname(original, "env_fog_controller");
	foreach (p in ::HyperDM.Players()) {
		if (original != null && original.GetName() != "")
			p.AcceptInput("SetFogController", original.GetName(), null, null);
		NetProps.SetPropInt(p, "m_fEffects", NetProps.GetPropInt(p, "m_fEffects") & ~4);
	}
	Cleanup();
}

function HyperDirector::Landings() {
	local spots = [];
	foreach (cls in [ "weapon_*", "item_*", "info_player_deathmatch", "info_player_combine", "info_player_rebel" ]) {
		local e = null;
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			if (e.GetOwner() != null)
				continue;
			local floor = e.GetOrigin() + Vector(0, 0, 16);
			local up = { start = floor, end = floor + Vector(0, 0, SkyClear), mask = 16395 };
			TraceLineEx(up);
			if (!up.hit || ("surface_flags" in up && (up.surface_flags & 4) != 0))
				spots.append(e.GetOrigin());
		}
	}
	return spots;
}

function HyperDirector::Start_canister(now) {
	local spots = Landings();
	for (local i = 0; i < Canisters && spots.len() > 0; i++) {
		local spot = spots.remove(RandomInt(0, spots.len() - 1));
		local can = SpawnEntityFromTable("env_headcrabcanister", { origin = spot, angles = QAngle(-70, RandomInt(0, 359), 0), HeadcrabType = 0,
		                                                           HeadcrabCount = 0, FlightSpeed = 3000, FlightTime = CanisterFlight,
		                                                           Damage = CanisterDamage, DamageRadius = CanisterRadius, SmokeLifetime = 8,
		                                                           spawnflags = 0 });
		can.AcceptInput("FireCanister", "", null, null);
		Spawned.append(can);
		local drop = spot + Vector(0, 0, 24);
		Pending.append({ at = now + CanisterFlight + 1.0, run = function() { ::HyperDirector.Supply(drop); } });
	}
}

function HyperDirector::Supply(spot) {
	local items = [];
	foreach (i, cls in Supplies)
		items.append(SpawnEntityFromTable(cls, { origin = spot + Vector(i * 24 - 12, 0, 0) }));
	items.append(SpawnEntityFromTable(Weapons[RandomInt(0, Weapons.len() - 1)], { origin = spot + Vector(0, 24, 0) }));
	foreach (item in items)
		EntFireByHandle(item, "Kill", "", SupplyLife, null, null);
}

function HyperDirector::Stop_canister() {
	Cleanup();
}

::HyperDM.Register(HyperDirector);
