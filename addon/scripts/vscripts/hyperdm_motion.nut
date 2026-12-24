::HyperMotion <- {
	Id = "motion",
	Cvars = { sv_maxspeed = "370", hl2_normspeed = "250", hl2_sprintspeed = "370", hl2_walkspeed = "150", sv_airaccelerate = "30" },
	EndlessSprint = true,
	// Below 100 the game takes away its own team label, which hyperdm_dials has an icon for.
	SuitMax = 50.0,
	Explosives = [ "rpg_missile", "grenade_ar2", "npc_grenade_frag" ],
	SelfHeal = 0.75,
	SelfKnock = 380.0,
	SelfLift = 160.0,
	BlastWindow = 0.3,
	BlastRadius = 260.0,

	Tracked = {},
	Blasts = []
}

function HyperMotion::Start() {
	foreach (name, value in Cvars)
		SendToServerConsole(name + " " + value);
}

function HyperMotion::Refill() {
	foreach (p in ::HyperDM.Players()) {
		if (!IsPlayerABot(p) && ::HyperDM.Playing(p) && NetProps.GetPropFloat(p, "m_HL2Local.m_flSuitPower") != SuitMax)
			NetProps.SetPropFloat(p, "m_HL2Local.m_flSuitPower", SuitMax);
	}
}

// A spawn fills it up, which would bring the label back for a moment.
function HyperMotion::OnGameEvent_player_spawn(params) {
	if (EndlessSprint)
		Refill();
}

function HyperMotion::Tick(now) {
	if (EndlessSprint)
		Refill();
	local alive = {};
	foreach (cls in Explosives) {
		local e = null;
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			alive[e.entindex()] <- true;
			Tracked[e.entindex()] <- { ent = e, pos = e.GetOrigin() };
		}
	}
	foreach (id, entry in clone Tracked)
		if (!(id in alive) || !entry.ent.IsValid()) {
			Blasts.append({ pos = entry.pos, at = now });
			delete Tracked[id];
		}
	while (Blasts.len() > 0 && now - Blasts[0].at > BlastWindow)
		Blasts.remove(0);
}

function HyperMotion::Blast(p) {
	local centre = p.GetOrigin() + Vector(0, 0, 36);
	local best = null;
	// The game deals the damage while the rocket is still there.
	local all = clone Blasts;
	foreach (entry in Tracked)
		all.append({ pos = entry.ent.IsValid() ? entry.ent.GetOrigin() : entry.pos });
	foreach (b in all)
		if ((b.pos - centre).Length() <= BlastRadius && (best == null || (b.pos - centre).Length() < (best.pos - centre).Length()))
			best = b;
	return best;
}

function HyperMotion::OnGameEvent_player_hurt(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null || !("attacker" in params) || params.attacker != params.userid)
		return;
	local damage = ::HyperDM.Hurt(params);
	local blast = Blast(p);
	if (blast == null || damage <= 0 || params.health <= 0)
		return;
	p.SetHealth(params.health + (damage * SelfHeal).tointeger());
	local away = p.GetOrigin() + Vector(0, 0, 36) - blast.pos;
	away.Norm();
	p.SetAbsVelocity(p.GetAbsVelocity() + away * SelfKnock + Vector(0, 0, SelfLift));
}

::HyperDM.Register(HyperMotion);
