::HyperBots <- {
	Id = "bots",
	Fill = 12,
	Prefix = "[BOT] ",
	Names = [ "Kleiner", "Barney", "Grigori", "Eli", "Magnusson", "Odessa", "Uriah", "Mossman", "Laszlo", "Griggs", "Sheckley", "Lamarr",
	          "Rosenberg", "Colette", "Bubb", "Cubbage", "Alyx", "Breen", "Russell", "Noriko", "Winston", "Leon", "Simmons", "Keller", "Green",
	          "Cross" ],
	Difficulty = 1,
	// Degrees their aim is nudged off, and how often.
	Sway = 1.2,
	SwayEvery = 0.2,
	WaitForHumans = true,
	Combine = 2,
	Rebels = 3,

	LabelEvery = 1.0,
	RampEvery = 2.0,

	Switched = {},
	Owed = [],
	Named = {},
	Next = 0,
	LabelAt = 0.0,
	SwayAt = 0.0,
	Quota = 0,
	RampAt = 0.0
}

function HyperBots::Start() {
	SendToServerConsole("hl2mp_bot_quota_mode fill");
	SendToServerConsole("hl2mp_bot_join_after_player 0");
	SendToServerConsole("hl2mp_bot_difficulty " + Difficulty);
	SetQuota(0);
}

function HyperBots::SetQuota(n) {
	Quota = n;
	SendToServerConsole("hl2mp_bot_quota " + n);
}

function HyperBots::NewName() {
	local used = {};
	foreach (name in Named)
		used[name] <- true;
	for (local i = 0; i < Names.len(); i++) {
		local name = Prefix + Names[Next++ % Names.len()];
		if (!(name in used))
			return name;
	}
	return Prefix + Names[Next++ % Names.len()];
}

function HyperBots::Label(p) {
	local id = p.entindex();
	if (!(id in Named))
		Named[id] <- NewName();
	if (::HyperDM.Name(p) != Named[id])
		SetFakeClientConVarValue(p, "name", Named[id]);
}

function HyperBots::Lead(team) {
	local lead = 0;
	foreach (p in ::HyperDM.Players())
		if (p.GetTeam() == Combine || p.GetTeam() == Rebels)
			lead += p.GetTeam() == team ? 1 : -1;
	return lead;
}

function HyperBots::Balance(p) {
	local team = p.GetTeam();
	if (!::HyperDM.Teamplay() || (team != Combine && team != Rebels) || Lead(team) < 2)
		return;
	// The game puts a player back on the team of their model at every spawn.
	local models = team == Combine ? ::HyperChat.Models.rebels : ::HyperChat.Models.combine;
	SetFakeClientConVarValue(p, "cl_playermodel", ::HyperChat.ModelPath(models[RandomInt(0, models.len() - 1)]));
	p.AcceptInput("SetTeam", (team == Combine ? Rebels : Combine).tostring(), null, null);
}

function HyperBots::Revive() {
	foreach (p in ::HyperDM.Players())
		if (IsPlayerABot(p) && !p.IsAlive() && ::HyperSpawn.Ready(p, Time())) {
			Balance(p);
			p.DispatchSpawn();
		}
}

function HyperBots::OnGameEvent_player_team(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Switched[p.entindex()] <- Time();
}

// The game kills whoever switches teams, and takes a point for that.
function HyperBots::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null || ("attacker" in params && params.attacker != 0 && params.attacker != params.userid))
		return;
	local id = p.entindex();
	if (id in Switched && Switched[id] == Time())
		Owed.append({ p = p, team = p.GetTeam() });
}

function HyperBots::Repay() {
	foreach (owed in Owed) {
		local p = owed.p;
		if (!p.IsValid())
			continue;
		NetProps.SetPropInt(p, "m_iFrags", NetProps.GetPropInt(p, "m_iFrags") + 1);
		NetProps.SetPropInt(p, "m_iDeaths", NetProps.GetPropInt(p, "m_iDeaths") - 1);
		local e = null;
		while ((e = Entities.FindByClassname(e, "team_manager")) != null)
			if (NetProps.GetPropInt(e, "m_iTeamNum") == owed.team)
				NetProps.SetPropInt(e, "m_iScore", NetProps.GetPropInt(e, "m_iScore") + 1);
	}
	Owed.clear();
}

function HyperBots::Unsteady() {
	foreach (p in ::HyperDM.Players())
		if (IsPlayerABot(p) && p.IsAlive())
			p.ViewPunch(QAngle(RandomFloat(-Sway, Sway), RandomFloat(-Sway, Sway), 0));
}

function HyperBots::Tick(now) {
	Revive();
	Repay();
	if (now >= SwayAt) {
		SwayAt = now + SwayEvery;
		Unsteady();
	}
	if (Quota < Fill && now >= RampAt && (!WaitForHumans || ::HyperDM.Humans() > 0)) {
		// The bot manager keeps the last map's timer after a map change; a forced add resets it.
		if (Quota == 0)
			SendToServerConsole("hl2mp_bot_add");
		SetQuota(Quota == 0 ? ::HyperDM.Humans() + 1 : Quota + 1);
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
	if (p.entindex() in Switched)
		delete Switched[p.entindex()];
	if (!IsPlayerABot(p) && ::HyperDM.Humans() <= 1)
		SetQuota(0);
}

::HyperDM.Register(HyperBots);
