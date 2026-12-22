::HyperGrav <- {
	Id = "grav",
	Weapon = "weapon_physcannon",
	GrabRange = 250.0,
	PuntRange = 200.0,
	PuntForce = 650.0,
	PuntLift = 220.0,
	PuntDamage = 10,
	PuntCooldown = 0.5,
	JumpRange = 128.0,
	JumpForce = 520.0,
	JumpCooldown = 1.0,
	SurgeForce = 2.0,
	SurgeDamage = 35,
	SurgeRange = 2.0,
	Surge = false,
	Sounds = { Punt = "weapons/physcannon/superphys_launch1.wav", Jump = "weapons/physcannon/energy_bounce1.wav" },

	State = {}
}

function HyperGrav::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
}

function HyperGrav::StateOf(p) {
	local id = p.entindex();
	if (!(id in State))
		State[id] <- { prev = 0, puntAt = 0.0, jumpAt = 0.0 };
	return State[id];
}

function HyperGrav::Carrying(weapon) {
	try { return NetProps.GetPropEntity(weapon, "m_hAttachedObject") != null; } catch (e) { return false; }
}

function HyperGrav::Trace(p, range) {
	local eye = p.EyePosition();
	local trace = { start = eye, end = eye + p.EyeAngles().Forward() * range, mask = 1174421507, ignore = p };
	TraceLineEx(trace);
	return trace;
}

function HyperGrav::Hit(trace) {
	return (trace.hit && "enthit" in trace) ? trace.enthit : null;
}

function HyperGrav::Pull(p) {
	local ent = Hit(Trace(p, GrabRange));
	if (ent != null && ent.entindex() in ::HyperIce.Blocks)
		::HyperIce.Loosen(ent);
}

function HyperGrav::Punt(p, s, now) {
	local trace = Trace(p, Surge ? PuntRange * SurgeRange : PuntRange);
	local ent = Hit(trace);
	local forward = p.EyeAngles().Forward();
	local force = Surge ? SurgeForce : 1.0;
	if (ent != null && ent.IsPlayer()) {
		if (now < s.puntAt || !::HyperDM.Enemy(p, ent))
			return;
		s.puntAt = now + PuntCooldown;
		ent.SetAbsVelocity(ent.GetAbsVelocity() + forward * (PuntForce * force) + Vector(0, 0, PuntLift * force));
		ent.TakeDamage(Surge ? SurgeDamage : PuntDamage, HyperDmg.CLUB, p);
		EmitSoundOn(Sounds.Punt, p);
		return;
	}
	if (!trace.hit || now < s.jumpAt || (trace.pos - p.EyePosition()).Length() > JumpRange)
		return;
	if (ent != null && ent.GetClassname() != "worldspawn" && ent.GetClassname().find("prop_physics") == 0)
		return;
	s.jumpAt = now + JumpCooldown;
	p.SetAbsVelocity(p.GetAbsVelocity() - forward * (JumpForce * (Surge ? 1.5 : 1.0)));
	try { NetProps.SetPropFloat(p, "m_Local.m_flFallVelocity", 0.0); } catch (e) {}
	EmitSoundOn(Sounds.Jump, p);
}

function HyperGrav::Tick(now) {
	foreach (p in ::HyperDM.Players()) {
		if (!::HyperDM.Playing(p))
			continue;
		local s = StateOf(p);
		local buttons = NetProps.GetPropInt(p, "m_nButtons");
		local pressed = buttons & ~s.prev;
		s.prev = buttons;
		local weapon = NetProps.GetPropEntity(p, "m_hActiveWeapon");
		if (weapon == null || weapon.GetClassname() != Weapon || Carrying(weapon))
			continue;
		try {
			if (buttons & HyperKey.ATTACK2)
				Pull(p);
			if (pressed & HyperKey.ATTACK)
				Punt(p, s, now);
		} catch (e) { ::HyperDM.Log("grav failed: " + e); }
	}
}

function HyperGrav::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p.entindex() in State)
		delete State[p.entindex()];
}

::HyperDM.Register(HyperGrav);
