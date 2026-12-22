::HyperChat <- {
	Id = "chat",
	FovMin = 75,
	FovMax = 110,
	Models = {
		combine = [ "combine_soldier", "combine_soldier_prisonguard", "combine_super_soldier", "police" ],
		rebels = [ "male_01", "male_02", "male_03", "male_04", "male_05", "male_06", "male_07", "male_08", "male_09",
		           "female_01", "female_02", "female_03", "female_04", "female_06", "female_07" ]
	},
	Maps = [ "dm_lockdown", "dm_overwatch", "dm_powerhouse", "dm_resistance", "dm_runoff", "dm_steamlab", "dm_underpass" ],
	VoteRatio = 0.5,
	VoteTime = 20.0,
	VoteChoices = 4,
	VoteChannel = 2,
	VoteY = 0.25,
	Welcome = "Hyper Deathmatch: Team Deathmatch, bots fill empty slots.\nChat !help for commands: !fov, !model, !rtv.",
	WelcomeHold = 8.0,
	Tips = [
		"Tip: the gravity gun punts props hard enough to kill. Grab one with right click, punt with left.",
		"Tip: you are protected for 2 seconds after spawning, until you fire.",
		"Tip: chat !fov 100 for a wider view."
	],
	TipChannel = 3,
	TipY = 0.8,
	FpsMax = 300,

	Fov = {},
	Model = {},
	Seen = {},
	Deaths = {},
	Rtv = {},
	Vote = null,
	VoteShownAt = 0.0
}

function HyperChat::Tell(p, text) {
	ClientPrint(p, 3, text);
}

function HyperChat::ModelPath(name) {
	if (Models.combine.find(name) != null)
		return "models/" + name + ".mdl";
	return "models/humans/group03/" + name + ".mdl";
}

function HyperChat::ModelsFor(p) {
	if (!::HyperDM.Teamplay()) {
		local all = clone Models.combine;
		foreach (name in Models.rebels)
			all.append(name);
		return all;
	}
	return p.GetTeam() == HyperTeam.COMBINE ? Models.combine : Models.rebels;
}

function HyperChat::Precache() {
	foreach (name in Models.combine)
		PrecacheModel(ModelPath(name));
	foreach (name in Models.rebels)
		PrecacheModel(ModelPath(name));
}

function HyperChat::ApplyFov(p) {
	local id = p.entindex();
	if (!(id in Fov))
		return;
	NetProps.SetPropInt(p, "m_iDefaultFOV", Fov[id]);
	NetProps.SetPropInt(p, "m_iFOV", 0);
}

function HyperChat::ApplyModel(p) {
	local id = p.entindex();
	if (!(id in Model))
		return;
	local name = Model[id];
	local allowed = ::HyperDM.Teamplay() ? ModelsFor(p) : null;
	if (allowed == null || allowed.find(name) != null)
		p.SetModel(ModelPath(name));
}

function HyperChat::Command(p, text) {
	local words = split(text.tolower(), " ");
	if (words.len() == 0)
		return;
	local cmd = words[0];
	if (cmd.len() < 2 || (cmd[0] != '!' && cmd[0] != '/'))
		return Ballot(p, cmd);
	cmd = cmd.slice(1);
	if (cmd == "help")
		Tell(p, "!fov <" + FovMin + " to " + FovMax + ">, !model <name or list>, !rtv to vote for a map change");
	else if (cmd == "fov")
		SetFov(p, words);
	else if (cmd == "model")
		SetModelChoice(p, words);
	else if (cmd == "rtv")
		RockTheVote(p);
}

function HyperChat::SetFov(p, words) {
	if (words.len() < 2) {
		Tell(p, "Usage: !fov <" + FovMin + " to " + FovMax + ">");
		return;
	}
	local fov = 0;
	try { fov = words[1].tointeger(); } catch (e) { fov = 0; }
	if (fov < FovMin || fov > FovMax) {
		Tell(p, "FOV must be between " + FovMin + " and " + FovMax + ".");
		return;
	}
	Fov[p.entindex()] <- fov;
	ApplyFov(p);
	Tell(p, "FOV set to " + fov + ".");
}

function HyperChat::SetModelChoice(p, words) {
	local options = ModelsFor(p);
	if (words.len() < 2 || words[1] == "list") {
		local list = "";
		foreach (name in options)
			list += (list == "" ? "" : ", ") + name;
		Tell(p, "Models: " + list);
		return;
	}
	if (options.find(words[1]) == null) {
		Tell(p, "Unknown model. Chat !model list.");
		return;
	}
	Model[p.entindex()] <- words[1];
	ApplyModel(p);
	Tell(p, "Model set to " + words[1] + ".");
}

function HyperChat::RockTheVote(p) {
	if (Vote != null) {
		Tell(p, "A map vote is already running.");
		return;
	}
	Rtv[p.entindex()] <- true;
	local humans = ::HyperDM.Humans();
	local need = (humans * VoteRatio).tointeger();
	if (need < 1 || need < humans * VoteRatio)
		need++;
	foreach (other in ::HyperDM.Players())
		if (!IsPlayerABot(other))
			Tell(other, ::HyperDM.Name(p) + " wants a new map (" + Rtv.len() + "/" + need + "). Chat !rtv to agree.");
	if (Rtv.len() >= need)
		StartVote();
}

function HyperChat::StartVote() {
	local pool = [];
	foreach (name in Maps)
		if (name != GetMapName())
			pool.append(name);
	local options = [];
	while (options.len() < VoteChoices && pool.len() > 0)
		options.append(pool.remove(RandomInt(0, pool.len() - 1)));
	Vote = { options = options, ballots = {}, ends = Time() + VoteTime };
	Rtv.clear();
	ShowVote(Time());
}

function HyperChat::ShowVote(now) {
	VoteShownAt = now;
	local counts = array(Vote.options.len(), 0);
	foreach (_, choice in Vote.ballots)
		counts[choice]++;
	local text = "Map vote, chat a number (" + (Vote.ends - now).tointeger() + " s)";
	foreach (i, name in Vote.options)
		text += "\n" + (i + 1) + ". " + name + "  (" + counts[i] + ")";
	foreach (p in ::HyperDM.Players())
		::HyperDM.Text(p, VoteChannel, text, 1.2, 0.02, VoteY);
}

function HyperChat::Ballot(p, word) {
	if (Vote == null)
		return;
	local choice = 0;
	try { choice = word.tointeger(); } catch (e) { return; }
	if (choice < 1 || choice > Vote.options.len())
		return;
	Vote.ballots[p.entindex()] <- choice - 1;
}

function HyperChat::FinishVote() {
	local counts = array(Vote.options.len(), 0);
	foreach (_, choice in Vote.ballots)
		counts[choice]++;
	local best = 0;
	foreach (i, n in counts)
		if (n > counts[best])
			best = i;
	local name = Vote.options[best];
	Vote = null;
	foreach (p in ::HyperDM.Players())
		if (!IsPlayerABot(p))
			Tell(p, "Next map: " + name);
	SendToServerConsole("changelevel " + name);
}

function HyperChat::Tick(now) {
	if (Vote == null)
		return;
	if (now >= Vote.ends)
		FinishVote();
	else if (now - VoteShownAt >= 1.0)
		ShowVote(now);
}

function HyperChat::CheckFps(p) {
	if (FpsMax <= 0)
		return;
	local value = 0;
	try { value = Convars.GetClientConvarValue("fps_max", p.entindex()).tointeger(); } catch (e) { return; }
	if (value == 0 || value > FpsMax)
		Tell(p, "This server asks for fps_max " + FpsMax + " or lower; higher values change movement speed.");
}

function HyperChat::OnGameEvent_player_say(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && !IsPlayerABot(p) && "text" in params)
		Command(p, params.text);
}

function HyperChat::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null || IsPlayerABot(p))
		return;
	ApplyFov(p);
	ApplyModel(p);
	local id = p.entindex();
	if (!(id in Seen) && p.GetTeam() != HyperTeam.SPECTATOR) {
		Seen[id] <- true;
		::HyperDM.Text(p, TipChannel, Welcome, WelcomeHold, null, TipY);
		CheckFps(p);
	}
}

function HyperChat::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null || IsPlayerABot(p))
		return;
	local id = p.entindex();
	local n = (id in Deaths) ? Deaths[id] : 0;
	Deaths[id] <- n + 1;
	if (n < Tips.len())
		::HyperDM.Text(p, TipChannel, Tips[n], 6.0, null, TipY);
}

function HyperChat::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	local id = p.entindex();
	foreach (table in [ Fov, Model, Seen, Deaths, Rtv ])
		if (id in table)
			delete table[id];
	if (Vote != null && id in Vote.ballots)
		delete Vote.ballots[id];
}

::HyperDM.Register(HyperChat);
