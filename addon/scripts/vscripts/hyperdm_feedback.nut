::HyperFeedback <- {
	Id = "feedback",
	HitSound = "buttons/blip1.wav",
	KillSound = "buttons/button17.wav",
	HitGap = 0.06,
	Recap = true,
	RecapChannel = 1,
	RecapHold = 4.0,
	RecapY = 0.62,
	Weapons = { smg1 = "SMG", ar2 = "AR2", pistol = "pistol", ["357"] = ".357", shotgun = "shotgun", crossbow_bolt = "crossbow",
	            rpg_missile = "RPG", grenade_frag = "grenade", npc_grenade_frag = "grenade", grenade_ar2 = "SMG grenade",
	            combine_ball = "combine ball", prop_combine_ball = "combine ball", physics = "a physics prop", physbox = "a physics prop",
	            crowbar = "crowbar", stunstick = "stunstick", slam = "SLAM", npc_satchel = "SLAM", npc_tripmine = "tripmine", physcannon = "gravity gun" },

	Health = {},
	Dealt = {},
	HitAt = {}
}

function HyperFeedback::Precache() {
	PrecacheSound(HitSound);
	PrecacheSound(KillSound);
}

function HyperFeedback::Key(attacker, victim) {
	return attacker.entindex() + ":" + victim.entindex();
}

function HyperFeedback::WeaponName(weapon) {
	return (weapon in Weapons) ? Weapons[weapon] : weapon;
}

function HyperFeedback::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	local id = p.entindex();
	Health[id] <- p.GetHealth();
	foreach (key, _ in clone Dealt)
		if (split(key, ":")[0] == id.tostring())
			delete Dealt[key];
}

function HyperFeedback::OnGameEvent_player_hurt(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	if (victim == null)
		return;
	local id = victim.entindex();
	local before = (id in Health) ? Health[id] : 100;
	Health[id] <- params.health;
	local attacker = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (attacker == null || attacker == victim || ::HyperDM.Mate(attacker, victim))
		return;
	local key = Key(attacker, victim);
	local damage = before - params.health;
	if (damage > 0)
		Dealt[key] <- ((key in Dealt) ? Dealt[key] : 0) + damage;
	local now = Time();
	local aid = attacker.entindex();
	if (params.health > 0 && (!(aid in HitAt) || now - HitAt[aid] >= HitGap)) {
		HitAt[aid] <- now;
		EmitSoundOnClient(HitSound, attacker);
	}
}

function HyperFeedback::OnGameEvent_player_death(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	local killer = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (victim == null)
		return;
	Health[victim.entindex()] <- 0;
	if (killer == null || killer == victim) {
		if (Recap)
			::HyperDM.Text(victim, RecapChannel, "You killed yourself.", RecapHold, null, RecapY);
		return;
	}
	if (!::HyperDM.Mate(killer, victim))
		EmitSoundOnClient(KillSound, killer);
	if (!Recap)
		return;
	local weapon = ("weapon" in params) ? WeaponName(params.weapon) : "something";
	local back = Key(victim, killer);
	local dealt = (back in Dealt) ? Dealt[back] : 0;
	local left = killer.IsAlive() ? killer.GetHealth() : 0;
	local armor = NetProps.GetPropInt(killer, "m_ArmorValue");
	local text = "Killed by " + ::HyperDM.Name(killer) + " with " + weapon + "\nThey had " + left + " health" + (armor > 0 ? " and " + armor + " armor" : "")
	           + ". You dealt " + dealt + ".";
	::HyperDM.Text(victim, RecapChannel, text, RecapHold, null, RecapY);
}

function HyperFeedback::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	local id = p.entindex().tostring();
	foreach (key, _ in clone Dealt) {
		local parts = split(key, ":");
		if (parts[0] == id || parts[1] == id)
			delete Dealt[key];
	}
}

::HyperDM.Register(HyperFeedback);
