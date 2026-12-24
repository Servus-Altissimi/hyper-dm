const TAU_BEAM = 1024;
const TAU_CHANGE_PITCH = 2;
const TAU_STOP = 4;

// Half-Life's tau cannon, for whoever carries the match's great gun (hyperdm_prize.nut).
::HyperTau <- {
	Id = "tau",
	Cells = 100.0,
	Refill = 6.0,
	RefillWait = 1.0,
	ShotEvery = 0.2,
	ShotDamage = 45.0,
	ShotCost = 2.0,
	ChargeTime = 1.5,
	ChargeDamage = 350.0,
	ChargeDrain = 10.0,
	HoldMax = 10.0,
	Kick = 5.0,

	Reach = 8192.0,
	Hits = 10,
	LeastDamage = 10.0,
	BounceBelow = 0.5,
	BlastReach = 1.75,

	BeamTexture = "sprites/laserbeam.vmt",
	BeamLife = 0.18,
	// Each beam is a white core in its colour and a wide glow, which go out one after the other. A charged one leaves a coil behind.
	ShotBeam = [ { color = "255 110 20", width = 9.0, amount = 70, life = 0.08 }, { color = "255 160 40", width = 2.4, amount = 255, life = 0.18 }, { color = "255 245 220", width = 1.0, amount = 255, life = 0.12 } ],
	ChargeBeam = [ { color = "255 110 20", width = 26.0, amount = 90, life = 0.14 }, { color = "255 170 60", width = 7.0, amount = 255, life = 0.22 }, { color = "255 250 235", width = 3.0, amount = 255, life = 0.28 },
	               { color = "255 140 40", width = 1.6, amount = 220, life = 0.45, coil = 0.26 }, { color = "255 200 120", width = 0.8, amount = 200, life = 0.35, noise = 3.0 } ],
	// From tools/flares.py.
	Effects = { Hit = "hyperdm_tau_hit", Blast = "hyperdm_tau_blast", Muzzle = "hyperdm_tau_muzzle", Charge = "hyperdm_tau_charge" },
	Coil = null,
	Light = "255 170 60",
	Sounds = { Fire = "weapons/gauss/fire1.wav", Charge = "weapons/gauss/chargeloop.wav", Empty = "weapons/pistol/pistol_empty.wav" },

	Left = 0.0,
	ShotAt = 0.0,
	ChargedAt = -1.0,
	Pitch = 100,
	UsedAt = 0.0,
	Then = 0.0,
	Beams = 0
}

function HyperTau::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
	PrecacheModel(BeamTexture);
}

function HyperTau::Animate(p, name) {
	local view = NetProps.GetPropEntityArray(p, "m_hViewModel", 0);
	if (view == null)
		return;
	// The client starts an animation only when its number changes, so tools/again.py gives those that repeat a twin.
	local number = view.LookupSequence(name);
	if (number == view.GetSequence()) {
		local twin = view.LookupSequence(name + "_again");
		number = twin < 0 ? number : twin;
	}
	view.ResetSequence(number);
	NetProps.SetPropFloat(view, "m_flCycle", 0.0);
	NetProps.SetPropInt(view, "m_nAnimationParity", (NetProps.GetPropInt(view, "m_nAnimationParity") + 1) & 7);
	local gun = NetProps.GetPropEntity(p, "m_hActiveWeapon");
	if (gun != null)
		NetProps.SetPropFloat(gun, "m_flTimeWeaponIdle", Time() + view.GetSequenceDuration(number));
}

function HyperTau::Play(p, sound, pitch = 100, flags = 0) {
	EmitSoundEx({ sound_name = sound, entity = p, channel = 1, volume = 1.0, sound_level = 85, pitch = pitch, flags = flags });
}

function HyperTau::Hush(p) {
	if (ChargedAt >= 0.0)
		Silence(p, Sounds.Charge);
	ChargedAt = -1.0;
	if (Coil != null && Coil.IsValid())
		Coil.Kill();
	Coil = null;
}

// The game's own way to stop a sound knows only sound scripts, not files.
function HyperTau::Silence(p, sound) {
	if (p != null && p.IsValid())
		Play(p, sound, 100, TAU_STOP);
}

// Tells the players only of steps they can hear. Returns the pitch they have now.
function HyperTau::Hum(p, sound, had, pitch) {
	pitch -= pitch % 5;
	if (pitch != had)
		Play(p, sound, pitch, TAU_CHANGE_PITCH);
	return pitch;
}

function HyperTau::Beam(from, to, look) {
	local name = "hyperdm_tau" + (::HyperTau.Beams++ % 64);
	local ents = [ SpawnEntityFromTable("info_target", { targetname = name + "a", origin = from }), SpawnEntityFromTable("info_target", { targetname = name + "b", origin = to }) ];
	local longest = 0.0;
	foreach (layer in look) {
		local coil = "coil" in layer;
		local beam = SpawnEntityFromTable("env_beam", { LightningStart = name + "a", LightningEnd = name + "b", texture = BeamTexture, rendercolor = layer.color, renderamt = layer.amount,
		                                                BoltWidth = layer.width, life = 0, NoiseAmplitude = coil ? layer.coil : "noise" in layer ? layer.noise : 0, spawnflags = 1 });
		if (coil)
			NetProps.SetPropInt(beam, "m_nBeamFlags", NetProps.GetPropInt(beam, "m_nBeamFlags") | GLUON_SINE);
		beam.AcceptInput("TurnOn", "", null, null);
		EntFireByHandle(beam, "Kill", "", layer.life, null, null);
		longest = layer.life > longest ? layer.life : longest;
	}
	foreach (ent in ents)
		EntFireByHandle(ent, "Kill", "", longest, null, null);
}

function HyperTau::Burn(p, victim, damage, dir, spot) {
	if (victim.IsPlayer() && !::HyperDM.Enemy(p, victim))
		return;
	victim.TakeDamageEx(p, p, ::HyperPrize.Gun, dir * (damage * 60.0), spot, damage, TAU_BEAM);
}

function HyperTau::Blast(p, spot, damage, reach) {
	foreach (other in ::HyperDM.Players()) {
		if (!::HyperDM.Enemy(p, other))
			continue;
		local way = other.GetCenter() - spot;
		local far = way.Norm();
		if (far < reach && !Ray(spot, other.GetCenter(), other).hit)
			Burn(p, other, damage * (1.0 - far / reach), way, spot);
	}
}

function HyperTau::Ray(from, to, ignore) {
	local t = { start = from, end = to, mask = HyperMask.SHOT, ignore = ignore };
	TraceLineEx(t);
	return t;
}

// Where the beam leaves the wall it entered at spot, or null when there is no other side.
function HyperTau::Exit(spot, dir) {
	local beyond = Ray(spot + dir * 8, spot + dir * Reach, null);
	if ("allsolid" in beyond && beyond.allsolid)
		return null;
	local back = Ray(beyond.pos, spot, null);
	return back.hit ? back.pos : null;
}

function HyperTau::Fire(p, damage, charged) {
	local look = charged ? ChargeBeam : ShotBeam;
	local from = p.EyePosition();
	local dir = p.EyeAngles().Forward();
	local near = ::HyperGrav.Muzzle(p);
	local ignore = p;
	local punched = false;
	::HyperFx.Burst(Effects.Muzzle, near, dir);
	for (local i = 0; i < Hits && damage > LeastDamage; i++) {
		local t = Ray(from, from + dir * Reach, ignore);
		local door = ::HyperPortal.Door(from, dir, t);
		if (door != null) {
			Beam(near, door.at, look);
			near = from = door.out;
			dir = door.dir;
			ignore = p;
			continue;
		}
		Beam(near, t.pos, look);
		if (!t.hit)
			break;
		near = t.pos;
		::HyperFx.Flash(t.pos - dir * 8, Light, charged ? 3 : 1, charged ? 320 : 150, BeamLife);
		local struck = ("enthit" in t) ? t.enthit : null;
		local wall = struck == null || struck.GetClassname() == "worldspawn" || !struck.IsPlayer() && NetProps.GetPropInt(struck, "m_takedamage") == 0;
		::HyperFx.Burst(charged ? Effects.Blast : Effects.Hit, t.pos, wall ? t.plane_normal : dir * -1);
		if (!wall) {
			Burn(p, struck, damage, dir, t.pos);
			from = t.pos + dir;
			ignore = struck;
			continue;
		}
		ignore = null;
		local facing = -dir.Dot(t.plane_normal);
		if (facing < BounceBelow) {
			dir = dir + t.plane_normal * (2.0 * facing);
			dir.Norm();
			from = t.pos + dir;
			Blast(p, t.pos + t.plane_normal * 4, damage * facing, damage * facing * 2.5);
			damage *= 1.0 - facing;
			continue;
		}
		local out = charged && !punched ? Exit(t.pos, dir) : null;
		if (out == null || (out - t.pos).Length() >= damage)
			break;
		punched = true;
		damage -= (out - t.pos).Length();
		Blast(p, out + dir * 8, damage, damage * BlastReach);
		near = out;
		from = out + dir;
	}
	Play(p, Sounds.Fire);
	Animate(p, charged ? "fire2" : "fire");
	p.ViewPunch(QAngle(-2, 0, 0));
}

function HyperTau::Release(p, now) {
	local held = now - ChargedAt;
	local damage = ChargeDamage * (held < ChargeTime ? held / ChargeTime : 1.0);
	Hush(p);
	ShotAt = now + ShotEvery * 2.0;
	if (damage <= LeastDamage)
		return;
	p.SetAbsVelocity(p.GetAbsVelocity() - p.EyeAngles().Forward() * (damage * Kick));
	Fire(p, damage, true);
}

function HyperTau::Charge(p, now, passed) {
	if (ChargedAt < 0.0) {
		ChargedAt = now;
		Pitch = 100;
		Play(p, Sounds.Charge);
		Animate(p, "spinup");
		Coil = SpawnEntityFromTable("info_particle_system", { origin = ::HyperGrav.Muzzle(p), effect_name = Effects.Charge, start_active = 1 });
		::HyperGrav.Carry(p, [ Coil ]);
	}
	if (Coil != null && Coil.IsValid())
		::HyperGrav.Steady(p, Coil);
	local held = now - ChargedAt;
	local share = held < ChargeTime ? held / ChargeTime : 1.0;
	Pitch = Hum(p, Sounds.Charge, Pitch, (100 + share * 120).tointeger());
	if (share < 1.0)
		Left -= ChargeDrain * passed;
	if (Left <= 0.0 || held >= HoldMax)
		Release(p, now);
}

function HyperTau::Use(p, now, passed, keys) {
	if (ChargedAt >= 0.0 || (keys & HyperKey.ATTACK2) != 0 && now >= ShotAt && Left >= ShotCost) {
		UsedAt = now;
		if ((keys & HyperKey.ATTACK2) != 0)
			Charge(p, now, passed);
		else
			Release(p, now);
	}
	else if ((keys & HyperKey.ATTACK) != 0 && now >= ShotAt) {
		ShotAt = now + ShotEvery;
		if (Left < ShotCost)
			Play(p, Sounds.Empty);
		else {
			UsedAt = now;
			Left -= ShotCost;
			Fire(p, ShotDamage, false);
		}
	}
}

function HyperTau::Take(p) {
	Left = Cells;
	Then = Time();
	ChargedAt = -1.0;
}

function HyperTau::Carry(p, now, inhand, keys) {
	local passed = now - Then;
	Then = now;
	if (inhand)
		Use(p, now, passed, keys);
	else
		Hush(p);
	if (now - UsedAt > RefillWait)
		Left = Left + Refill * passed < Cells ? Left + Refill * passed : Cells;
	return Left;
}

::HyperDM.Register(HyperTau);
