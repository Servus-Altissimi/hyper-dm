// A chat command for every great gun and the rifle: a game without the pack has them under other guns' names and slots.
::HyperDraw <- {
	Id = "draw",
	Guns = { tau = "weapon_annabelle", gluon = "weapon_cubemap", matter = "weapon_hl2mp_base", portal = "weapon_bugbait", ak = "basehlcombatweapon" },

	Wanted = {}
}

function HyperDraw::Find(p, cls) {
	foreach (w in ::HyperLoot.Weapons(p))
		if (w.GetClassname() == cls)
			return w;
	return null;
}

// Only a new gun is drawn at once, so the old one goes. A great gun comes back by itself; the rifle waits for the next tick.
function HyperDraw::Ask(p, name) {
	local gun = Find(p, Guns[name]);
	if (gun == null) {
		::HyperChat.Tell(p, "You do not have that gun.");
		return;
	}
	if (NetProps.GetPropEntity(p, "m_hActiveWeapon") == gun)
		return;
	if (name == "ak")
		Wanted[p.entindex()] <- { p = p, clip = gun.Clip1() };
	gun.Kill();
}

function HyperDraw::Give(p, clip) {
	::HyperPrize.Hand(p, Guns.ak);
	local gun = Find(p, Guns.ak);
	if (gun != null)
		gun.SetClip1(clip);
}

function HyperDraw::Tick(now) {
	foreach (id, want in clone Wanted) {
		if (!want.p.IsValid() || !want.p.IsAlive())
			delete Wanted[id];
		else if (Find(want.p, Guns.ak) == null) {
			delete Wanted[id];
			Give(want.p, want.clip);
		}
	}
}

::HyperDM.Register(HyperDraw);
