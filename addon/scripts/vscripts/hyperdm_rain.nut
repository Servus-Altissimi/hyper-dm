// Rain on the maps that have it. It stops at whatever is solid, so roofs keep it out.
::HyperRain <- {
	Id = "rain",
	Every = 1.0,
	Maps = [ "overwatch" ],
	// One is thin, and the game does not let it be thicker.
	Layers = 3,
	// The game wants a brush for it, which every map has as its first one. The size is set after that.
	Brush = "*1",
	Half = 16000,
	Loop = "ambient/water/water_flow_loop1.wav",
	Volume = 0.1,

	Cloud = null,
	Heard = {}
}

function HyperRain::Here() {
	return Maps.find(::HyperDM.Place()) != null;
}

function HyperRain::Precache() {
	if (Here())
		PrecacheSound(Loop);
}

function HyperRain::Pour() {
	for (local i = 0; i < Layers; i++) {
		Cloud = SpawnEntityFromTable("func_precipitation", { model = Brush, origin = Vector(0, 0, 0), preciptype = 0, renderamt = 255 });
		Cloud.SetSize(Vector(-Half, -Half, -Half), Vector(Half, Half, Half));
	}
}

function HyperRain::Tick(now) {
	if (!Here())
		return;
	if (Cloud == null || !Cloud.IsValid())
		Pour();
	foreach (p in ::HyperDM.Players()) {
		local id = ::HyperDM.Userid(p);
		if (IsPlayerABot(p) || id in Heard)
			continue;
		Heard[id] <- true;
		EmitSoundEx({ sound_name = Loop, entity = p, channel = 6, volume = Volume, sound_level = 0, filter_type = 4 });
	}
}

::HyperDM.Register(HyperRain);
