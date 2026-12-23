// The game's own bullets end at the wall behind a portal, so a gun aimed into one fires again out of the other side.
::HyperThrough <- {
	Id = "through",
	// Damage as in the weapon scripts, half the cone in tangents, and what comes out for one round.
	Guns = {
		weapon_pistol = { damage = 16.0, cone = 0.02, pellets = 1 },
		weapon_smg1 = { damage = 11.0, cone = 0.0437, pellets = 1 },
		weapon_ar2 = { damage = 11.0, cone = 0.0262, pellets = 1 },
		weapon_357 = { damage = 75.0, cone = 0.0, pellets = 1 },
		weapon_shotgun = { damage = 9.0, cone = 0.0875, pellets = 7 }
	},
	Reach = 8192.0,

	Hands = {}
}

function HyperThrough::Shoot(p, gun, hand) {
	local kind = Guns[gun.GetClassname()];
	local a = p.EyeAngles();
	local eye = p.EyePosition();
	for (local i = 0; i < kind.pellets; i++) {
		local shot = ::HyperPortal.Follow(eye, ::HyperAk.Stray(a, kind.cone), Reach, p);
		if (shot.doors.len() > 0)
			::HyperAk.Land(p, gun, hand, shot, kind.damage, Convars.GetFloat("sk_player_head"));
	}
}

function HyperThrough::Forget(id) {
	if (!(id in Hands))
		return;
	::HyperAk.Clear(delete Hands[id]);
}

function HyperThrough::Open() {
	foreach (pair in ::HyperPortal.Every)
		if (pair.Portals[0] != null && pair.Portals[1] != null)
			return true;
	return false;
}

function HyperThrough::Tick(now) {
	if (!Open()) {
		foreach (id, _ in clone Hands)
			Forget(id);
		return;
	}
	foreach (p in ::HyperDM.Players()) {
		local id = p.entindex();
		local gun = ::HyperDM.Playing(p) ? NetProps.GetPropEntity(p, "m_hActiveWeapon") : null;
		if (gun == null || !(gun.GetClassname() in Guns)) {
			Forget(id);
			continue;
		}
		if (!(id in Hands))
			Hands[id] <- { gun = null, clip = 0, tracer = null, aim = null };
		local hand = Hands[id];
		local clip = gun.Clip1();
		local spent = hand.gun == gun ? hand.clip - clip : 0;
		hand.gun = gun;
		hand.clip = clip;
		for (local i = 0; i < spent; i++)
			Shoot(p, gun, hand);
	}
}

function HyperThrough::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Forget(p.entindex());
}

::HyperDM.Register(HyperThrough);
