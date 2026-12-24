const GLUON_DAMAGE = 1024;

// Half-Life's gluon gun, for whoever carries the match's great gun (hyperdm_prize.nut): the same range and splash size, about twice the damage, and it runs dry.
::HyperGluon <- {
	Id = "gluon",
	// The game has no kill icon for it; this is the energy ball.
	Icon = "combine_ball",
	Range = 2048.0,
	Every = 0.1,
	Damage = 32,
	Splash = 12,
	SplashRadius = 128.0,
	Push = 60.0,
	Full = 100.0,
	Drain = 10.0,
	Refill = 8.0,
	// The hum takes over once the wind-up has played.
	HumAfter = 2.0,
	ShakeEvery = 1.5,
	Glow = "70 120 255",
	// A streaked glow, two strands wound around a thin core, and lightning.
	Beams = [ { look = "ray", width = 13.0, color = "40 80 255", amount = 200, scroll = 40 }, { look = "coil", width = 7.0, color = "90 160 255", amount = 255, scroll = 25 },
	          { look = "plain", width = 0.6, color = "120 180 255", amount = 200 }, { look = "plain", width = 0.4, color = "110 150 255", amount = 160, noise = 1.5 } ],
	// From tools/flares.py.
	Hit = "hyperdm_gluon_hit",
	Mouth = "hyperdm_gluon_muzzle",
	Flare = "sprites/light_glow02_add.vmt",
	Sounds = { Start = "weapons/gluon/egon_windup2.wav", Run = "weapons/gluon/egon_run3.wav", Off = "weapons/gluon/egon_off1.wav" },

	Left = 0.0,
	Then = 0.0,
	Firing = false,
	// Ran out with the trigger held; it lights again on the next press.
	Dry = false,
	Humming = false,
	Since = 0.0,
	HurtAt = 0.0,
	ShakeAt = 0.0,
	Parts = null,
	// The beam on the far side of a portal.
	Beyond = null,
	Burnt = {}
}

function HyperGluon::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
	PrecacheModel(Flare);
}

function HyperGluon::Play(p, sound) {
	EmitSoundEx({ sound_name = sound, entity = p, channel = 1, volume = 1.0, sound_level = 85 });
}

function HyperGluon::Light(p, from, to, name) {
	local flare = @(tag, origin, scale) SpawnEntityFromTable("env_sprite", { targetname = name + tag, origin = origin, model = Flare, rendermode = 9, scale = scale,
	                                                                         rendercolor = Glow, renderamt = 220, spawnflags = 1 });
	local start = flare("start", from, 0.12);
	local end = flare("end", to, 0.5);
	local parts = { start = start, end = end, extra = [] };
	foreach (layer in Beams)
		parts.extra.append(::HyperFx.Ray(name + "start", name + "end", layer));
	local burn = @(effect, origin, holder) (function(e) { e.AcceptInput("SetParent", "!activator", holder, holder); return e; })
		(SpawnEntityFromTable("info_particle_system", { origin = origin, effect_name = effect, start_active = 1 }));
	parts.extra.append(burn(Hit, to, end));
	parts.extra.append(burn(Mouth, from, start));
	parts.light <- SpawnEntityFromTable("light_dynamic", { origin = to, _light = Glow + " 255", brightness = 2, distance = 280, spotlight_radius = 0, pitch = -90 });
	parts.light.AcceptInput("TurnOn", "", null, null);
	return parts;
}

function HyperGluon::Aim(parts, spot, dir) {
	parts.end.SetAbsOrigin(spot - dir * 3);
	parts.light.SetAbsOrigin(spot - dir * 8);
}

function HyperGluon::Douse(parts) {
	foreach (ent in [ parts.start, parts.end, parts.light ])
		if (ent.IsValid())
			ent.Kill();
	foreach (ent in parts.extra)
		if (ent.IsValid())
			ent.Kill();
}

function HyperGluon::Reach(p, shot) {
	if (shot.doors.len() == 0) {
		if (Beyond != null)
			Douse(Beyond);
		Beyond = null;
		return;
	}
	if (Beyond == null)
		Beyond = Light(p, shot.from, shot.t.pos, "hyperdm_gluon_far" + p.entindex());
	Beyond.start.SetAbsOrigin(shot.from);
	Aim(Beyond, shot.t.pos, shot.dir);
}

function HyperGluon::Burn(p, victim, damage, dir, spot) {
	if (victim.IsPlayer()) {
		if (!::HyperDM.Enemy(p, victim))
			return;
		Burnt[victim.entindex()] <- Time();
	}
	victim.TakeDamageEx(::HyperDM.Blame(p, Icon), p, ::HyperPrize.Gun, dir * (Push * damage), spot, damage, GLUON_DAMAGE);
}

// Half-Life's beam blows its victims apart.
function HyperGluon::Burst(p) {
	local id = p.entindex();
	return id in Burnt && Time() - (delete Burnt[id]) < 0.05;
}

function HyperGluon::Hurt(p, trace, dir) {
	local struck = "enthit" in trace && trace.enthit != null && trace.enthit.GetClassname() != "worldspawn" ? trace.enthit : null;
	if (struck != null)
		Burn(p, struck, Damage, dir, trace.pos);
	foreach (other in ::HyperDM.Players())
		if (other != struck && ::HyperDM.Enemy(p, other) && (other.GetCenter() - trace.pos).Length() < SplashRadius)
			Burn(p, other, Splash, dir, trace.pos);
}

function HyperGluon::Hush(p) {
	if (!Firing)
		return;
	Firing = Humming = false;
	if (p.IsValid())
		Play(p, Sounds.Off);
	Douse(Parts);
	if (Beyond != null)
		Douse(Beyond);
	Parts = Beyond = null;
}

function HyperGluon::Fire(p, now) {
	local ahead = p.EyeAngles().Forward();
	local shot = ::HyperPortal.Follow(p.EyePosition(), ahead, Range, p);
	local trace = shot.t;
	local near = shot.doors.len() == 0 ? trace.pos : shot.doors[0].at;
	if (!Firing) {
		Firing = true;
		Since = now;
		HurtAt = now + Every;
		ShakeAt = now;
		Play(p, Sounds.Start);
		Parts = Light(p, ::HyperGrav.Muzzle(p), near, "hyperdm_gluon" + p.entindex());
		::HyperGrav.Carry(p, [ Parts.start, Parts.end, Parts.light ]);
	}
	::HyperGrav.Steady(p, Parts.start);
	Aim(Parts, near, ahead);
	Reach(p, shot);
	if (!Humming && now - Since > HumAfter) {
		Humming = true;
		Play(p, Sounds.Run);
	}
	if (now >= HurtAt) {
		HurtAt = now + Every;
		Hurt(p, trace, shot.dir);
	}
	if (now >= ShakeAt) {
		ShakeAt = now + ShakeEvery;
		ScreenShake(trace.pos, 5.0, 150.0, 0.75, 250.0, 0, true);
	}
}

function HyperGluon::Take(p) {
	Left = Full;
	Dry = false;
	Then = Time();
}

function HyperGluon::Carry(p, now, inhand, keys) {
	local passed = now - Then;
	Then = now;
	local down = inhand && (keys & HyperKey.ATTACK) != 0;
	if (!down)
		Dry = false;
	else if (Left <= 0.0)
		Dry = true;
	if (down && !Dry && NetProps.GetPropInt(p, "m_nWaterLevel") < 3) {
		Left -= Drain * passed;
		Fire(p, now);
		return Left;
	}
	Hush(p);
	Left = Left + Refill * passed < Full ? Left + Refill * passed : Full;
	return Left;
}

::HyperDM.Register(HyperGluon);
