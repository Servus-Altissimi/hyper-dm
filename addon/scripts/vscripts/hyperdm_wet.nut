// Steps in a puddle splash, and boots stay wet for a few steps after.
::HyperWet <- {
	Id = "wet",
	Sounds = [ "player/footsteps/slosh1.wav", "player/footsteps/slosh2.wav", "player/footsteps/slosh3.wav", "player/footsteps/slosh4.wav" ],
	Volume = 0.55,
	Level = 70,
	// Steps until the boots are dry.
	Dry = 6,
	// The feet are this close to the floor of a puddle.
	Height = 12.0,

	Here = null,
	Feet = {}
}

function HyperWet::Precache() {
	foreach (sound in Sounds)
		PrecacheSound(sound);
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
	if (In(p.GetOrigin()))
		foot.wet = Dry + 1;
	if (foot.wet == 0)
		return;
	local share = foot.wet-- / (Dry + 1.0);
	EmitSoundEx({ sound_name = Sounds[RandomInt(0, Sounds.len() - 1)], entity = p, channel = 0, volume = Volume * share, sound_level = Level, pitch = RandomInt(95, 108) });
}

function HyperWet::Tick(now) {
	if (Here.len() == 0)
		return;
	foreach (p in ::HyperDM.Players()) {
		if (!::HyperDM.Playing(p))
			continue;
		// The game turns this over with every step that can be heard.
		local id = p.entindex(), side = NetProps.GetPropInt(p, "m_Local.m_nStepside");
		if (!(id in Feet))
			Feet[id] <- { side = side, wet = 0 };
		local foot = Feet[id];
		if (foot.side == side)
			continue;
		foot.side = side;
		Step(p, foot);
	}
}

::HyperDM.Register(HyperWet);
