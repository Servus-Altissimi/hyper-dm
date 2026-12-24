// The stunstick charges on the second trigger and lets go in one heavy swing. Fully charged it also jumps to enemies around the one it hits.
::HyperStick <- {
	Id = "stick",
	Weapon = "weapon_stunstick",
	ChargeTime = 1.2,
	// Below this share it is a swing at nothing, so a tap does not cost a turn.
	Least = 0.2,
	Damage = [ 40.0, 120.0 ],
	Reach = 90.0,
	Wide = 14.0,
	Push = 450.0,
	Lift = 160.0,
	// A charged swing carries its player along.
	Lunge = 260.0,
	PropPush = 700.0,
	JumpReach = 220.0,
	JumpDamage = 50.0,
	Jumps = 3,
	Rest = 0.8,

	Color = "110 190 255",
	Arc = [ { look = "ray", color = "150 210 255", width = 7.0, amount = 230, life = 0.2, scroll = 30 }, { look = "plain", color = "150 210 255", width = 0.7, amount = 255, life = 0.18 }, { look = "plain", color = "150 210 255", width = 0.5, amount = 220, life = 0.24, noise = 3.0 } ],
	// From a dull blue to nearly white.
	Glow = [ [ 40, 90, 200 ], [ 190, 225, 255 ] ],
	Flare = "sprites/light_glow02.vmt",
	// Unseen from inside the wearer's own head (tools/pack.py).
	FarFlare = "sprites/hyperdm_eye.vmt",
	Size = [ 0.1, 0.34 ],
	// The head of the stick in the player's own hands.
	Core = "Sparkrear",
	CrackleEvery = 0.22,
	FlickerEvery = 0.06,
	Sounds = {
		Charge = "weapons/gauss/chargeloop.wav",
		Full = "ambient/energy/zap9.wav",
		Swing = "weapons/stunstick/stunstick_swing2.wav",
		Hit = "ambient/energy/zap1.wav",
		Wall = "weapons/stunstick/stunstick_impact1.wav"
	},
	Crackles = [ "weapons/stunstick/spark1.wav", "weapons/stunstick/spark2.wav", "weapons/stunstick/spark3.wav" ],

	Held = {},
	Ready = {}
}

function HyperStick::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
	foreach (path in Crackles)
		PrecacheSound(path);
	foreach (path in [ Flare, FarFlare ])
		PrecacheModel(path);
}

function HyperStick::Share(held, now) {
	local share = (now - held.at) / ChargeTime;
	return share < 1.0 ? share : 1.0;
}

function HyperStick::Hush(id) {
	local held = Held[id];
	delete Held[id];
	::HyperTau.Silence(held.p, Sounds.Charge);
	foreach (ent in held.parts)
		if (ent.IsValid())
			ent.Kill();
}

function HyperStick::Halo(material, parent, spot) {
	local halo = SpawnEntityFromTable("env_sprite", { origin = parent.GetOrigin(), model = material, rendermode = 5, scale = Size[0], renderamt = 255, spawnflags = 1 });
	halo.AcceptInput("SetParent", "!activator", parent, parent);
	halo.AcceptInput("SetParentAttachment", spot, parent, parent);
	halo.AcceptInput("ShowSprite", "", null, null);
	return halo;
}

// The charge as a light, a glow on the stick for its player and one for all others.
function HyperStick::Flicker(held, share, now) {
	if (now < held.flicker)
		return;
	held.flicker = now + FlickerEvery;
	local pulse = held.full ? RandomFloat(0.8, 1.2) : RandomFloat(0.95, 1.05);
	local color = "";
	foreach (i, low in Glow[0])
		color += (low + (Glow[1][i] - low) * share).tointeger() + " ";
	foreach (halo in held.halos) {
		halo.KeyValueFromString("rendercolor", color);
		halo.AcceptInput("SetScale", ((Size[0] + (Size[1] - Size[0]) * share) * pulse).tostring(), null, null);
	}
	held.light.AcceptInput("distance", ((60 + share * 180) * pulse).tointeger().tostring(), null, null);
}

function HyperStick::Begin(p, now) {
	::HyperTau.Play(p, Sounds.Charge);
	local view = NetProps.GetPropEntityArray(p, "m_hViewModel", 0);
	local gun = NetProps.GetPropEntity(p, "m_hActiveWeapon");
	local light = ::HyperFx.Glow(::HyperGrav.Muzzle(p), Color, 1, 60, p);
	local halos = [ Halo(Flare, view, Core), Halo(FarFlare, gun, "0") ];
	Held[p.entindex()] <- { p = p, at = now, pitch = 100, full = false, crackle = 0.0, flicker = 0.0, light = light, halos = halos, parts = [ light, halos[0], halos[1] ] };
}

function HyperStick::Charge(held, now) {
	local p = held.p;
	local share = Share(held, now);
	held.pitch = ::HyperTau.Hum(p, Sounds.Charge, held.pitch, (90 + share * 90).tointeger());
	Flicker(held, share, now);
	if (now >= held.crackle) {
		held.crackle = now + CrackleEvery;
		EmitSoundEx({ sound_name = Crackles[RandomInt(0, Crackles.len() - 1)], entity = p, channel = 0, volume = 0.3 + share * 0.4, sound_level = 70 });
		p.ViewPunch(QAngle(RandomFloat(-0.3, 0.3) * share, RandomFloat(-0.3, 0.3) * share, 0));
	}
	if (share >= 1.0 && !held.full) {
		held.full = true;
		EmitSoundEx({ sound_name = Sounds.Full, entity = p, channel = 0, volume = 0.6, sound_level = 75 });
	}
}

function HyperStick::Trace(p) {
	local eye = p.EyePosition();
	local end = eye + p.EyeAngles().Forward() * Reach;
	local t = { start = eye, end = end, mask = HyperMask.SHOT, ignore = p };
	TraceLineEx(t);
	if (!t.hit || !("enthit" in t) || t.enthit == null || !t.enthit.IsPlayer()) {
		local wide = { start = eye, end = end, mask = HyperMask.SHOT, ignore = p, hullmin = Vector(-Wide, -Wide, -Wide), hullmax = Vector(Wide, Wide, Wide) };
		TraceHull(wide);
		if (wide.hit && "enthit" in wide && wide.enthit != null && wide.enthit.GetClassname() != "worldspawn")
			return wide;
	}
	return t;
}

function HyperStick::Burn(p, victim, damage, dir, spot) {
	victim.TakeDamageEx(p, p, NetProps.GetPropEntity(p, "m_hActiveWeapon"), dir * (damage * 60.0), spot, damage, HyperDmg.SHOCK);
}

function HyperStick::Jump(p, first) {
	local from = first.GetCenter();
	local near = [];
	foreach (other in ::HyperDM.Players())
		if (other != first && ::HyperDM.Enemy(p, other)) {
			local far = (other.GetCenter() - from).Length();
			if (far < JumpReach && !::HyperPortal.Trace(from, other.GetCenter()).hit)
				near.append({ p = other, far = far });
		}
	near.sort(@(a, b) a.far <=> b.far);
	foreach (i, one in near) {
		if (i >= Jumps)
			break;
		local spot = one.p.GetCenter();
		local dir = spot - from;
		dir.Norm();
		::HyperTau.Beam(from, spot, Arc);
		Burn(p, one.p, JumpDamage, dir, spot);
	}
}

function HyperStick::Release(p, now) {
	local id = p.entindex();
	local share = Share(Held[id], now);
	Hush(id);
	if (share < Least)
		return;
	Ready[id] <- now + Rest;
	NetProps.SetPropFloat(NetProps.GetPropEntity(p, "m_hActiveWeapon"), "m_flNextPrimaryAttack", now + Rest);
	local t = Trace(p);
	local dir = p.EyeAngles().Forward();
	::HyperTau.Play(p, Sounds.Swing);
	::HyperTau.Animate(p, t.hit ? "hitcenter1" : "misscenter1");
	if (!t.hit || t.fraction > 0.4)
		p.SetAbsVelocity(p.GetAbsVelocity() + Vector(dir.x, dir.y, 0) * (Lunge * share));
	p.ViewPunch(QAngle(4.0 * share, -3.0 * share, 0));
	if (!t.hit)
		return;
	::HyperFx.Flash(t.pos - dir * 8, Color, 3, 120 + share * 160, 0.15);
	::HyperTau.Beam(::HyperGrav.Muzzle(p), t.pos, Arc);
	local struck = "enthit" in t ? t.enthit : null;
	if (struck != null && struck.IsPlayer()) {
		if (!::HyperDM.Enemy(p, struck))
			return;
		EmitSoundEx({ sound_name = Sounds.Hit, entity = struck, channel = 0, volume = 1.0, sound_level = 85 });
		if (share >= 1.0)
			Jump(p, struck);
		NetProps.SetPropEntity(struck, "m_hGroundEntity", null);
		struck.SetAbsVelocity(struck.GetAbsVelocity() + dir * (Push * share) + Vector(0, 0, Lift * share));
		Burn(p, struck, Damage[0] + (Damage[1] - Damage[0]) * share, dir, t.pos);
		return;
	}
	EmitSoundEx({ sound_name = Sounds.Wall, entity = p, channel = 0, volume = 1.0, sound_level = 80 });
	if (struck != null && struck.GetClassname() != "worldspawn") {
		if (struck.GetClassname().find("prop_physics") == 0)
			struck.SetPhysVelocity(struck.GetPhysVelocity() + dir * (PropPush * share));
		Burn(p, struck, Damage[0] + (Damage[1] - Damage[0]) * share, dir, t.pos);
	}
}

function HyperStick::Tick(now) {
	foreach (id, held in clone Held)
		if (!held.p.IsValid() || !::HyperDM.Playing(held.p))
			Hush(id);
	foreach (p in ::HyperDM.Players()) {
		if (IsPlayerABot(p) || !::HyperDM.Playing(p))
			continue;
		local id = p.entindex();
		local gun = NetProps.GetPropEntity(p, "m_hActiveWeapon");
		if (gun == null || gun.GetClassname() != Weapon) {
			if (id in Held)
				Hush(id);
			continue;
		}
		NetProps.SetPropFloat(gun, "m_flNextSecondaryAttack", now + 0.5);
		local down = (NetProps.GetPropInt(p, "m_nButtons") & HyperKey.ATTACK2) != 0;
		if (id in Held) {
			NetProps.SetPropFloat(gun, "m_flNextPrimaryAttack", now + 0.2);
			if (down)
				Charge(Held[id], now);
			else
				Release(p, now);
		}
		else if (down && !(id in Ready && now < Ready[id]))
			Begin(p, now);
	}
}

::HyperDM.Register(HyperStick);
