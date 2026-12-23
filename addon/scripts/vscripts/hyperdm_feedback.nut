::HyperFeedback <- {
	Id = "feedback",
	// From tools/sound.py.
	HitSound = "hyperdm/hit.wav",
	HeadSound = "hyperdm/hit_head.wav",
	KillSound = "hyperdm/kill.wav",
	HitGap = 0.06,
	Recap = true,
	RecapChannel = 1,
	RecapHold = 4.0,
	RecapY = 0.62,
	HitAt = {}
}

function HyperFeedback::Precache() {
	PrecacheSound(HitSound);
	PrecacheSound(HeadSound);
	PrecacheSound(KillSound);
}

function HyperFeedback::OnGameEvent_player_hurt(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	if (victim == null)
		return;
	local attacker = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (attacker == null || attacker == victim || ::HyperDM.Mate(attacker, victim))
		return;
	local now = Time();
	local aid = attacker.entindex();
	if (params.health > 0 && (!(aid in HitAt) || now - HitAt[aid] >= HitGap)) {
		HitAt[aid] <- now;
		EmitSoundOnClient(::HyperDM.Headshot(victim) ? HeadSound : HitSound, attacker);
	}
}

function HyperFeedback::OnGameEvent_player_death(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	local killer = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (victim == null || killer == null || killer == victim)
		return;
	if (!::HyperDM.Mate(killer, victim))
		EmitSoundOnClient(KillSound, killer);
	if (Recap)
		::HyperDM.Text(victim, RecapChannel, ::HyperDM.Name(killer) + "  " + (killer.IsAlive() ? killer.GetHealth() : 0) + " HP", RecapHold, null, RecapY);
}

function HyperFeedback::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	if (p.entindex() in HitAt)
		delete HitAt[p.entindex()];
}

::HyperDM.Register(HyperFeedback);
