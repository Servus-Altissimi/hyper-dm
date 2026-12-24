::HyperShafts <- {
	Id = "shafts",
	Path = "models/effects/vol_light",
	Strength = 0.5,
	// With more than this many they overlap, and each one gets fainter.
	Crowd = 8,
	FadeFrom = 1800,
	FadeTo = 2400,

	First = null
}

function HyperShafts::Here() {
	local name = GetMapName(), at = name.find("_");
	name = at == null ? name : name.slice(at + 1);
	return name in ::HyperWindows ? ::HyperWindows[name] : null;
}

function HyperShafts::Precache() {
	local here = Here();
	if (here != null)
		foreach (place in here.places)
			PrecacheModel(Path + place[0] + ".mdl");
}

function HyperShafts::Place(here) {
	local color = "", count = here.places.len(), strength = count > Crowd ? Strength * Crowd / count : Strength;
	foreach (part in here.color)
		color += (part * strength).tointeger() + " ";
	foreach (place in here.places) {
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
