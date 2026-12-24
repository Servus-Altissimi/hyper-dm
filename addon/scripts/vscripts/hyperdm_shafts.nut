::HyperShafts <- {
	Id = "shafts",
	Path = "models/effects/vol_light",
	Strength = 0.45,
	// With more than this many they overlap, and each one gets fainter.
	Crowd = 12,
	FadeFrom = 1800,
	FadeTo = 2400,

	// A player this far on either side of an opening and this close under its middle walks through it.
	Walk = 40.0,
	Sill = 130.0,

	Dust = "particle/sparkles.vmt",
	DustAlpha = 70,
	DustSize = 0.14,
	DustRate = 7,
	// Units a second, and how far a speck falls before it is gone.
	DustSpeed = 2.5,
	DustFall = 30,

	First = null
}

function HyperShafts::Here() {
	local name = ::HyperDM.Place();
	return name in ::HyperWindows ? ::HyperWindows[name] : null;
}

function HyperShafts::Precache() {
	local here = Here();
	if (here != null)
		foreach (place in here.places)
			PrecacheModel(Path + place[0] + ".mdl");
	PrecacheModel(Dust);
}

// Whether a player can walk through from this side. Light through a doorway looks like a ray out of nowhere.
function HyperShafts::Passes(at, way) {
	local from = at - way * Walk, down = { start = from, end = from - Vector(0, 0, Sill), mask = HyperMask.SOLID };
	TraceLineEx(down);
	if (!down.hit)
		return false;
	local foot = down.pos + Vector(0, 0, 20);
	local walk = { start = foot, end = foot + way * (Walk * 2), hullmin = Vector(-12, -12, 0), hullmax = Vector(12, 12, 50), mask = HyperMask.SOLID };
	TraceHull(walk);
	return !walk.hit && !("startsolid" in walk && walk.startsolid);
}

function HyperShafts::Doorway(at, angles) {
	local yaw = angles.y * 0.0174533, way = Vector(cos(yaw), sin(yaw), 0);
	return Passes(at, way) && Passes(at, way * -1.0);
}

// Specks that sink slowly through the middle of a shaft.
function HyperShafts::Motes(place, angles, color) {
	local size = split(place[0], "x"), wide = size[0].tofloat() * place[1], long = size[1].tofloat() * place[1];
	SpawnEntityFromTable("env_smokestack", { origin = place[2] - angles.Up() * (long * 0.45) + Vector(0, 0, DustFall * 0.5), angles = QAngle(180, 0, 0), InitialState = 1, SmokeMaterial = Dust,
	                                         BaseSpread = wide * 0.35, SpreadSpeed = 1, Speed = DustSpeed, StartSize = DustSize, EndSize = DustSize, Rate = DustRate, JetLength = DustFall,
	                                         Twist = 1, rendercolor = color[0] + " " + color[1] + " " + color[2], renderamt = DustAlpha });
}

function HyperShafts::Place(here) {
	local color = "", count = here.places.len(), strength = count > Crowd ? Strength * Crowd / count : Strength;
	foreach (part in here.color)
		color += (part * strength).tointeger() + " ";
	foreach (place in here.places) {
		if (Doorway(place[2], here.angles))
			continue;
		Motes(place, here.angles, here.color);
		local shaft = SpawnEntityFromTable("prop_dynamic", { model = Path + place[0] + ".mdl", modelscale = place[1], origin = place[2], angles = here.angles, rendercolor = color,
		                                                     solid = 0, disableshadows = 1, fademindist = FadeFrom, fademaxdist = FadeTo });
		if (First == null || !First.IsValid())
			First = shaft;
	}
}

function HyperShafts::Tick(now) {
	if (First != null && First.IsValid())
		return;
	local here = Here();
	if (here != null)
		Place(here);
}

::HyperDM.Register(HyperShafts);
