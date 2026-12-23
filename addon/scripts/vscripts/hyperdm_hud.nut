// The score and the clock at the top, and marks around the crosshair: hits and kills, and where damage came from.
::HyperHud <- {
	Id = "hud",
	Every = 1.0,
	// The clock sits between the two scores. Channels 0, 4 and 5 are only used here.
	Clock = { channel = 0, x = -1.0, color = "225 215 195" },
	Scores = [ { team = HyperTeam.COMBINE, channel = 4, x = 0.435, color = "90 200 255" }, { team = HyperTeam.REBELS, channel = 5, x = 0.545, color = "255 120 50" } ],
	TextY = 0.02,

	Material = "hyperdm/screen3/see_",
	// As long as the animations in tools/hud.py last.
	Hold = { hit = 0.24, hit_head = 0.31, kill = 0.49 },
	// A lesser mark waits this long for a greater one.
	Reign = 0.2,
	Rank = { hit = 0, hit_head = 1, kill = 2 },
	ArcHold = 0.8,
	ArcFade = 0.25,
	Sides = [ "front", "frontleft", "left", "backleft", "back", "backright", "right", "frontright" ],

	NextAt = 0.0,
	State = {}
}

function HyperHud::Score(team) {
	local e = null;
	while ((e = Entities.FindByClassname(e, "team_manager")) != null)
		if (NetProps.GetPropInt(e, "m_iTeamNum") == team)
			return NetProps.GetPropInt(e, "m_iScore");
	return 0;
}

function HyperHud::Left(now) {
	local rules = Entities.FindByClassname(null, "hl2mp_gamerules");
	local began = rules == null ? 0.0 : NetProps.GetPropFloat(rules, "m_flGameStartTime");
	return (began > 0.0 ? began : 0.0) + ::HyperWin.Length() - now;
}

function HyperHud::Clocked(now) {
	local left = Left(now);
	return left < 0.0 || ::HyperWin.Winner != null ? "" : format("%d:%02d", left.tointeger() / 60, left.tointeger() % 60);
}

function HyperHud::ShowScore(now) {
	local clock = Clocked(now);
	local rows = [];
	foreach (s in Scores)
		rows.append({ s = s, text = Score(s.team).tostring() });
	foreach (p in ::HyperDM.Players()) {
		if (clock != "")
			::HyperDM.Text(p, Clock.channel, clock, Every * 1.5, Clock.x, TextY, Clock.color);
		foreach (row in rows)
			::HyperDM.Text(p, row.s.channel, row.text, Every * 1.5, row.s.x, TextY, row.s.color);
	}
}

function HyperHud::StateOf(p) {
	local id = p.entindex();
	if (!(id in State) || State[id].p != p)
		State[id] <- { p = p, mark = "", markAt = 0.0, twin = "a", side = "", sideTill = 0.0, sideTwin = "a", fresh = false, shown = "" };
	return State[id];
}

function HyperHud::Mark(p, mark) {
	if (IsPlayerABot(p))
		return;
	local s = StateOf(p);
	if (s.mark != "" && Rank[mark] < Rank[s.mark] && Time() < s.markAt + Reign)
		return;
	s.mark = mark;
	s.markAt = Time();
	s.twin = s.twin == "a" ? "b" : "a";
	s.fresh = false;
	Show(p, s);
}

function HyperHud::Arc(p, from) {
	if (IsPlayerABot(p))
		return;
	local s = StateOf(p);
	local way = from - p.GetOrigin();
	local turn = atan2(way.y, way.x) * 57.29578 - p.EyeAngles().y;
	s.side = Sides[((turn + 720.0 + 22.5) / 45.0).tointeger() % 8];
	s.sideTill = Time() + ArcHold;
	s.sideTwin = s.sideTwin == "a" ? "b" : "a";
	s.fresh = s.mark == "";
	Show(p, s);
}

function HyperHud::Show(p, s) {
	// The title has the overlay now.
	if (::HyperWin.Winner != null)
		return;
	local name = "";
	if (s.mark != "")
		name = s.mark + "_" + s.twin + (s.side != "" ? "_" + s.side : "");
	else if (s.side != "")
		name = s.side + "_" + (Time() >= s.sideTill ? "out" : (s.fresh ? s.sideTwin : "still"));
	if (name == s.shown)
		return;
	s.shown = name;
	p.SetScriptOverlayMaterial(name == "" ? "" : Material + name);
}

function HyperHud::Tick(now) {
	foreach (id, s in clone State) {
		if (!s.p.IsValid()) {
			delete State[id];
			continue;
		}
		if (s.mark != "" && now >= s.markAt + Hold[s.mark])
			s.mark = "";
		// A mark would play again if its arc went first.
		if (s.mark == "" && now >= s.sideTill + ArcFade)
			s.side = "";
		Show(s.p, s);
	}
	if (now < NextAt || !::HyperDM.Teamplay())
		return;
	NextAt = now + Every;
	ShowScore(now);
}

function HyperHud::OnGameEvent_player_hurt(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	local attacker = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (victim == null || attacker == null || attacker == victim)
		return;
	if (params.health > 0)
		Arc(victim, attacker.GetOrigin());
	if (!::HyperDM.Mate(attacker, victim))
		Mark(attacker, params.health <= 0 ? "kill" : (::HyperDM.Headshot(victim) ? "hit_head" : "hit"));
}

function HyperHud::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null || IsPlayerABot(p))
		return;
	local s = StateOf(p);
	s.mark = "";
	s.side = "";
	Show(p, s);
}

::HyperDM.Register(HyperHud);
