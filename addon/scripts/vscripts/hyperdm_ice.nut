::HyperIce <- {
	Id = "ice",
	Weapon = "weapon_stunstick",
	Range = 600.0,
	MeterMax = 100.0,
	Cost = 8.0,
	Refill = 25.0,
	RefillDelay = 0.5,
	BuildEvery = 0.12,
	RampEvery = 0.08,
	RampStep = 44.0,
	RampPitch = 25.0,
	Overlap = 40.0,

	Model = "models/props_c17/concrete_barrier001a.mdl",
	RenderMode = 5,
	Color = "120 200 255",
	Alpha = 255,
	WallDepth = 12.0,
	SlabPitch = 90.0,
	SlabDrop = 12.0,
	Health = 80,
	Life = 10.0,
	Melt = 1.0,
	Cap = 24,

	FreezeRate = 1.25,
	FreezeDecay = 0.8,
	FreezeHold = 0.2,
	FreezeSlow = 0.6,
	FreezeDamage = 6.0,
	FrozenTime = 1.2,
	FrozenLag = 0.1,
	FrostColor = "120 180 255",

	BeamTexture = "sprites/laserbeam.vmt",
	BeamColor = "120 200 255",
	BeamWidth = 4.0,
	Shard = "models/gibs/glass_shard01.mdl",

	HudChannel = 4,
	HudY = 0.9,
	HudEvery = 0.2,

	Sounds = {
		Build = "physics/glass/glass_impact_soft1.wav",
		Shatter = "physics/glass/glass_largesheet_break1.wav",
		Freeze = "physics/glass/glass_cup_break1.wav",
		Empty = "buttons/button10.wav"
	},

	State = {},
	Blocks = {},
	Adding = false,
	HudAt = 0.0
}

function HyperIce::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
	PrecacheModel(Model);
	PrecacheModel(BeamTexture);
	PrecacheModel(Shard);
}

function HyperIce::StateOf(p) {
	local id = p.entindex();
	if (!(id in State))
		State[id] <- { meter = MeterMax, spentAt = -10.0, buildAt = 0.0, rampAt = 0.0, blocks = [],
		               frost = 0.0, frostAt = -10.0, frozenUntil = 0.0, frostBy = null, pain = 0.0, engineLag = 1.0, appliedLag = 1.0,
		               beam = null, beamStart = null, beamEnd = null, holding = false };
	return State[id];
}

function HyperIce::Holding(p) {
	local weapon = NetProps.GetPropEntity(p, "m_hActiveWeapon");
	return weapon != null && weapon.GetClassname() == Weapon ? weapon : null;
}

function HyperIce::Aim(p) {
	local eye = p.EyePosition();
	local trace = { start = eye, end = eye + p.EyeAngles().Forward() * Range, mask = 1174421507, ignore = p };
	TraceLineEx(trace);
	return trace;
}

function HyperIce::Spend(p, s, now) {
	if (s.meter < Cost) {
		EmitSoundOnClient(Sounds.Empty, p);
		return false;
	}
	s.meter -= Cost;
	s.spentAt = now;
	return true;
}

function HyperIce::Crowded(spot) {
	foreach (id, b in Blocks)
		if (b.ent.IsValid() && !b.loose && (b.ent.GetOrigin() - spot).Length() < Overlap)
			return true;
	return false;
}

function HyperIce::Place(p, s, spot, angles, now) {
	if (Crowded(spot) || !Spend(p, s, now))
		return null;
	local ent = SpawnEntityFromTable("prop_physics_override", { model = Model, origin = spot, angles = angles, spawnflags = 8,
	                                                          health = 100000, rendercolor = Color, rendermode = RenderMode, renderamt = Alpha });
	if (ent == null || !ent.IsValid())
		return null;
	local block = { ent = ent, owner = p, hp = Health, born = now, melting = false, loose = false, last = 100000 };
	Blocks[ent.entindex()] <- block;
	ent.ValidateScriptScope();
	ent.GetScriptScope().IceHit <- function() { ::HyperIce.Hit(self); };
	ent.ConnectOutput("OnHealthChanged", "IceHit");
	s.blocks.append(ent);
	while (s.blocks.len() > Cap) {
		local old = s.blocks.remove(0);
		if (old.IsValid())
			Shatter(old, false);
	}
	EmitSoundOn(Sounds.Build, ent);
	return ent;
}

function HyperIce::Hit(ent) {
	local id = ent.entindex();
	if (!(id in Blocks))
		return;
	local block = Blocks[id];
	local health = ent.GetHealth();
	block.hp -= block.last - health;
	block.last = health;
	if (block.hp <= 0)
		Shatter(ent, true);
}

function HyperIce::Shatter(ent, loud) {
	local id = ent.entindex();
	if (id in Blocks)
		delete Blocks[id];
	if (!ent.IsValid())
		return;
	if (loud) {
		EmitSoundOn(Sounds.Shatter, ent);
		local shooter = SpawnEntityFromTable("env_shooter", { origin = ent.GetCenter(), shootmodel = Shard, m_iGibs = 6, m_flVelocity = 200,
		                                                      m_flVariance = 1.0, m_flGibLife = 1.5, simulation = 1, spawnflags = 4 });
		shooter.AcceptInput("Shoot", "", null, null);
		EntFireByHandle(shooter, "Kill", "", 0.5, null, null);
	}
	ent.Kill();
}

function HyperIce::Wall(p, s, now) {
	local trace = Aim(p);
	if (trace.hit && "enthit" in trace && trace.enthit != null && trace.enthit.IsPlayer()) {
		if (::HyperDM.Enemy(p, trace.enthit))
			Frost(trace.enthit, p, now);
		return trace.pos;
	}
	if (!trace.hit || now < s.buildAt)
		return trace.pos;
	s.buildAt = now + BuildEvery;
	local normal = ("plane_normal" in trace) ? trace.plane_normal : Vector(0, 0, 1);
	local spot = trace.pos + normal * WallDepth;
	Place(p, s, spot, QAngle(0, p.EyeAngles().y, 0), now);
	return trace.pos;
}

function HyperIce::Ramp(p, s, now) {
	if (now < s.rampAt)
		return null;
	s.rampAt = now + RampEvery;
	local angles = p.EyeAngles();
	local pitch = angles.x > 180.0 ? angles.x - 360.0 : angles.x;
	if (pitch > RampPitch) pitch = RampPitch;
	if (pitch < -RampPitch) pitch = -RampPitch;
	local rise = -sin(pitch * 0.0174533) * RampStep;
	local flat = ::HyperDM.Flat(angles.Forward());
	local spot = p.GetOrigin() + flat * (RampStep * 1.2) + Vector(0, 0, rise - SlabDrop);
	Place(p, s, spot, QAngle(SlabPitch, angles.y, 0), now);
	return spot;
}

function HyperIce::Frost(target, by, now) {
	local t = StateOf(target);
	t.frostBy = by;
	t.frostAt = now;
	t.frost += FreezeRate * ::HyperDM.LastDelta;
	t.pain += FreezeDamage * ::HyperDM.LastDelta;
	if (t.pain >= 1.0) {
		local amount = t.pain.tointeger();
		t.pain -= amount;
		Adding = true;
		try { target.TakeDamage(amount, 0, by); } catch (e) { ::HyperDM.Log("frost damage failed: " + e); }
		Adding = false;
	}
	if (t.frost >= 1.0 && now >= t.frozenUntil) {
		t.frost = 1.0;
		t.frozenUntil = now + FrozenTime;
		EmitSoundOn(Sounds.Freeze, target);
	}
}

function HyperIce::Frozen(p) {
	local id = p.entindex();
	return id in State && Time() < State[id].frozenUntil;
}

function HyperIce::Lag(p, s, now) {
	local cur = 1.0;
	try { cur = NetProps.GetPropFloat(p, "m_flLaggedMovementValue"); } catch (e) {}
	if (cur <= 0.0)
		cur = 1.0;
	if (fabs(cur - s.appliedLag) > 0.001)
		s.engineLag = cur;
	local mult = now < s.frozenUntil ? FrozenLag : 1.0 - FreezeSlow * s.frost;
	local want = s.engineLag * mult;
	if (fabs(want - cur) > 0.001) {
		NetProps.SetPropFloat(p, "m_flLaggedMovementValue", want);
		s.appliedLag = want;
	}
	local cold = s.frost > 0.05 || now < s.frozenUntil;
	p.KeyValueFromString("rendercolor", cold ? FrostColor : "255 255 255");
}

function HyperIce::Beam(p, s, on, target) {
	if (!on) {
		if (s.beam != null && s.beam.IsValid())
			s.beam.AcceptInput("TurnOff", "", null, null);
		return;
	}
	local id = p.entindex();
	if (s.beam == null || !s.beam.IsValid()) {
		s.beamStart = SpawnEntityFromTable("info_target", { targetname = "hyperdm_icestart" + id, origin = p.EyePosition() - Vector(0, 0, 12) });
		s.beamStart.AcceptInput("SetParent", "!activator", p, p);
		s.beamEnd = SpawnEntityFromTable("info_target", { targetname = "hyperdm_iceend" + id, origin = target });
		s.beam = SpawnEntityFromTable("env_beam", { targetname = "hyperdm_icebeam" + id, LightningStart = "hyperdm_icestart" + id,
		                                            LightningEnd = "hyperdm_iceend" + id, texture = BeamTexture, rendercolor = BeamColor,
		                                            renderamt = 200, BoltWidth = BeamWidth, life = 0, NoiseAmplitude = 1.5, spawnflags = 0 });
	}
	s.beamEnd.SetAbsOrigin(target);
	s.beam.AcceptInput("TurnOn", "", null, null);
}

function HyperIce::Forget(p) {
	local id = p.entindex();
	if (!(id in State))
		return;
	local s = State[id];
	foreach (e in [ s.beam, s.beamStart, s.beamEnd ])
		if (e != null && e.IsValid())
			e.Kill();
	s.beam = null;
	s.beamStart = null;
	s.beamEnd = null;
}

function HyperIce::Update(p, s, now, dt, hud) {
	if (s.meter < MeterMax && now - s.spentAt >= RefillDelay)
		s.meter = s.meter + Refill * dt > MeterMax ? MeterMax : s.meter + Refill * dt;
	if (now >= s.frozenUntil && s.frost > 0.0 && now - s.frostAt > FreezeHold)
		s.frost = s.frost - FreezeDecay * dt < 0.0 ? 0.0 : s.frost - FreezeDecay * dt;
	Lag(p, s, now);
	local weapon = Holding(p);
	s.holding = weapon != null;
	if (weapon == null || now < s.frozenUntil) {
		Beam(p, s, false, null);
		return;
	}
	NetProps.SetPropFloat(weapon, "m_flNextPrimaryAttack", now + 0.5);
	NetProps.SetPropFloat(weapon, "m_flNextSecondaryAttack", now + 0.5);
	local buttons = NetProps.GetPropInt(p, "m_nButtons");
	local target = null;
	if (buttons & HyperKey.ATTACK)
		target = Wall(p, s, now);
	else if (buttons & HyperKey.ATTACK2)
		target = Ramp(p, s, now);
	Beam(p, s, target != null, target);
	if (hud)
		ShowMeter(p, s);
}

function HyperIce::ShowMeter(p, s) {
	local cells = 10;
	local filled = (s.meter / MeterMax * cells).tointeger();
	local text = "ICE [";
	for (local i = 0; i < cells; i++)
		text += i < filled ? "|" : ".";
	::HyperDM.Text(p, HudChannel, text + "]", HudEvery + 0.15, null, HudY, BeamColor);
}

function HyperIce::Tick(now) {
	local dt = ::HyperDM.LastDelta;
	local hud = now >= HudAt;
	if (hud)
		HudAt = now + HudEvery;
	foreach (p in ::HyperDM.Players())
		if (::HyperDM.Playing(p))
			try { Update(p, StateOf(p), now, dt, hud); } catch (e) { ::HyperDM.Log("ice failed: " + e); }
	foreach (id, b in clone Blocks) {
		if (!b.ent.IsValid()) {
			delete Blocks[id];
			continue;
		}
		local age = now - b.born;
		if (age >= Life)
			Shatter(b.ent, false);
		else if (!b.melting && age >= Life - Melt) {
			b.melting = true;
			b.ent.SetModelScale(0.05, Melt);
		}
	}
}

function HyperIce::Loosen(ent) {
	local id = ent.entindex();
	if (!(id in Blocks) || Blocks[id].loose)
		return false;
	Blocks[id].loose = true;
	ent.AcceptInput("EnableMotion", "", null, null);
	return true;
}

function HyperIce::OnGameEvent_player_hurt(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	if (victim == null)
		return;
	local s = StateOf(victim);
	local damage = ::HyperDM.Hurt(params);
	if (Adding || params.health <= 0 || damage <= 0 || Time() >= s.frozenUntil)
		return;
	local attacker = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (attacker == null || attacker == victim)
		return;
	s.frozenUntil = 0.0;
	s.frost = 0.0;
	EmitSoundOn(Sounds.Shatter, victim);
	Adding = true;
	try { victim.TakeDamage(damage, 0, attacker); } catch (e) { ::HyperDM.Log("shatter damage failed: " + e); }
	Adding = false;
}

function HyperIce::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	local s = StateOf(p);
	s.meter = MeterMax;
	s.frost = 0.0;
	s.frozenUntil = 0.0;
	p.KeyValueFromString("rendercolor", "255 255 255");
}

function HyperIce::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Forget(p);
}

function HyperIce::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	Forget(p);
	local s = StateOf(p);
	foreach (b in s.blocks)
		if (b.IsValid())
			Shatter(b, false);
	delete State[p.entindex()];
}

::HyperDM.Register(HyperIce);
