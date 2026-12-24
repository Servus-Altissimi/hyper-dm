// A chat command for every great gun and the rifle: a game without the pack shows them under another gun's name.
::HyperDraw <- {
	Id = "draw",
	Guns = [ "tau", "gluon", "matter", "portal", "ak" ],

	Wanted = {}
}

function HyperDraw::Find(p, great) {
	foreach (w in ::HyperLoot.Weapons(p))
		if (w.GetClassname() == ::HyperPrize.Weapon && ::HyperPrize.Is(w) == great)
			return w;
	return null;
}

// Only a new gun is drawn at once, so the old one goes. A great gun comes back by itself; the rifle waits for the next tick.
function HyperDraw::Ask(p, name) {
	local gun = name == "ak" || name == ::HyperPrize.Kind ? Find(p, name != "ak") : null;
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
	::HyperPrize.Hand(p, ::HyperPrize.Weapon);
	local gun = Find(p, false);
	if (gun != null)
		gun.SetClip1(clip);
}

function HyperDraw::Tick(now) {
	foreach (id, want in clone Wanted) {
		if (!want.p.IsValid() || !want.p.IsAlive())
			delete Wanted[id];
		else if (Find(want.p, false) == null) {
			delete Wanted[id];
			Give(want.p, want.clip);
		}
	}
}

::HyperDM.Register(HyperDraw);
