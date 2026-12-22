::HyperBots <- {
	Id = "bots",
	Fill = 8,
	Prefix = "[BOT] ",
	Names = [ "Kleiner", "Barney", "Grigori", "Eli", "Magnusson", "Odessa", "Uriah", "Mossman", "Laszlo", "Griggs", "Sheckley", "Lamarr",
	          "Rosenberg", "Colette", "Bubb", "Cubbage" ],
	Difficulty = 1,
	WaitForHumans = true,

	LabelEvery = 1.0,
	RampEvery = 4.0,

	Named = {},
	Next = 0,
	LabelAt = 0.0,
	Quota = 0,
	RampAt = 0.0
}

function HyperBots::Start() {
	SendToServerConsole("hl2mp_bot_quota_mode fill");
	SendToServerConsole("hl2mp_bot_join_after_player " + (WaitForHumans ? 1 : 0));
	SendToServerConsole("hl2mp_bot_difficulty " + Difficulty);
	SetQuota(0);
}

function HyperBots::SetQuota(n) {
	Quota = n;
	SendToServerConsole("hl2mp_bot_quota " + n);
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
	if (Quota < Fill && now >= RampAt && (!WaitForHumans || ::HyperDM.Humans() > 0)) {
		SetQuota(Quota + 1);
		RampAt = now + RampEvery;
	}
	if (now < LabelAt)
		return;
	LabelAt = now + LabelEvery;
	foreach (p in ::HyperDM.Players())
		if (IsPlayerABot(p))
			Label(p);
}

function HyperBots::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	if (p.entindex() in Named)
		delete Named[p.entindex()];
	if (!IsPlayerABot(p) && ::HyperDM.Humans() <= 1)
		SetQuota(0);
}

::HyperDM.Register(HyperBots);
