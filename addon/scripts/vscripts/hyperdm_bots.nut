::HyperBots <- {
	Id = "bots",
	Fill = 8,
	Prefix = "[BOT] ",
	Names = [ "Kleiner", "Barney", "Grigori", "Eli", "Magnusson", "Odessa", "Uriah", "Mossman", "Laszlo", "Griggs", "Sheckley", "Lamarr",
	          "Rosenberg", "Colette", "Bubb", "Cubbage" ],
	Difficulty = 1,
	WaitForHumans = true,

	LabelEvery = 1.0,

	Named = {},
	Next = 0,
	LabelAt = 0.0
}

function HyperBots::Start() {
	SendToServerConsole("hl2mp_bot_quota_mode fill");
	SendToServerConsole("hl2mp_bot_join_after_player " + (WaitForHumans ? 1 : 0));
	SendToServerConsole("hl2mp_bot_difficulty " + Difficulty);
	SendToServerConsole("hl2mp_bot_quota " + Fill);
}

function HyperBots::Label(p) {
	local id = p.entindex();
	if (!(id in Named)) {
		Named[id] <- Prefix + Names[Next % Names.len()];
		Next++;
	}
	if (::HyperDM.Name(p) != Named[id])
		SetFakeClientConVarValue(p, "name", Named[id]);
}

function HyperBots::Tick(now) {
	if (now < LabelAt)
		return;
	LabelAt = now + LabelEvery;
	foreach (p in ::HyperDM.Players())
		if (IsPlayerABot(p))
			Label(p);
}

function HyperBots::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p.entindex() in Named)
		delete Named[p.entindex()];
}

::HyperDM.Register(HyperBots);
