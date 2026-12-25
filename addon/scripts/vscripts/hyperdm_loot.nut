const NO_RESPAWN = 1073741824;
const NEVER = 1000000.0;

::HyperLoot <- {
	Id = "loot",
	Kit = { weapon_stunstick = 1, weapon_crowbar = 1, weapon_physcannon = 1, weapon_frag = 2 },
	// Everyone always has these, so they are not worth dropping.
	Tools = [ "weapon_stunstick", "weapon_crowbar", "weapon_physcannon" ],
	// Every life starts with these, so dropped ones go away after a while; all others stay for the match.
	Starters = [ "weapon_pistol", "weapon_smg1", "weapon_frag" ],
	StarterLife = 30.0,
	DropSpeed = 140.0,

	SettleEvery = 5.0,

	// Seconds between refills, and the ammo that comes with each.
	Refills = {
		weapon_pistol = { every = 10.0, item = "item_ammo_pistol" },
		weapon_smg1 = { every = 15.0, item = "item_ammo_smg1" },
		weapon_ar2 = { every = 15.0, item = "item_ammo_ar2" },
		weapon_cubemap = { every = 15.0, item = "item_ammo_ar2" },
		weapon_shotgun = { every = 20.0, item = "item_box_buckshot" },
		weapon_357 = { every = 25.0, item = "item_ammo_357" },
		weapon_crossbow = { every = 30.0, item = "item_ammo_crossbow" },
		weapon_rpg = { every = 30.0, item = "item_rpg_round" },
		weapon_frag = { every = 40.0, item = "weapon_frag" }
	},
	RefillLinger = 0.3,

	// Things that fall this far below the lowest spawn point have left the map, and go back to where they last lay.
	Below = 2000.0,
	RescueEvery = 1.0,
	Loose = [ "weapon_*", "item_*", "prop_physics*" ],
	Still = 20.0,

	HealEvery = 2.0,
	HealMax = 100,

	Chargers = [ "item_healthcharger", "item_suitcharger", "func_healthcharger", "func_recharge" ],
	ChargeEvery = 1.0,
	ChargeWait = 8.0,

	Equip = null,
	Due = {},
	Offered = [],
	Falling = [],
	Stations = {},
	Floor = null,
	Spots = {},
	RescueAt = 0.0,
	SettleAt = 0.0,
	HealAt = 0.0,
	ChargeAt = 0.0
}

function HyperLoot::Weapons(p) {
	local list = [];
	for (local w = p.FirstMoveChild(); w != null; w = w.NextMovePeer())
		if (w.GetClassname().find("weapon_") == 0)
			list.append(w);
	return list;
}

function HyperLoot::Arm(p) {
	if (Equip == null || !Equip.IsValid()) {
		local keys = { spawnflags = 1 };
		foreach (cls, count in Kit)
			keys[cls] <- count;
		Equip = SpawnEntityFromTable("game_player_equip", keys);
	}
	EntFireByHandle(Equip, "Use", "", 0.0, p, p);
}

function HyperLoot::Once(ent) {
	NetProps.SetPropInt(ent, "m_spawnflags", NetProps.GetPropInt(ent, "m_spawnflags") | NO_RESPAWN);
}

// What the map holds is all there is: nothing on it comes back once it is taken or broken.
function HyperLoot::Settle() {
	foreach (cls in [ "weapon_*", "item_*" ]) {
		local ent = null;
		while ((ent = Entities.FindByClassname(ent, cls)) != null)
			if (Chargers.find(ent.GetClassname()) == null)
				Once(ent);
	}
	local prop = null;
	while ((prop = Entities.FindByClassname(prop, "prop_physics_respawnable")) != null)
		NetProps.SetPropFloat(prop, "m_flRespawnTime", NEVER);
}

function HyperLoot::Lowest() {
	local low = null;
	foreach (name in [ "info_player_deathmatch", "info_player_combine", "info_player_rebel" ]) {
		local e = null;
		while ((e = Entities.FindByClassname(e, name)) != null)
			if (low == null || e.GetOrigin().z < low)
				low = e.GetOrigin().z;
	}
	return low;
}

function HyperLoot::Rescue() {
	if (Floor == null)
		Floor = Lowest();
	if (Floor == null)
		return;
	local kept = {};
	foreach (cls in Loose) {
		local ent = null;
		while ((ent = Entities.FindByClassname(ent, cls)) != null) {
			if (ent.GetOwner() != null || ent.GetMoveParent() != null)
				continue;
			local at = ent.GetOrigin();
			if (at.z < Floor - Below) {
				if (!(ent in Spots))
					continue;
				at = Spots[ent];
				// SetAbsOrigin leaves the physics behind, and those would pull it straight back.
				ent.Teleport(true, at + Vector(0, 0, 16), false, QAngle(), true, Vector(0, 0, 0));
			}
			else if (ent in Spots && ent.GetPhysVelocity().Length() > Still)
				at = Spots[ent];
			kept[ent] <- at;
		}
	}
	Spots = kept;
}

function HyperLoot::Drop(cls, spot, velocity) {
	local gun = SpawnEntityFromTable(cls, { origin = spot, angles = QAngle(0, RandomInt(0, 359), 0), spawnflags = NO_RESPAWN });
	gun.SetPhysVelocity(velocity + Vector(RandomFloat(-1, 1), RandomFloat(-1, 1), 1) * DropSpeed);
	Spots[gun] <- spot;
	// Within this very frame someone beside it could use it up.
	::HyperAk.Spare();
	if (Starters.find(cls) != null)
		EntFireByHandle(gun, "Kill", "", StarterLife, null, null);
	return gun;
}

function HyperLoot::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	local hand = NetProps.GetPropEntity(p, "m_hActiveWeapon");
	Shed(p, hand);
	if (hand != null && Keeps(hand))
		Falling.append({ gun = hand, cls = hand.GetClassname(), at = p.GetCenter(), from = p, until = Time() + 1.0 });
}

function HyperLoot::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && ::HyperDM.Playing(p))
		Shed(p, null);
}

function HyperLoot::Keeps(gun) {
	return Tools.find(gun.GetClassname()) == null && !::HyperPrize.Is(gun);
}

function HyperLoot::Shed(p, hand) {
	foreach (w in Weapons(p))
		if (w != hand && Keeps(w))
			Drop(w.GetClassname(), p.GetCenter(), p.GetAbsVelocity() * 0.5);
	if (p.entindex() in Due)
		delete Due[p.entindex()];
}

// The game drops the gun in hand by itself and takes it away half a minute later, so it is swapped for one that stays.
function HyperLoot::Swap(now) {
	for (local i = Falling.len() - 1; i >= 0; i--) {
		local f = Falling[i];
		local held = f.gun.IsValid() ? f.gun.GetOwner() : null;
		if (held != null && held == f.from && now < f.until)
			continue;
		Falling.remove(i);
		if (held != null && (held != f.from || held.IsAlive()))
			continue;
		if (!f.gun.IsValid() || held != null)
			Drop(f.cls, f.at, Vector(0, 0, 0));
		else
			Drop(f.cls, f.gun.GetOrigin(), f.gun.GetPhysVelocity());
		if (f.gun.IsValid())
			f.gun.Kill();
	}
}

function HyperLoot::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p.GetTeam() != HyperTeam.SPECTATOR)
		Arm(p);
}

// A script cannot write reserve ammo, so an unseen pack at the player's feet does it.
function HyperLoot::Refill(p, now) {
	local id = p.entindex();
	if (!(id in Due))
		Due[id] <- {};
	local due = Due[id];
	foreach (w in Weapons(p)) {
		local cls = w.GetClassname();
		if (!(cls in Refills) || ::HyperPrize.Is(w))
			continue;
		if (!(cls in due))
			due[cls] <- now + Refills[cls].every;
		if (now < due[cls])
			continue;
		due[cls] = now + Refills[cls].every;
		local pack = SpawnEntityFromTable(Refills[cls].item, { origin = p.GetOrigin() + Vector(0, 0, 8), effects = 32, spawnflags = NO_RESPAWN });
		Offered.append({ pack = pack, until = now + RefillLinger });
	}
}

function HyperLoot::Charge(now) {
	foreach (cls in Chargers) {
		local ent = null;
		while ((ent = Entities.FindByClassname(ent, cls)) != null) {
			local id = ent.entindex();
			local juice = NetProps.GetPropInt(ent, "m_iJuice");
			if (!(id in Stations))
				Stations[id] <- { full = juice, last = juice, used = 0.0 };
			local st = Stations[id];
			if (juice < st.last)
				st.used = now;
			if (juice < st.full && now - st.used >= ChargeWait)
				NetProps.SetPropInt(ent, "m_iJuice", ++juice);
			st.last = juice;
		}
	}
}

function HyperLoot::Tick(now) {
	Swap(now);
	for (local i = Offered.len() - 1; i >= 0; i--)
		if (now >= Offered[i].until) {
			local pack = Offered.remove(i).pack;
			if (pack.IsValid() && pack.GetOwner() == null)
				pack.Kill();
		}
	if (now >= SettleAt) {
		SettleAt = now + SettleEvery;
		Settle();
	}
	if (now >= RescueAt) {
		RescueAt = now + RescueEvery;
		Rescue();
	}
	if (now >= ChargeAt) {
		ChargeAt = now + ChargeEvery;
		Charge(now);
		foreach (p in ::HyperDM.Players())
			if (::HyperDM.Playing(p))
				Refill(p, now);
	}
	if (now >= HealAt) {
		HealAt = now + HealEvery;
		foreach (p in ::HyperDM.Players())
			if (::HyperDM.Playing(p) && p.GetHealth() < HealMax)
				::HyperDM.Heal(p, 1);
	}
}

::HyperDM.Register(HyperLoot);
