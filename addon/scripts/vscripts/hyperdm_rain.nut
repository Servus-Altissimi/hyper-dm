// Rain on the maps that carry it: a shower on every square of ground that is open to the sky.
::HyperRain <- {
	Id = "rain",
	Every = 1.0,
	Effect = "hyperdm_rain_",
	Loop = "ambient/water/water_flow_loop1.wav",
	Volume = 0.1,

	First = null,
	Heard = {}
}

function HyperRain::Here() {
	local name = ::HyperDM.Place();
	return name in ::HyperShowers ? ::HyperShowers[name] : null;
}

function HyperRain::Precache() {
	if (Here() != null)
		PrecacheSound(Loop);
}

function HyperRain::Pour(here) {
	foreach (square in here) {
		local shower = SpawnEntityFromTable("info_particle_system", { origin = square[1], effect_name = Effect + square[0], start_active = 1 });
		if (First == null || !First.IsValid())
			First = shower;
	}
}

function HyperRain::Tick(now) {
	local here = Here();
	if (here == null)
		return;
	if (First == null || !First.IsValid())
		Pour(here);
	foreach (p in ::HyperDM.Players()) {
		local id = ::HyperDM.Userid(p);
		if (IsPlayerABot(p) || id in Heard)
			continue;
		Heard[id] <- true;
		EmitSoundEx({ sound_name = Loop, entity = p, channel = 6, volume = Volume, sound_level = 0, filter_type = 4 });
	}
}

::HyperDM.Register(HyperRain);
