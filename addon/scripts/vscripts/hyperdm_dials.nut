const SECOND_SLOT = 1;
// The counters and the crosshair.
const HIDE_COUNTERS = 264;
// The game's kill feed, which has no icons for our guns.
const HIDE_FEED = 64;
const UNDRAWN = 32;

// Health, armour, ammunition and a kill feed for everyone, drawn by a model in the second gun slot. See tools/dials.py.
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
	// First dial of each.
	Sides = 0,
	Health = 1,
	Suit = 4,
	Ammo = 7,
	Spare = 10,
	Alt = 13,
	Team = 14,
	Rows = 15,
	// The feed: how many rows, and seconds each stays.
	FeedRows = 3,
	FeedLife = 6.0,
	// In the order of tools/dials.py.
	Faces = [ "combine_soldier", "combine_soldier_prisonguard", "combine_super_soldier", "police", "male_01", "male_02", "male_03", "male_04", "male_05", "male_06", "male_07",
	          "male_08", "male_09", "female_01", "female_02", "female_03", "female_04", "female_06", "female_07", "miku", "hecu", "teto", "gordon" ],
	Kills = [ "357", "ar2", "crossbow_bolt", "smg1", "shotgun", "rpg_missile", "grenade_frag", "pistol", "physics", "combine_ball", "smg1_grenade", "crowbar", "stunstick", "slam",
	          "tau", "gluon", "ak", "skull" ],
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

function HyperDials::OnGameEvent_player_death(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	if (victim == null)
		return;
	local killer = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	if (killer == victim)
		killer = null;
	local weapon = ("weapon" in params) ? params.weapon : "";
	local how = Kills.find("weapon_" + weapon != ::HyperPrize.Weapon ? weapon : killer != null && killer == ::HyperPrize.Holder ? ::HyperPrize.Kind : "ak");
	if (how == null)
		how = Kills.find(killer == null ? "skull" : "physics");
	// As dials: 0 shows nothing.
	Feed.insert(0, { until = Time() + FeedLife, dials = [ killer == null ? 0 : Face(killer) + 1, how + 1, Face(victim) + 1 ] });
	if (Feed.len() > FeedRows)
		Feed.pop();
}

function HyperDials::Roll(s) {
	for (local row = 0; row < FeedRows; row++)
		for (local i = 0; i < 3; i++) {
			local step = row < Feed.len() ? Feed[row].dials[i] : 0;
			Set(s, Rows + row * 3 + i, step, step * Fine);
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
	local was = NetProps.GetPropInt(p, "m_Local.m_iHideHUD") | HIDE_FEED;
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
	while (Feed.len() > 0 && now >= Feed.top().until)
		Feed.pop();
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
