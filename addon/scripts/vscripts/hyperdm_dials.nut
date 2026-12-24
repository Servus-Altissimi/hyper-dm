const SECOND_SLOT = 1;
// The counters and the crosshair.
const HIDE_COUNTERS = 264;
const UNDRAWN = 32;

// Health, armour, ammunition and the faces beside the names of the game's kill feed for everyone, drawn by a model in the second gun slot. See tools/dials.py.
::HyperDials <- {
	Id = "dials",
	Model = "models/hyperdm/dials3.mdl",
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
	// First dial of each.
	Sides = 0,
	Health = 1,
	Suit = 4,
	Ammo = 7,
	Spare = 10,
	Alt = 13,
	Team = 14,
	Rows = 15,
	// How many rows get faces, how many the game shows at once, and for how long.
	FeedRows = 3,
	FeedMost = 4,
	FeedLife = 6.0,
	// In the order of tools/dials.py.
	Faces = [ "combine_soldier", "combine_soldier_prisonguard", "combine_super_soldier", "police", "male_01", "male_02", "male_03", "male_04", "male_05", "male_06", "male_07",
	          "male_08", "male_09", "female_01", "female_02", "female_03", "female_04", "female_06", "female_07", "miku", "hecu", "teto", "gordon" ],
	// How far a killer's face can move, as in tools/dials.py, and the size of the feed's names and icons, on a screen 480 tall.
	Slide = 420.0,
	NameSize = 11.39,
	IconSize = 31.19,
	Between = 1.98,
	// Thousandths of the size: every letter of the game's font from the space on, and its kill icons.
	Letters = [ 215, 356, 349, 604, 597, 812, 626, 229, 293, 293, 394, 491, 170, 404, 176, 314, 555, 440, 499, 517, 502, 541, 519, 559, 549, 519, 176, 176, 481, 529,
	            481, 512, 726, 575, 640, 631, 666, 591, 557, 648, 670, 276, 497, 641, 576, 804, 717, 650, 610, 640, 628, 597, 529, 683, 532, 861, 558, 529, 580, 316,
	            314, 316, 470, 546, 219, 529, 542, 453, 542, 499, 343, 563, 577, 242, 266, 551, 300, 941, 577, 507, 542, 542, 394, 489, 361, 577, 495, 747, 529, 478,
	            508, 286, 246, 286, 512 ],
	OtherLetter = 600,
	Icons = { ["357"] = 1370, ar2 = 1591, crossbow_bolt = 1518, smg1 = 1339, shotgun = 1673, rpg_missile = 1626, grenade_frag = 850, pistol = 970, physics = 909, combine_ball = 1077,
	          smg1_grenade = 1090, crowbar = 1584, stunstick = 1599, slam = 967 },
	Skull = 1026,
	// Of a step, in the pose parameter.
	Step = 25.0 / 255.0,
	Fine = 10.0 / 255.0,

	NextAt = 0.0,
	Shape = {},
	Feed = [],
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
	Set(s, Sides, shape, (Shapes[shape] - Narrow) / Reach);
}

// Digits from the left; a number below 0 shows nothing.
function HyperDials::Digits(s, first, count, number) {
	local text = number < 0 ? "" : number.tostring();
	if (text.len() > count)
		text = "999".slice(0, count);
	for (local i = 0; i < count; i++)
		Turn(s, first + i, i < text.len() ? text[i] - '0' + 1 : 0);
}

function HyperDials::Face(p) {
	local model = p.GetModelName().tolower();
	foreach (i, name in Faces)
		if (model.find("/" + name + ".mdl") != null)
			return i;
	return Faces.find(p.GetTeam() == HyperTeam.COMBINE ? "combine_soldier" : "male_07");
}

function HyperDials::Width(name) {
	local wide = 0;
	foreach (letter in name)
		// The later bytes of a letter beyond plain ones are part of it.
		if ((letter & 0xC0) != 0x80)
			wide += letter >= 32 && letter - 32 < Letters.len() ? Letters[letter - 32] : OtherLetter;
	return wide * NameSize / 1000.0;
}

function HyperDials::OnGameEvent_player_death(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	if (victim == null)
		return;
	local killer = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (killer == victim)
		killer = null;
	local weapon = ("weapon" in params) ? params.weapon : "", slide = 0.0;
	if (killer != null)
		slide = Between + Width(::HyperDM.Name(killer)) + Width(::HyperDM.Name(victim)) + (weapon in Icons ? Icons[weapon] : Skull) * IconSize / 1000.0;
	Feed.append({ until = Time() + FeedLife, slide = slide < Slide ? slide / Slide : 1.0, killer = killer == null ? 0 : Face(killer) + 1, victim = Face(victim) + 1 });
	if (Feed.len() > FeedMost)
		Feed.remove(0);
}

function HyperDials::Roll(s) {
	for (local i = 0; i < FeedRows; i++) {
		local row = i < Feed.len() ? Feed[i] : { slide = 0.0, killer = 0, victim = 0 }, first = Rows + i * 3;
		Set(s, first, row.slide, row.slide);
		Set(s, first + 1, row.killer, row.killer * Fine);
		Set(s, first + 2, row.victim, row.victim * Fine);
	}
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
		Digits(s, Ammo, 3, -1);
		Digits(s, Spare, 3, -1);
		Digits(s, Alt, 1, -1);
		return;
	}
	local prize = ::HyperPrize.Is(gun);
	local reserves = prize ? {} : Reserves(s, p, gun);
	local spare = Reserve(reserves, gun.GetPrimaryAmmoType());
	local clip = gun.GetMaxClip1() > 0 ? gun.Clip1() : -1;
	Digits(s, Ammo, 3, clip < 0 ? spare : clip);
	Digits(s, Spare, 3, clip < 0 ? -1 : spare);
	Digits(s, Alt, 1, Reserve(reserves, gun.GetSecondaryAmmoType()));
}

function HyperDials::InScope(p) {
	local fov = NetProps.GetPropInt(p, "m_iFOV");
	return fov > 0 && fov < Zoomed;
}

function HyperDials::Hide(p, on) {
	local was = NetProps.GetPropInt(p, "m_Local.m_iHideHUD");
	local hidden = on ? was | HIDE_COUNTERS : was & ~HIDE_COUNTERS;
	NetProps.SetPropInt(p, "m_Local.m_iHideHUD", hidden);
}

function HyperDials::Show(p) {
	local s = Of(p);
	// The view at the end of a match is as narrow as a scope.
	Hide(p, !p.IsAlive() || ::HyperWin.View != null || !InScope(p));
	local effects = NetProps.GetPropInt(s.view, "m_fEffects");
	if (effects & UNDRAWN)
		NetProps.SetPropInt(s.view, "m_fEffects", effects & ~UNDRAWN);
	local alive = p.IsAlive();
	local health = alive ? p.GetHealth() : -1;
	local suit = alive ? NetProps.GetPropInt(p, "m_ArmorValue") : 0;
	Digits(s, Health, 3, health);
	Digits(s, Suit, 3, suit > 0 ? suit : -1);
	Guns(s, p, alive ? NetProps.GetPropEntity(p, "m_hActiveWeapon") : null);
	// The crosshair comes with it, and alone at 3.
	Turn(s, Team, !alive ? 0 : !::HyperDM.Teamplay() ? 3 : p.GetTeam() == HyperTeam.COMBINE ? 1 : 2);
	Roll(s);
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
	while (Feed.len() > 0 && now >= Feed[0].until)
		Feed.remove(0);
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
