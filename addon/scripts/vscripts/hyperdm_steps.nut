const STEPS_DUCKING = 2;
const STEPS_LADDER = 9;

// The game's own footsteps run loud and fast above a speed of 220, which walking is here. Its steps are off, and these play the same sounds by the same rules, softer.
::HyperSteps <- {
	Id = "steps",
	// By m_iPlayerSoundType. Left feet have the odd numbers.
	Boots = [ "npc/footsteps/hardboot_generic", "npc/combine_soldier/gear", "npc/metropolice/gear" ],
	Level = 75,
	// What a floor adds to the boots, by its number in the game's list of surfaces. Concrete and the rest leave them as they are.
	Floors = { metal = [ 1, 3, 4, 5, 8, 82 ], metalgrate = [ 6 ], duct = [ 2, 7, 29, 66, 67, 68 ], dirt = [ 9, 44, 46 ], mud = [ 10, 11, 23 ], grass = [ 12 ], tile = [ 13 ],
	           wood = [ 14, 15, 16, 17, 18, 19, 20, 27 ], woodpanel = [ 21 ], gravel = [ 34 ], chainlink = [ 37, 38 ], sand = [ 54 ], ladder = [ 26 ] },
	// On those floors the boots are this much softer.
	Under = 0.5,
	// Speeds: nothing is heard below the first, and the second is a sprint.
	Slowest = 90.0,
	Fast = 300.0,
	Walk = { volume = 0.2, every = 0.4 },
	Run = { volume = 0.32, every = 0.32 },
	Ladder = { volume = 0.25, every = 0.4 },
	Jump = 0.25,
	Land = 0.35,
	// Speeds up of a jump and down of a landing that is heard.
	Leap = 100.0,
	Drop = 350.0,

	Names = {},
	Feet = {}
}

function HyperSteps::Precache() {
	foreach (boot in Boots)
		for (local i = 1; i <= 6; i++)
			PrecacheSound(boot + i + ".wav");
	foreach (name, kinds in Floors) {
		for (local i = 1; i <= 4; i++)
			PrecacheSound("player/footsteps/" + name + i + ".wav");
		foreach (kind in kinds)
			Names[kind] <- name;
	}
}

function HyperSteps::Start() {
	SendToServerConsole("sv_footsteps 0");
}

function HyperSteps::Floor(p) {
	if (p.GetMoveType() == STEPS_LADDER)
		return "ladder";
	local at = p.GetOrigin(), t = { start = at + Vector(0, 0, 16), end = at - Vector(0, 0, 40), mask = HyperMask.SOLID, ignore = p };
	TraceLineEx(t);
	return t.hit && t.surface_props in Names ? Names[t.surface_props] : null;
}

function HyperSteps::Play(p, foot, volume) {
	foot.left = !foot.left;
	local kind = NetProps.GetPropInt(p, "m_iPlayerSoundType");
	local boot = Boots[kind >= 0 && kind < Boots.len() ? kind : 0];
	local floor = Floor(p);
	if (floor != null) {
		EmitSoundEx({ sound_name = "player/footsteps/" + floor + (RandomInt(0, 1) * 2 + (foot.left ? 1 : 2)) + ".wav", entity = p, channel = 0, volume = volume, sound_level = Level, pitch = RandomInt(95, 105) });
		volume *= Under;
	}
	EmitSoundEx({ sound_name = boot + (RandomInt(0, 2) * 2 + (foot.left ? 1 : 2)) + ".wav", entity = p, channel = 4, volume = volume, sound_level = Level, pitch = RandomInt(95, 105) });
	::HyperWet.Step(p, foot);
}

function HyperSteps::Gait(p, speed, ground) {
	if (p.GetMoveType() == STEPS_LADDER)
		return speed < Slowest ? null : Ladder;
	if (!ground || speed < Slowest || (p.GetFlags() & STEPS_DUCKING))
		return null;
	return speed < Fast ? Walk : Run;
}

function HyperSteps::Follow(p, now) {
	local id = p.entindex(), vel = p.GetAbsVelocity(), ground = NetProps.GetPropEntity(p, "m_hGroundEntity") != null;
	if (!(id in Feet))
		Feet[id] <- { left = false, next = 0.0, ground = ground, down = 0.0, wet = 0 };
	local foot = Feet[id], was = foot.ground, down = foot.down;
	foot.ground = ground;
	foot.down = ground ? 0.0 : -vel.z;
	if (was != ground) {
		if (ground ? down < Drop : vel.z < Leap)
			return;
		Play(p, foot, ground ? Land : Jump);
		foot.next = now + Walk.every;
		return;
	}
	local gait = Gait(p, vel.Length(), ground);
	if (gait == null || now < foot.next)
		return;
	foot.next = now + gait.every;
	Play(p, foot, gait.volume);
}

function HyperSteps::Tick(now) {
	foreach (p in ::HyperDM.Players())
		if (::HyperDM.Playing(p))
			Follow(p, now);
}

::HyperDM.Register(HyperSteps);
