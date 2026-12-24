// The mod's logo, painted on a wall of every map. The paint comes from tools/sign.py.
::HyperSign <- {
	Id = "sign",
	Model = "models/hyperdm/sign.mdl",
	// The middle of the paint, and where it faces.
	Spots = {
		lockdown = [ Vector(-3532.21, 4383.97, 247), -90 ],
		overwatch = [ Vector(8319.97, 6875.96, 119), 180 ],
		powerhouse = [ Vector(-671.793, -1079.97, 143), 90 ],
		resistance = [ Vector(359.408, 677.031, -1105), 90 ],
		runoff = [ Vector(10860, 4023.97, -320), -90 ],
		steamlab = [ Vector(-2531.97, 1666.88, 1173), 0 ],
		underpass = [ Vector(-719.969, -2525.57, -318), 0 ]
	}
}

function HyperSign::Precache() {
	PrecacheModel(Model);
}

function HyperSign::Start() {
	local place = ::HyperDM.Place();
	if (place in Spots)
		SpawnEntityFromTable("prop_dynamic", { targetname = "hyperdm_sign", model = Model, origin = Spots[place][0], angles = QAngle(0, Spots[place][1], 0), solid = 0, disableshadows = 1 });
}

::HyperDM.Register(HyperSign);
