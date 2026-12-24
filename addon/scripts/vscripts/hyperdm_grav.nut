
::HyperGrav <- {
	Id = "grav",
	Weapon = "weapon_physcannon",
	PullEvery = 0.1,
	GrabRange = 250.0,
	Reach = 700.0,
	ReachCone = 0.97,
	ReachSpeed = 550.0,
	Bulky = 110.0,
	// Bodies are taken this far from the crosshair, and a bit more with distance: what a player sees lies near the server's box, seldom on it.
	BodyGap = 100.0,
	BodySpread = 0.06,
	BodyHold = 90.0,
	SnapFor = 0.3,
	// A body that slips out of the gun is taken back, this many times in a row at most.
	Slips = 5,
	Firm = 1.0,
	LetFor = 0.2,
	PuntRange = 200.0,
	PuntForce = 650.0,
	PuntLift = 220.0,
	PuntDamage = 10,
	PuntCooldown = 0.5,
	JumpRange = 128.0,
	JumpForce = 520.0,
	JumpCooldown = 1.0,
	Sounds = { Punt = "weapons/physcannon/superphys_launch1.wav", Jump = "weapons/physcannon/energy_bounce1.wav" },

	State = {}
}

function HyperGrav::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
}

function HyperGrav::Liftable(ent) {
	if (ent.GetClassname().find("prop_physics") != 0 || ent.GetMoveType() != 6)
		return false;
	local size = ent.GetBoundingMaxs() - ent.GetBoundingMins();
	return size.Length() < Bulky;
}

function HyperGrav::StateOf(p) {
	local id = p.entindex();
	if (!(id in State))
		State[id] <- { p = p, prev = 0, puntAt = 0.0, jumpAt = 0.0, snapAt = -1.0, pullAt = 0.0, busy = false, body = null, slips = 0, slipAt = 0.0, letAt = -1.0 };
	return State[id];
}

function HyperGrav::Carrying(weapon) {
	try { return NetProps.GetPropEntity(weapon, "m_hAttachedObject") != null; } catch (e) { return false; }
}

function HyperGrav::Trace(p, range) {
	local eye = p.EyePosition();
	local trace = { start = eye, end = eye + p.EyeAngles().Forward() * range, mask = HyperMask.SHOT, ignore = p };
	TraceLineEx(trace);
	return trace;
}

function HyperGrav::Hit(trace) {
	return (trace.hit && "enthit" in trace) ? trace.enthit : null;
}

// The stock gun reaches GrabRange; past it, things are drawn in until it can take over.
function HyperGrav::Far(p) {
	local eye = p.EyePosition();
	local forward = p.EyeAngles().Forward();
	local best = null;
	local ent = null;
	while ((ent = Entities.FindInSphere(ent, eye + forward * (Reach * 0.5), Reach * 0.5)) != null) {
		if (!Liftable(ent) || ::HyperCorpse.Entry(ent) != null)
			continue;
		local way = ent.GetCenter() - eye;
		local gap = way.Norm();
		local score = way.Dot(forward);
		if (gap < GrabRange * 0.9 || score < ReachCone || (best != null && score <= best.score))
			continue;
		local t = { start = eye, end = ent.GetCenter(), mask = HyperMask.BRUSH, ignore = p };
		TraceLineEx(t);
		if (t.fraction >= 1.0 || t.enthit == ent)
			best = { ent = ent, way = way, score = score };
	}
	return best;
}

// What the player carries turns with their view at once; the server alone would move it late.
function HyperGrav::Carry(p, ents) {
	foreach (ent in ents)
		ent.AcceptInput("SetParent", "!activator", p, p);
}

function HyperGrav::Muzzle(p) {
	local a = p.EyeAngles();
	return p.EyePosition() + a.Forward() * 24.0 + a.Left() * 8.0 - a.Up() * 8.25;
}

// Keeps the near end of a beam on the gun. The body turns after the eyes, and would swing whatever it carries off the aim.
function HyperGrav::Steady(p, start) {
	p.SetAbsAngles(QAngle(0, p.EyeAngles().y, 0));
	start.SetAbsOrigin(Muzzle(p));
}

function HyperGrav::Body(p) {
	local eye = p.EyePosition();
	local forward = p.EyeAngles().Forward();
	local seen = Trace(p, Reach);
	local limit = (seen.pos - eye).Length();
	local best = null;
	foreach (entry in ::HyperCorpse.Bodies) {
		if (entry.held || entry.thrownAt >= 0.0 || !entry.handle.IsValid())
			continue;
		local way = entry.handle.GetOrigin() - eye;
		local along = way.Dot(forward);
		if (along < 0.0 || way.Length() > Reach)
			continue;
		local gap = (way - forward * (along < limit ? along : limit)).Length();
		if (gap > BodyGap + along * BodySpread || (best != null && gap >= best.gap))
			continue;
		local t = { start = eye, end = entry.handle.GetOrigin() + Vector(0, 0, 12), mask = HyperMask.BRUSH, ignore = p };
		TraceLineEx(t);
		// A trace that reaches its end still claims to have hit the world.
		if (t.fraction >= 1.0 || t.enthit == entry.handle)
			best = { entry = entry, gap = gap, way = way, limit = limit };
	}
	return best;
}

// Puts a body's box right before the gun and keeps the button down until the stock code has picked it up.
function HyperGrav::Snap(p, s, body, now) {
	local ahead = body.limit * 0.6 < BodyHold ? body.limit * 0.6 : BodyHold;
	// Shows it and makes it solid; it lies down again by itself if the gun does not take it.
	::HyperCorpse.Tow(body.entry);
	// SetAbsOrigin does not last on an object that lies still.
	body.entry.handle.Teleport(true, p.EyePosition() + p.EyeAngles().Forward() * ahead, false, QAngle(), true, Vector(0, 0, 0));
	s.snapAt = now;
	NetProps.SetPropInt(p, "m_afButtonForced", NetProps.GetPropInt(p, "m_afButtonForced") | HyperKey.ATTACK2);
}

// The stock gun lets go of a body at every bump or quick turn.
function HyperGrav::Slipped(entry) {
	foreach (s in State)
		if (s.body == entry)
			return s.p.IsValid() && s.p.IsAlive() && s.slips < Slips && Time() - s.letAt > LetFor;
	return false;
}

function HyperGrav::Regain(p, s, now) {
	local entry = s.body;
	// The game tells the body a moment after the gun is empty.
	if (entry.held && entry.handle.IsValid())
		return;
	s.body = null;
	if (!entry.slipped || !entry.handle.IsValid())
		return;
	entry.slipped = false;
	s.slips = now - s.slipAt > Firm ? 1 : s.slips + 1;
	s.slipAt = now;
	Snap(p, s, { entry = entry, limit = (Trace(p, BodyHold * 2.0).pos - p.EyePosition()).Length() }, now);
}

function HyperGrav::Unforce(p, s) {
	s.snapAt = -1.0;
	NetProps.SetPropInt(p, "m_afButtonForced", NetProps.GetPropInt(p, "m_afButtonForced") & ~HyperKey.ATTACK2);
}

function HyperGrav::Pull(p, s, now) {
	if (now < s.pullAt)
		return;
	s.pullAt = now + PullEvery;
	local ent = Hit(Trace(p, GrabRange));
	if (ent != null && ent.GetClassname().find("prop_physics") == 0 && ::HyperCorpse.Entry(ent) == null)
		return;
	local body = Body(p);
	if (body != null && body.way.Length() < GrabRange) {
		Snap(p, s, body, now);
		return;
	}
	if (body == null && ent != null && ent.GetClassname() != "worldspawn")
		return;
	local far = body == null ? Far(p) : { ent = body.entry.handle, way = body.way * (1.0 / body.way.Length()) };
	if (far == null)
		return;
	far.ent.SetPhysVelocity(far.way * -ReachSpeed + Vector(0, 0, 60));
	if (body != null)
		::HyperCorpse.Tow(body.entry);
}

function HyperGrav::Punt(p, s, now) {
	local trace = Trace(p, PuntRange);
	local ent = Hit(trace);
	local forward = p.EyeAngles().Forward();
	if (ent != null && ent.IsPlayer()) {
		if (now < s.puntAt || !::HyperDM.Enemy(p, ent))
			return;
		s.puntAt = now + PuntCooldown;
		ent.SetAbsVelocity(ent.GetAbsVelocity() + forward * PuntForce + Vector(0, 0, PuntLift));
		ent.TakeDamage(PuntDamage, HyperDmg.CLUB, p);
		EmitSoundOn(Sounds.Punt, p);
		return;
	}
	if (!trace.hit || now < s.jumpAt || (trace.pos - p.EyePosition()).Length() > JumpRange)
		return;
	if (ent != null && ent.GetClassname() != "worldspawn" && ent.GetClassname().find("prop_physics") == 0)
		return;
	s.jumpAt = now + JumpCooldown;
	p.SetAbsVelocity(p.GetAbsVelocity() - forward * JumpForce);
	try { NetProps.SetPropFloat(p, "m_Local.m_flFallVelocity", 0.0); } catch (e) {}
	EmitSoundOn(Sounds.Jump, p);
}

function HyperGrav::Tick(now) {
	foreach (p in ::HyperDM.Players()) {
		local s = StateOf(p);
		local weapon = NetProps.GetPropEntity(p, "m_hActiveWeapon");
		local armed = weapon != null && weapon.GetClassname() == Weapon;
		local snapping = s.snapAt >= 0.0;
		if (snapping && (!armed || !p.IsAlive() || Carrying(weapon) || now - s.snapAt > SnapFor))
			Unforce(p, s);
		if (!::HyperDM.Playing(p))
			continue;
		local buttons = NetProps.GetPropInt(p, "m_nButtons");
		local pressed = buttons & ~s.prev;
		s.prev = buttons;
		if (pressed & (HyperKey.ATTACK | HyperKey.ATTACK2))
			s.letAt = now;
		if (!armed) {
			s.body = null;
			continue;
		}
		// The press that lets go of something must not grab it again.
		if (Carrying(weapon)) {
			s.busy = true;
			s.body = ::HyperCorpse.Entry(NetProps.GetPropEntity(weapon, "m_hAttachedObject"));
			if (now - s.slipAt > Firm)
				s.slips = 0;
			continue;
		}
		if (s.body != null && !snapping) {
			Regain(p, s, now);
			continue;
		}
		if (!(buttons & (HyperKey.ATTACK | HyperKey.ATTACK2)))
			s.busy = false;
		if (snapping || s.busy)
			continue;
		try {
			if (buttons & HyperKey.ATTACK2)
				Pull(p, s, now);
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
