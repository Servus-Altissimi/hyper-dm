::HyperBounty <- {
	Id = "bounty",
	Streaks = { [3] = "npc/overwatch/radiovoice/officerclosingonsuspect.wav", [5] = "npc/overwatch/radiovoice/youarechargedwithterminal.wav",
	            [8] = "npc/overwatch/radiovoice/preparetoreceiveverdict.wav" },
	Ended = "npc/overwatch/radiovoice/lostbiosignalforunit.wav",
	Channel = 2,
	TextY = 0.18,
	TextColor = "255 176 60",

	MinLead = 3,
	Sprite = "sprites/light_glow02_add.vmt",
	SpriteColor = "255 200 60",
	SpriteScale = 0.6,
	SpriteHeight = 96.0,
	BountyFrags = 1,
	BountyHealth = 100,
	BountyArmor = 100,
	LeadEvery = 1.0,

	CatchupGap = 5,
	CatchupShare = 0.2,

	Kills = {},
	Leader = null,
	Marker = null,
	LeadAt = 0.0
}

function HyperBounty::Precache() {
	foreach (count, path in Streaks)
		PrecacheSound(path);
	PrecacheSound(Ended);
	PrecacheModel(Sprite);
}

function HyperBounty::Frags(p) {
	return NetProps.GetPropInt(p, "m_iFrags");
}

function HyperBounty::Tell(text, voice) {
	foreach (p in ::HyperDM.Players()) {
		if (IsPlayerABot(p))
			continue;
		::HyperDM.Text(p, Channel, text, 3.0, -1.0, TextY, TextColor);
		if (voice != null)
			EmitSoundOnClient(voice, p);
	}
}

function HyperBounty::Lead() {
	local best = null;
	local tied = false;
	foreach (p in ::HyperDM.Players()) {
		if (p.GetTeam() == HyperTeam.SPECTATOR)
			continue;
		local frags = Frags(p);
		if (best == null || frags > Frags(best)) {
			best = p;
			tied = false;
		} else if (frags == Frags(best))
			tied = true;
	}
	return (best != null && !tied && Frags(best) >= MinLead) ? best : null;
}

function HyperBounty::Unmark() {
	if (Marker != null && Marker.IsValid())
		Marker.Kill();
	Marker = null;
}

function HyperBounty::Mark(p) {
	Unmark();
	Marker = SpawnEntityFromTable("env_sprite", { origin = p.GetOrigin() + Vector(0, 0, SpriteHeight), model = Sprite, rendermode = 5,
	                                              renderamt = 220, rendercolor = SpriteColor, scale = SpriteScale, spawnflags = 1 });
	Marker.AcceptInput("SetParent", "!activator", p, p);
}

function HyperBounty::Tick(now) {
	if (now < LeadAt)
		return;
	LeadAt = now + LeadEvery;
	local lead = Lead();
	if (lead != Leader) {
		Leader = lead;
		if (lead != null)
			Tell(::HyperDM.Name(lead) + " LEADS: BOUNTY ON THEIR HEAD", null);
	}
	if (Leader != null && ::HyperDM.Playing(Leader)) {
		if (Marker == null || !Marker.IsValid())
			Mark(Leader);
	} else
		Unmark();
}

function HyperBounty::OnGameEvent_player_death(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	local killer = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (victim == null)
		return;
	local vid = victim.entindex();
	local streak = (vid in Kills) ? Kills[vid] : 0;
	Kills[vid] <- 0;
	if (victim == Leader)
		Unmark();
	if (killer == null || killer == victim || ::HyperDM.Mate(killer, victim))
		return;
	if (streak >= 3)
		Tell(::HyperDM.Name(killer) + " ENDED " + ::HyperDM.Name(victim) + "'S STREAK", Ended);
	if (victim == Leader) {
		NetProps.SetPropInt(killer, "m_iFrags", Frags(killer) + BountyFrags);
		if (killer.IsAlive()) {
			killer.SetHealth(BountyHealth);
			NetProps.SetPropInt(killer, "m_ArmorValue", BountyArmor);
		}
		Tell(::HyperDM.Name(killer) + " CLAIMED THE BOUNTY", null);
	}
	local kid = killer.entindex();
	local kills = ((kid in Kills) ? Kills[kid] : 0) + 1;
	Kills[kid] <- kills;
	if (kills in Streaks)
		Tell(::HyperDM.Name(killer) + ": " + kills + " KILL STREAK", Streaks[kills]);
}

function HyperBounty::OnGameEvent_player_hurt(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	if (victim == null || params.health <= 0 || CatchupShare <= 0.0)
		return;
	local damage = ::HyperDM.Hurt(params);
	local lead = Lead();
	if (damage <= 0 || lead == null || lead == victim || Frags(victim) > Frags(lead) - CatchupGap)
		return;
	::HyperDM.Heal(victim, (damage * CatchupShare).tointeger());
}

function HyperBounty::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	if (p.entindex() in Kills)
		delete Kills[p.entindex()];
	if (p == Leader) {
		Leader = null;
		Unmark();
	}
}

::HyperDM.Register(HyperBounty);
