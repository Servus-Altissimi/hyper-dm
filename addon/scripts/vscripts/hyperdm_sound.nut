const STOP_SOUND = 4;

// What a player hears of the match: the Overwatch counts down, Half-Life's theme plays over the final stretch, and a heart beats at low health.
::HyperSound <- {
	Id = "sound",
	Every = 0.25,
	// Seconds left, and the line for it.
	Lines = [ { left = 180.0, sound = "npc/overwatch/cityvoice/fcitadel_3minutestosingularity.wav" }, { left = 60.0, sound = "npc/overwatch/cityvoice/fcitadel_1minutetosingularity.wav" } ],
	// "Hazardous Environments", as long as the stretch it covers.
	Theme = "#music/hl1_song11.mp3",
	Final = 35.0,
	// It also starts when a team is this close to the goal.
	Close = 10,
	ThemeVolume = 0.6,
	Heart = "player/heartbeat1.wav",
	Weak = 30,
	// Seconds between beats, from barely weak to nearly dead.
	Beat = [ 1.1, 0.6 ],

	At = 0.0,
	Said = 0,
	Themed = false,
	Beats = {}
}

function HyperSound::Precache() {
	PrecacheSound(Theme);
	PrecacheSound(Heart);
	foreach (line in Lines)
		PrecacheSound(line.sound);
}

function HyperSound::All(sound, channel, volume, flags = 0) {
	foreach (p in ::HyperDM.Players())
		if (!IsPlayerABot(p))
			EmitSoundEx({ sound_name = sound, entity = p, channel = channel, volume = volume, sound_level = 0, filter_type = 4, flags = flags });
}

function HyperSound::Best() {
	local combine = ::HyperHud.Score(HyperTeam.COMBINE), rebels = ::HyperHud.Score(HyperTeam.REBELS);
	return combine > rebels ? combine : rebels;
}

function HyperSound::Announce(left) {
	local due = null;
	while (Said < Lines.len() && left <= Lines[Said].left)
		due = Lines[Said++];
	// A line whose moment passed unseen, on a short match, stays unsaid.
	if (due != null && left > due.left - 5.0)
		All(due.sound, 6, 0.8);
}

function HyperSound::Throb(now) {
	foreach (p in ::HyperDM.Players()) {
		if (IsPlayerABot(p) || !::HyperDM.Playing(p) || p.GetHealth() > Weak)
			continue;
		local id = p.entindex();
		if (id in Beats && now < Beats[id])
			continue;
		Beats[id] <- now + Beat[1] + (Beat[0] - Beat[1]) * p.GetHealth() / Weak;
		EmitSoundEx({ sound_name = Heart, entity = p, channel = 0, volume = 0.7, sound_level = 0, filter_type = 4 });
	}
}

function HyperSound::Tick(now) {
	if (now < At)
		return;
	if (::HyperWin.Winner != null) {
		// The winner has a tune of its own.
		if (Themed)
			All(Theme, 0, 0.0, STOP_SOUND);
		Themed = false;
		return;
	}
	At = now + Every;
	Throb(now);
	if (!::HyperDM.Teamplay() || ::HyperWin.Length() <= 0)
		return;
	local left = ::HyperHud.Left(now);
	Announce(left);
	if (!Themed && (left <= Final || Best() >= ::HyperWin.Goal - Close)) {
		Themed = true;
		All(Theme, 0, ThemeVolume);
	}
}

::HyperDM.Register(HyperSound);
