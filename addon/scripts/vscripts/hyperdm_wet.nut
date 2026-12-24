// Steps (hyperdm_steps.nut) and bullets in a puddle splash, and boots stay wet and leave prints for a few steps after.
::HyperWet <- {
	Id = "wet",
	Sounds = [ "player/footsteps/slosh1.wav", "player/footsteps/slosh2.wav", "player/footsteps/slosh3.wav", "player/footsteps/slosh4.wav" ],
	Volume = 0.3,
	Level = 70,
	// Steps until the boots are dry.
	Dry = 6,
	// The feet are this close to the floor of a puddle.
	Height = 12.0,

	// The sizes of a bullet's splash and of a sprinting foot's.
	Splash = 5.0,
	Stomp = 3.0,
	Fast = 300.0,
	Reach = 4096.0,

	Print = "sprites/hyperdm_print.vmt",
	PrintSize = 0.2,
	PrintAlpha = 170,
	// Seconds, in which a print dries in a few steps.
	PrintLife = 9.0,
	PrintSteps = 6,
	PrintMax = 60,
	// From the middle of the body to a foot.
	Stance = 5.0,

	Prints = [],
	Pond = null,
	Here = null
}

function HyperWet::Precache() {
	foreach (sound in Sounds)
		PrecacheSound(sound);
	PrecacheModel(Print);
	local name = ::HyperDM.Place();
	Here = name in ::HyperPuddles ? ::HyperPuddles[name] : [];
}

function HyperWet::In(spot) {
	foreach (puddle in Here) {
		local off = spot - puddle[0];
		if (off.z < -Height || off.z > Height)
			continue;
		local turn = puddle[3] * 0.0174533;
		local x = (off.x * cos(turn) + off.y * sin(turn)) / puddle[1], y = (off.y * cos(turn) - off.x * sin(turn)) / puddle[2];
		if (x * x + y * y <= 1.0)
			return true;
	}
	return false;
}

function HyperWet::Step(p, foot) {
	local inside = In(p.GetOrigin());
	if (inside)
		foot.wet = Dry + 1;
	if (foot.wet == 0)
		return;
	local share = foot.wet-- / (Dry + 1.0);
	if (inside) {
		if (p.GetAbsVelocity().Length2D() > Fast)
			Spray(p.GetOrigin(), Stomp);
	}
	else
		Stamp(p, foot.left, share);
	EmitSoundEx({ sound_name = Sounds[RandomInt(0, Sounds.len() - 1)], entity = p, channel = 0, volume = Volume * share, sound_level = Level, pitch = RandomInt(95, 108) });
}

function HyperWet::Stamp(p, left, share) {
	local way = p.GetAbsVelocity();
	way.z = 0;
	if (way.Norm() < 1.0)
		return;
	local at = p.GetOrigin() + Vector(-way.y, way.x, 0) * (left ? Stance : -Stance);
	local t = { start = at + Vector(0, 0, 16), end = at - Vector(0, 0, 16), mask = HyperMask.BRUSH };
	TraceLineEx(t);
	if (!t.hit || t.plane_normal.z < 0.99)
		return;
	while (Prints.len() >= PrintMax) {
		local old = Prints.remove(0);
		if (old.IsValid())
			old.Kill();
	}
	local alpha = PrintAlpha * share;
	local print = SpawnEntityFromTable("env_sprite_oriented", { model = Print, origin = t.pos + Vector(0, 0, 0.4), angles = QAngle(-90, atan2(way.y, way.x) * 57.29578, 0),
	                                                            rendermode = 2, renderamt = alpha.tointeger(), scale = PrintSize, spawnflags = 1 });
	for (local i = 1; i < PrintSteps; i++)
		EntFireByHandle(print, "Alpha", (alpha * (PrintSteps - i) / PrintSteps).tointeger().tostring(), PrintLife * i / PrintSteps, null, null);
	EntFireByHandle(print, "Kill", "", PrintLife, null, null);
	Prints.append(print);
}

function HyperWet::Spray(spot, size) {
	if (Pond == null || !Pond.IsValid())
		Pond = SpawnEntityFromTable("env_splash", { targetname = "hyperdm_splash" });
	Pond.KeyValueFromFloat("scale", size);
	Pond.SetAbsOrigin(spot);
	Pond.AcceptInput("Splash", "", null, null);
}

function HyperWet::Shot(p) {
	if (Here.len() == 0)
		return;
	local eye = p.EyePosition(), t = { start = eye, end = eye + p.EyeAngles().Forward() * Reach, mask = HyperMask.SHOT, ignore = p };
	TraceLineEx(t);
	if (!t.hit || !In(t.pos))
		return;
	Spray(t.pos, Splash);
}

::HyperDM.Register(HyperWet);
