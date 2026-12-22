::HyperBalance <- {
	Id = "balance",
	Bonus = { weapon_stunstick = 10 },

	Health = {},
	Adding = false
}

function HyperBalance::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Health[p.entindex()] <- p.GetHealth();
}

function HyperBalance::OnGameEvent_player_hurt(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	if (victim == null)
		return;
	local id = victim.entindex();
	local before = (id in Health) ? Health[id] : 100;
	Health[id] <- params.health;
	if (Adding || params.health <= 0 || params.health >= before)
		return;
	local attacker = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (attacker == null || attacker == victim || !attacker.IsAlive() || ::HyperDM.Mate(attacker, victim))
		return;
	local weapon = NetProps.GetPropEntity(attacker, "m_hActiveWeapon");
	if (weapon == null)
		return;
	local cls = weapon.GetClassname();
	if (!(cls in Bonus) || Bonus[cls] <= 0)
		return;
	Adding = true;
	try { victim.TakeDamage(Bonus[cls], HyperDmg.CLUB, attacker); } catch (e) { ::HyperDM.Log("bonus failed: " + e); }
	Adding = false;
}

::HyperDM.Register(HyperBalance);
