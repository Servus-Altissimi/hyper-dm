::HyperBalance <- {
	Id = "balance",
	StickBonus = 10.0,
	// Shield for a kill.
	KillShield = 25,
	RocketSpeed = 900.0,
	RocketAim = 8192.0,
	RocketEvery = 0.7,
	// A gun can fire this soon after it is drawn; the game waits for the whole animation.
	DrawTime = 0.25,

	Rockets = {},
	Drawn = {},
	Waits = {}
}

function HyperBalance::Aim(rocket) {
	local owner = rocket.GetOwner();
	if (owner == null || !owner.IsPlayer())
		return rocket.GetForwardVector();
	local eye = owner.EyePosition();
	local t = { start = eye, end = eye + owner.EyeAngles().Forward() * RocketAim, mask = HyperMask.SHOT, ignore = owner };
	TraceLineEx(t);
	local way = t.pos - rocket.GetOrigin();
	way.Norm();
	return way;
}

// The launcher waits for its rocket to land and then plays a long reload, unless the two forget each other.
function HyperBalance::Release(rocket, now) {
	local owner = rocket.GetOwner();
	local gun = owner == null || !owner.IsPlayer() ? null : NetProps.GetPropEntity(owner, "m_hActiveWeapon");
	if (gun == null || gun.GetClassname() != "weapon_rpg")
		return;
	NetProps.SetPropEntity(gun, "m_hMissile", null);
	NetProps.SetPropEntity(rocket, "m_hOwner", null);
	NetProps.SetPropFloat(gun, "m_flNextPrimaryAttack", now + RocketEvery);
}

function HyperBalance::Hurry(ent, name, at) {
	if (NetProps.GetPropFloat(ent, name) > at)
		NetProps.SetPropFloat(ent, name, at);
}

function HyperBalance::QuickDraw(p, now) {
	local gun = ::HyperDM.Playing(p) ? NetProps.GetPropEntity(p, "m_hActiveWeapon") : null;
	local id = p.entindex();
	if (id in Drawn && Drawn[id] == gun) {
		if (gun != null)
			Waits[gun] <- NetProps.GetPropFloat(gun, "m_flNextPrimaryAttack");
		return;
	}
	Drawn[id] <- gun;
	if (gun == null)
		return;
	foreach (other, _ in clone Waits)
		if (!other.IsValid())
			delete Waits[other];
	// Putting a gun away and drawing it again does not skip the wait after its last shot.
	local at = now + DrawTime;
	if (gun in Waits && Waits[gun] > at)
		at = Waits[gun];
	Hurry(p, "m_flNextAttack", at);
	Hurry(gun, "m_flNextPrimaryAttack", at);
	Hurry(gun, "m_flNextSecondaryAttack", at);
}

// The game steers rockets to the laser dot, so their course is set again every tick.
function HyperBalance::Tick(now) {
	foreach (p in ::HyperDM.Players())
		if (!IsPlayerABot(p))
			QuickDraw(p, now);
	foreach (rocket, way in clone Rockets)
		if (!rocket.IsValid())
			delete Rockets[rocket];
	local rocket = null;
	while ((rocket = Entities.FindByClassname(rocket, "rpg_missile")) != null) {
		if (!(rocket in Rockets)) {
			Rockets[rocket] <- Aim(rocket);
			Release(rocket, now);
		}
		rocket.SetAbsVelocity(Rockets[rocket] * RocketSpeed);
		rocket.SetForwardVector(Rockets[rocket]);
	}
}

// Only its own blow: a charged swing deals shock damage.
function HyperBalance::OnScriptHook_OnTakeDamage(params) {
	local by = params.attacker;
	if (params.damage_type != HyperDmg.CLUB || by == null || !by.IsPlayer() || !params.const_entity.IsPlayer())
		return;
	local gun = NetProps.GetPropEntity(by, "m_hActiveWeapon");
	if (gun != null && gun.GetClassname() == "weapon_stunstick")
		params.damage += StickBonus;
}

function HyperBalance::OnGameEvent_player_death(params) {
	local victim = ::HyperDM.FromUserid(params.userid), killer = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (victim != null && killer != null && killer != victim && !::HyperDM.Mate(killer, victim))
		::HyperDM.Shield(killer, KillShield);
}

::HyperDM.Register(HyperBalance);
