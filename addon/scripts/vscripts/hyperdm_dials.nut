const SECOND_SLOT = 1;
// The counters and the crosshair.
const HIDE_COUNTERS = 264;
const UNDRAWN = 32;

// Health, armour and ammunition for everyone, drawn by a model in the second gun slot. See tools/dials.py.
::HyperDials <- {
	Id = "dials",
	Model = "models/hyperdm/dials2.mdl",
	Every = 0.05,
	// Reading reserve ammo is the costly part.
	ReserveEvery = 0.2,
	HurtAt = 25,
	// The game draws no guns, and so none of this, in a view narrower than this.
	Zoomed = 50,
	// Half the width of each shape of screen, 480 lines tall; Narrow and Reach as in tools/dials.py.
	Shapes = { ["5:4"] = 300.0, ["4:3"] = 320.0, ["16:10"] = 384.0, ["16:9"] = 426.7, ["21:9"] = 573.3, ["32:9"] = 853.3 },
	Usual = "16:9",
	Narrow = 300.0,
	Reach = 554.0,
	// First dial of each counter; its plate, and then its digits.
	Health = 2,
	Suit = 6,
	Ammo = 10,
	Spare = 14,
	Alt = 17,
	Dot = 20,
	Team = 21,
	// Of a step, in the pose parameter.
	Step = 25.0 / 255.0,

	NextAt = 0.0,
	Shape = {},
	State = {}
}

function HyperDials::Start() {
	PrecacheModel(Model);
}

function HyperDials::Give(p) {
	local view = Entities.CreateByClassname("predicted_viewmodel");
	view.SetAbsOrigin(p.EyePosition());
	NetProps.SetPropEntity(view, "m_hOwner", p);
	NetProps.SetPropInt(view, "m_nViewModelIndex", SECOND_SLOT);
	view.DispatchSpawn();
	view.SetModel(Model);
	view.AcceptInput("SetParent", "!activator", p, null);
	NetProps.SetPropEntityArray(p, "m_hViewModel", view, SECOND_SLOT);
	return { p = p, view = view, dials = {}, skin = 0, gun = null, reserves = {}, readAt = 0.0 };
}

function HyperDials::Of(p) {
	local id = p.entindex();
	if (id in State) {
		local s = State[id];
		if (s.p == p && s.view.IsValid() && NetProps.GetPropEntityArray(p, "m_hViewModel", SECOND_SLOT) == s.view)
			return s;
		Take(s);
	}
	State[id] <- Give(p);
	return State[id];
}

function HyperDials::Take(s) {
	if (s.view.IsValid())
		s.view.Kill();
}

function HyperDials::Turn(s, dial, step) {
	Set(s, dial, step, step * Step);
}

function HyperDials::Set(s, dial, mark, value) {
	if (dial in s.dials && s.dials[dial] == mark)
		return;
	s.dials[dial] <- mark;
	NetProps.SetPropFloatArray(s.view, "m_flPoseParameter", value, dial);
}

// Both sides sit at the edges of the player's own screen.
function HyperDials::Spread(s, shape) {
	foreach (side in [ 0, 1 ])
		Set(s, side, shape, (Shapes[shape] - Narrow) / Reach);
}

// Digits from the left; a number below 0 shows nothing.
function HyperDials::Digits(s, first, count, number) {
	local text = number < 0 ? "" : number.tostring();
	if (text.len() > count)
		text = "999".slice(0, count);
	for (local i = 0; i < count; i++)
		Turn(s, first + i, i < text.len() ? text[i] - '0' + 1 : 0);
}

function HyperDials::Counter(s, plate, count, number) {
	Turn(s, plate, number < 0 ? 0 : 1);
	Digits(s, plate + 1, count, number);
}

// The game lists reserve ammo only in the table of everything a player has.
function HyperDials::Reserves(s, p, gun) {
	if (gun == s.gun && Time() < s.readAt)
		return s.reserves;
	s.gun = gun;
	s.readAt = Time() + ReserveEvery;
	local all = {};
	NetProps.GetTable(p, 1, all);
	s.reserves = "m_iAmmo" in all ? all.m_iAmmo : {};
	return s.reserves;
}

function HyperDials::Reserve(reserves, kind) {
	local key = format("%03d", kind);
	return kind >= 0 && key in reserves ? reserves[key] : -1;
}

function HyperDials::Guns(s, p, gun) {
	if (gun == null) {
		Counter(s, Ammo, 3, -1);
		Digits(s, Spare, 3, -1);
		Counter(s, Alt, 2, -1);
		return;
	}
	local prize = ::HyperPrize.Is(gun);
	local reserves = prize ? {} : Reserves(s, p, gun);
	local spare = Reserve(reserves, gun.GetPrimaryAmmoType());
	local clip = gun.GetMaxClip1() > 0 ? gun.Clip1() : -1;
	Counter(s, Ammo, 3, clip < 0 ? spare : clip);
	Digits(s, Spare, 3, clip < 0 ? -1 : spare);
	Counter(s, Alt, 2, Reserve(reserves, gun.GetSecondaryAmmoType()));
}

function HyperDials::InScope(p) {
	local fov = NetProps.GetPropInt(p, "m_iFOV");
	return fov > 0 && fov < Zoomed;
}

function HyperDials::Hide(p, on) {
	local was = NetProps.GetPropInt(p, "m_Local.m_iHideHUD");
	local hidden = on ? was | HIDE_COUNTERS : was & ~HIDE_COUNTERS;
	if (hidden != was)
		NetProps.SetPropInt(p, "m_Local.m_iHideHUD", hidden);
}

function HyperDials::Show(p) {
	local s = Of(p);
	Hide(p, !p.IsAlive() || !InScope(p));
	local effects = NetProps.GetPropInt(s.view, "m_fEffects");
	if (effects & UNDRAWN)
		NetProps.SetPropInt(s.view, "m_fEffects", effects & ~UNDRAWN);
	local alive = p.IsAlive();
	local health = alive ? p.GetHealth() : -1;
	local suit = alive ? NetProps.GetPropInt(p, "m_ArmorValue") : 0;
	Counter(s, Health, 3, health);
	Counter(s, Suit, 3, suit > 0 ? suit : -1);
	Guns(s, p, alive ? NetProps.GetPropEntity(p, "m_hActiveWeapon") : null);
	Turn(s, Dot, alive ? 1 : 0);
	Turn(s, Team, !alive || !::HyperDM.Teamplay() ? 0 : p.GetTeam() == HyperTeam.COMBINE ? 1 : 2);
	Spread(s, p.entindex() in Shape ? Shape[p.entindex()] : Usual);
	local skin = health <= HurtAt ? 1 : 0;
	if (skin != s.skin) {
		s.skin = skin;
		NetProps.SetPropInt(s.view, "m_nSkin", skin);
	}
}

function HyperDials::Tick(now) {
	if (now < NextAt)
		return;
	NextAt = now + Every;
	foreach (id, s in clone State)
		if (!s.p.IsValid()) {
			Take(s);
			delete State[id];
			if (id in Shape)
				delete Shape[id];
		}
	foreach (p in ::HyperDM.Players())
		if (!IsPlayerABot(p) && p.GetTeam() != HyperTeam.SPECTATOR)
			Show(p);
}

::HyperDM.Register(HyperDials);
