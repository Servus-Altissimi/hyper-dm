::HyperChat <- {
	Id = "chat",
	FovMin = 75,
	FovMax = 110,
	FovWide = 90,
	Models = {
		combine = [ "combine_soldier", "combine_soldier_prisonguard", "combine_super_soldier", "police" ],
		rebels = [ "male_01", "male_02", "male_03", "male_04", "male_05", "male_06", "male_07", "male_08", "male_09",
		           "female_01", "female_02", "female_03", "female_04", "female_06", "female_07" ]
	},
	// As in hyperdm_mapcycle.txt. Players see the place, without hyper_ and the version.
	Maps = [ "hyper_lockdown5", "hyper_overwatch5", "hyper_powerhouse5", "hyper_resistance5", "hyper_runoff5", "hyper_steamlab5", "hyper_underpass5" ],
	VoteRatio = 0.5,
	VoteTime = 20.0,
	VoteChoices = 4,
	// Seconds into a map before the one map vote it gets.
	MapWait = 120.0,
	// The share of the other players that has to say yes, and the fewest who may decide.
	KickRatio = 0.6,
	KickLeast = 2,
	// Seconds between two votekicks by one player, and the minutes a kicked one stays out.
	KickWait = 120.0,
	KickBan = 15,
	VoteChannel = 2,
	VoteY = 0.25,
	FpsMax = 300,
	GreetAfter = 8.0,
	// Seconds between two switches by one player, and how many more players the other team may get by one.
	TeamWait = 10.0,
	TeamLead = 2,
	// Chat colours, the last one the game's own.
	Accent = "\x07" + "40D0C0",
	Plain = "\x01",
	Help = [
		[ "!team", "switch sides" ],
		[ "!fov 75-110", "field of view" ],
		[ "!hud 16:10", "your screen's shape" ],
		[ "!model list", "player models" ],
		[ "!rtv", "change map" ],
		[ "!votekick name", "kick a player" ],
		[ "!tau !gluon !matter !portal !ak", "draw a gun" ],
		[ "!bug", "report something unseen" ]
	],
	Sides = { combine = HyperTeam.COMBINE, resistance = HyperTeam.REBELS, rebels = HyperTeam.REBELS, spectate = HyperTeam.SPECTATOR, spec = HyperTeam.SPECTATOR },
	SideNames = { [HyperTeam.SPECTATOR] = "the spectators", [HyperTeam.COMBINE] = "the Combine", [HyperTeam.REBELS] = "the Resistance" },

	Fov = {},
	Model = {},
	Seen = {},
	Rtv = {},
	Moved = {},
	MapVoted = false,
	Called = {},
	Vote = null,
	VoteShownAt = 0.0,
	Client = null
}

function HyperChat::Tell(p, text) {
	ClientPrint(p, 3, text);
}

function HyperChat::ModelPath(name) {
	return (Models.rebels.find(name) != null ? "models/humans/group03/" : "models/") + name + ".mdl";
}

function HyperChat::ModelsFor(p) {
	if (!::HyperDM.Teamplay()) {
		local all = ::HyperSkins.All();
		all.extend(Models.combine);
		all.extend(Models.rebels);
		return all;
	}
	local combine = p.GetTeam() == HyperTeam.COMBINE;
	local own = clone ::HyperSkins.Names[combine ? HyperTeam.COMBINE : HyperTeam.REBELS];
	own.extend(combine ? Models.combine : Models.rebels);
	return own;
}

function HyperChat::Precache() {
	foreach (name in Models.combine)
		PrecacheModel(ModelPath(name));
	foreach (name in Models.rebels)
		PrecacheModel(ModelPath(name));
}

// One file per Steam account, so that a choice outlives the map.
function HyperChat::SaveFile(p, kind) {
	local parts = split(NetProps.GetPropString(p, "m_szNetworkIDString"), ":]");
	return parts.len() == 3 ? "hyperdm_" + kind + "_" + parts[2] + ".txt" : null;
}

function HyperChat::LoadFov(p) {
	local file = SaveFile(p, "fov");
	local saved = file == null ? null : FileToString(file);
	if (saved != null)
		Fov[p.entindex()] <- saved.tointeger();
}

// The game draws no more than FovWide from the default field; past that it only pushes the gun aside. The zoom field goes further.
function HyperChat::ApplyFov(p) {
	local id = p.entindex();
	local normal = NetProps.GetPropInt(p, "m_iDefaultFOV");
	if (!(id in Fov)) {
		if (normal <= FovWide)
			return;
		Fov[id] <- normal;
	}
	local fov = Fov[id];
	local wide = fov > FovWide;
	if (normal != (wide ? FovWide : fov))
		NetProps.SetPropInt(p, "m_iDefaultFOV", wide ? FovWide : fov);
	// Zero is unzoomed; any other value is a scope in use.
	local zoom = NetProps.GetPropInt(p, "m_iFOV");
	if (wide && zoom == 0)
		NetProps.SetPropInt(p, "m_iFOV", fov);
	else if (!wide && zoom > FovWide)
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
	if (cmd == "help" || cmd == "commands")
		ShowHelp(p);
	else if (cmd == "team" || cmd == "switch")
		SwitchTeam(p, words);
	else if (cmd == "fov")
		SetFov(p, words);
	else if (cmd == "hud")
		SetHud(p, words);
	else if (cmd == "model")
		SetModelChoice(p, words);
	else if (cmd == "rtv")
		RockTheVote(p);
	else if (cmd == "votekick")
		VoteKick(p, words);
	else if (cmd == "bug") {
		::HyperProps.Report(p);
		Tell(p, "Noted, thanks.");
	}
	else if (::HyperDraw.Guns.find(cmd) != null) {
		if (p.IsAlive())
			::HyperDraw.Ask(p, cmd);
	}
	// A slash may be meant for something else.
	else if (text[0] == '!')
		Tell(p, "Unknown command. " + Accent + "!help" + Plain + " lists them.");
}

function HyperChat::ShowHelp(p) {
	foreach (line in Help)
		Tell(p, Accent + line[0] + Plain + "  " + line[1]);
}

function HyperChat::Sizes() {
	local sizes = { [HyperTeam.SPECTATOR] = 0, [HyperTeam.COMBINE] = 0, [HyperTeam.REBELS] = 0 };
	foreach (p in Humans())
		if (p.GetTeam() in sizes)
			sizes[p.GetTeam()]++;
	return sizes;
}

function HyperChat::SwitchTeam(p, words) {
	if (!::HyperDM.Teamplay() || ::HyperWin.Winner != null)
		return;
	local id = p.entindex(), now = Time(), team = p.GetTeam();
	local to = team == HyperTeam.COMBINE ? HyperTeam.REBELS : HyperTeam.COMBINE;
	if (words.len() > 1) {
		if (!(words[1] in Sides)) {
			Tell(p, "Usage: !team, or !team combine, resistance or spectate.");
			return;
		}
		to = Sides[words[1]];
	}
	if (to == team) {
		Tell(p, "You are with " + SideNames[to] + " already.");
		return;
	}
	if (id in Moved && now < Moved[id] + TeamWait) {
		Tell(p, "Next switch in " + ceil(Moved[id] + TeamWait - now).tointeger() + " s.");
		return;
	}
	local sizes = Sizes();
	local other = to == HyperTeam.COMBINE ? HyperTeam.REBELS : HyperTeam.COMBINE;
	if (to != HyperTeam.SPECTATOR && sizes[to] + 1 - (sizes[other] - (team == other ? 1 : 0)) > TeamLead) {
		Tell(p, "There are too many with " + SideNames[to] + ".");
		return;
	}
	Moved[id] <- now;
	Join(p, to);
}

// The game's own command does the rest: the look, the respawn and the score.
function HyperChat::Join(p, team) {
	if (Client == null || !Client.IsValid())
		Client = SpawnEntityFromTable("point_clientcommand", {});
	Client.AcceptInput("Command", "jointeam " + team, p, p);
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
	local file = SaveFile(p, "fov");
	if (file != null)
		StringToFile(file, fov.tostring());
	// A change among the wide ones has to replace the old value.
	NetProps.SetPropInt(p, "m_iFOV", 0);
	ApplyFov(p);
	Tell(p, "FOV set to " + fov + ".");
}

function HyperChat::SetHud(p, words) {
	if (words.len() < 2 || !(words[1] in ::HyperDials.Shapes)) {
		Tell(p, "Usage: !hud 4:3, 5:4, 16:10, 16:9, 21:9 or 32:9");
		return;
	}
	::HyperDials.Shape[p.entindex()] <- words[1];
	local file = SaveFile(p, "hud");
	if (file != null)
		StringToFile(file, words[1]);
	Tell(p, "HUD set for " + words[1] + ".");
}

function HyperChat::LoadHud(p) {
	local file = SaveFile(p, "hud");
	local saved = file == null ? null : FileToString(file);
	if (saved != null && saved in ::HyperDials.Shapes)
		::HyperDials.Shape[p.entindex()] <- saved;
}

// The game tells a server neither whether a player takes downloads nor the shape of their screen, so everyone hears of both, once.
function HyperChat::Greet(p) {
	local file = SaveFile(p, "met");
	if (file == null || FileToString(file) != null)
		return;
	StringToFile(file, "1");
	Tell(p, Accent + "Red ERROR signs?" + Plain + " Your downloads are off. Type " + Accent + "cl_downloadfilter all" + Plain + " and " + Accent + "cl_allowdownload 1" + Plain + " in the console, then rejoin.");
	Tell(p, Accent + "HUD cut off?" + Plain + " Chat !hud 16:10, or your screen's shape.");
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

function HyperChat::Humans() {
	local list = [];
	foreach (p in ::HyperDM.Players())
		if (!IsPlayerABot(p))
			list.append(p);
	return list;
}

function HyperChat::TellAll(text) {
	foreach (p in Humans())
		Tell(p, text);
}

function HyperChat::Share(n, ratio) {
	return ceil(n * ratio - 0.001).tointeger();
}

function HyperChat::RockTheVote(p) {
	if (Vote != null) {
		Tell(p, "Already voting.");
		return;
	}
	if (MapVoted) {
		Tell(p, "One map vote per map.");
		return;
	}
	if (Time() < MapWait) {
		Tell(p, "Map vote opens in " + ceil(MapWait - Time()).tointeger() + " s.");
		return;
	}
	Rtv[p.entindex()] <- true;
	local need = Share(Humans().len(), VoteRatio);
	TellAll(::HyperDM.Name(p) + ": !rtv (" + Rtv.len() + "/" + need + ")");
	if (Rtv.len() >= need)
		StartMapVote();
}

function HyperChat::MapTitle(name) {
	return ::HyperDM.PlaceOf(name);
}

function HyperChat::DrawMaps() {
	local pool = [];
	foreach (name in Maps)
		if (name != GetMapName())
			pool.append(name);
	local maps = [];
	while (maps.len() < VoteChoices && pool.len() > 0)
		maps.append(pool.remove(RandomInt(0, pool.len() - 1)));
	return maps;
}

function HyperChat::Most(counts) {
	local best = 0;
	foreach (i, n in counts)
		if (n > counts[best])
			best = i;
	return best;
}

function HyperChat::StartMapVote() {
	local maps = DrawMaps();
	local options = [ "stay" ];
	foreach (name in maps)
		options.append(MapTitle(name));
	MapVoted = true;
	Rtv.clear();
	StartVote("VOTE", options, null, function(counts) {
		local best = Most(counts);
		if (best == 0) {
			::HyperChat.TellAll("Staying on this map.");
			return;
		}
		::HyperChat.TellAll("Next map: " + MapTitle(maps[best - 1]));
		SendToServerConsole("changelevel " + maps[best - 1]);
	}.bindenv(this));
}

function HyperChat::FindHumans(text) {
	local list = [];
	foreach (p in Humans()) {
		// Without a number, which comes with the first spawn, there is nobody to kick.
		if (::HyperDM.Userid(p) < 0)
			continue;
		local name = ::HyperDM.Name(p).tolower();
		if (name == text || "#" + ::HyperDM.Userid(p) == text)
			return [ p ];
		if (name.find(text) != null)
			list.append(p);
	}
	return list;
}

function HyperChat::VoteKick(p, words) {
	if (Vote != null) {
		Tell(p, "Already voting.");
		return;
	}
	local text = "";
	foreach (i, word in words)
		if (i > 0)
			text += (i > 1 ? " " : "") + word;
	local found = text == "" ? Humans() : FindHumans(text);
	if (text == "" || found.len() != 1) {
		local list = "";
		foreach (other in found)
			if (other != p)
				list += "  #" + ::HyperDM.Userid(other) + " " + ::HyperDM.Name(other);
		Tell(p, list == "" ? "No such player." : "!votekick <name or number>:" + list);
		return;
	}
	local target = found[0];
	if (target == p) {
		Tell(p, "That is you.");
		return;
	}
	if (Humans().len() - 1 < KickLeast) {
		Tell(p, "A votekick needs " + KickLeast + " voters.");
		return;
	}
	local account = NetProps.GetPropString(p, "m_szNetworkIDString");
	if (account in Called && Time() < Called[account] + KickWait) {
		Tell(p, "Next votekick in " + ceil(Called[account] + KickWait - Time()).tointeger() + " s.");
		return;
	}
	Called[account] <- Time();
	local name = ::HyperDM.Name(target);
	local userid = ::HyperDM.Userid(target);
	TellAll(::HyperDM.Name(p) + " wants to kick " + name + ".");
	StartVote("KICK " + name + "?", [ "yes", "no" ], target, function(counts) {
		local need = Share(Humans().len() - 1, KickRatio);
		if (counts[0] < (need > KickLeast ? need : KickLeast)) {
			TellAll(name + " stays.");
			return;
		}
		TellAll(name + " was kicked.");
		// On a LAN server every account can look the same, so a ban could shut out everyone.
		if (!Convars.GetBool("sv_lan"))
			SendToServerConsole("banid " + KickBan + " " + userid);
		SendToServerConsole("kickid " + userid + " Voted off");
	}.bindenv(this));
	Vote.ballots[p.entindex()] <- 0;
	ShowVote(Time());
}

function HyperChat::StartVote(title, options, target, done) {
	Vote = { title = title, options = options, target = target, done = done, ballots = {}, ends = Time() + VoteTime };
	ShowVote(Time());
}

function HyperChat::Counts() {
	local counts = array(Vote.options.len(), 0);
	foreach (_, choice in Vote.ballots)
		counts[choice]++;
	return counts;
}

function HyperChat::ShowVote(now) {
	VoteShownAt = now;
	local text = Vote.title + "  " + (Vote.ends - now).tointeger();
	foreach (i, n in Counts())
		text += "\n" + (i + 1) + ". " + Vote.options[i] + "  " + n;
	foreach (p in ::HyperDM.Players())
		::HyperDM.Text(p, VoteChannel, text, 1.2, 0.02, VoteY);
}

function HyperChat::Ballot(p, word) {
	if (Vote == null || p == Vote.target)
		return;
	local choice = 0;
	try { choice = word.tointeger(); } catch (e) { return; }
	if (choice < 1 || choice > Vote.options.len())
		return;
	Vote.ballots[p.entindex()] <- choice - 1;
}

function HyperChat::FinishVote() {
	local done = Vote.done;
	local counts = Counts();
	Vote = null;
	done(counts);
}

function HyperChat::Tick(now) {
	foreach (p in ::HyperDM.Players())
		if (!IsPlayerABot(p))
			ApplyFov(p);
	if (Vote == null)
		return;
	if (now >= Vote.ends || Vote.ballots.len() >= Humans().len() - (Vote.target == null ? 0 : 1))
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
		Tell(p, "Keep fps_max at " + FpsMax + " or lower.");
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
	ApplyModel(p);
	local id = p.entindex();
	if (!(id in Seen) && p.GetTeam() != HyperTeam.SPECTATOR) {
		Seen[id] <- true;
		LoadFov(p);
		LoadHud(p);
		CheckFps(p);
		// By then the welcome page is closed.
		EntFireByHandle(p, "RunScriptCode", "::HyperChat.Greet(self)", GreetAfter, null, null);
	}
}

function HyperChat::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	local id = p.entindex();
	foreach (table in [ Fov, Model, Seen, Rtv, Moved ])
		if (id in table)
			delete table[id];
	if (Vote == null)
		return;
	if (p == Vote.target)
		Vote = null;
	else if (id in Vote.ballots)
		delete Vote.ballots[id];
}

::HyperDM.Register(HyperChat);
