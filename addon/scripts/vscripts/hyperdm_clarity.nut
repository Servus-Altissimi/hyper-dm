::HyperClarity <- {
	Id = "clarity",
	ScanEvery = 0.05,
	Outlines = true,
	OutlinePath = "models/hyperdm/outline2_",
	LayerPath = "hyperdm/outline_",
	Layers = [ "mask", "mask_open" ],
	Lines = [ "ally", "gold", "white", "violet", "teal" ],
	LineBands = 4,
	Shapes = [ "male", "female", "combine_soldier", "combine_soldier_prisonguard", "combine_super_soldier", "police", "canister", "tau", "gluon", "matter", "portal" ],
	AllySkin = 0,
	// Seen by both teams.
	GoldSkin = 1,
	WhiteSkin = 2,
	TealSkin = 4,
	// A team mate's line fades from their team's colour to the last one as they lose health.
	TeamShades = { [2] = [ 26, 115, 255 ], [3] = [ 255, 89, 13 ] },
	HurtShade = [ 255, 0, 0 ],
	Wanted = null,
	WantedSkin = 1,
	WantedTint = null,

	// Below this field of view the game draws the gun in the hands upside down in a corner.
	ScopeFov = 45,
	// Seconds that the view takes to widen again.
	ScopeOut = 0.25,

	Scoped = {},
	Marked = {},
	ScanAt = 0.0
}

function HyperClarity::Precache() {
	// The engine drops $ignorez from a material that first loads with a model, so these load on their own before it.
	foreach (name in Layers)
		PrecacheModel(LayerPath + name + ".vmt");
	foreach (name in Lines)
		for (local band = 0; band < LineBands; band++)
			PrecacheModel(LayerPath + name + band + ".vmt");
	foreach (shape in Shapes)
		PrecacheModel(OutlinePath + shape + ".mdl");
}

function HyperClarity::Shape(p) {
	local path = p.GetModelName().tolower();
	if (path.find("/female") != null)
		return "female";
	if (path.find("/male") != null)
		return "male";
	foreach (shape in Shapes)
		if (path == "models/" + shape + ".mdl")
			return shape;
	return null;
}

function HyperClarity::Skin(p) {
	if (!Outlines || !::HyperDM.Playing(p))
		return null;
	if (p == Wanted)
		return WantedSkin;
	return ::HyperDM.Teamplay() && p.GetTeam() in TeamShades ? AllySkin : null;
}

function HyperClarity::Shade(team, share) {
	local full = TeamShades[team];
	if (share > 1.0)
		share = 1.0;
	local blend = @(i) (HurtShade[i] + (full[i] - HurtShade[i]) * share).tointeger();
	return blend(0) + " " + blend(1) + " " + blend(2);
}

// Gives a white line another colour. A game keeps the materials it has loaded, so a new colour in the pack would only show after a restart.
function HyperClarity::Dye(outline, color) {
	if (color != null)
		outline.AcceptInput("Color", color, null, null);
}

function HyperClarity::Tint(p, entry) {
	if (entry.skin != AllySkin || entry.health == p.GetHealth())
		return;
	entry.health = p.GetHealth();
	entry.outline.AcceptInput("Color", Shade(entry.team, entry.health.tofloat() / p.GetMaxHealth()), null, null);
}

function HyperClarity::Unmark(id) {
	if (!(id in Marked))
		return;
	local entry = Marked[id];
	delete Marked[id];
	foreach (ent in [ entry.beacon, entry.outline ])
		if (ent.IsValid())
			ent.Kill();
}

function HyperClarity::Draw(on, shape, skin) {
	local outline = SpawnEntityFromTable("prop_dynamic_ornament", { origin = on.GetOrigin(), model = OutlinePath + shape + ".mdl",
	                                                                skin = skin, solid = 0, disableshadows = 1 });
	outline.AcceptInput("SetAttached", "!activator", on, on);
	return { outline = outline, beacon = Beacon(outline) };
}

// For things that only turn and have no bones to follow.
function HyperClarity::Frame(on, shape, skin) {
	local outline = SpawnEntityFromTable("prop_dynamic_override", { origin = on.GetOrigin(), angles = on.GetAbsAngles(), model = OutlinePath + shape + ".mdl",
	                                                                skin = skin, solid = 0, disableshadows = 1 });
	outline.AcceptInput("SetParent", "!activator", on, on);
	return { outline = outline, beacon = Beacon(outline) };
}

function HyperClarity::Beacon(outline) {
	// Always sent to every client, and its parents with it, so it shows through any wall.
	local beacon = SpawnEntityFromTable("env_lightglow", { origin = outline.GetOrigin(), rendercolor = "0 0 0", VerticalGlowSize = 0, HorizontalGlowSize = 0 });
	beacon.AcceptInput("SetParent", "!activator", outline, outline);
	return beacon;
}

function HyperClarity::Mark(p) {
	local id = p.entindex();
	local skin = Skin(p);
	local shape = skin == null ? null : Shape(p);
	if (id in Marked) {
		local entry = Marked[id];
		if (entry.skin == skin && entry.shape == shape && entry.team == p.GetTeam() && entry.outline.IsValid()) {
			Tint(p, entry);
			return;
		}
		Unmark(id);
	}
	if (shape == null)
		return;
	local drawn = Draw(p, shape, skin);
	// The client compares this team with the viewer's and hides the outline from enemies.
	NetProps.SetPropInt(drawn.outline, "m_iTeamNum", p.GetTeam());
	Marked[id] <- { skin = skin, shape = shape, team = p.GetTeam(), outline = drawn.outline, beacon = drawn.beacon, health = -1 };
	Tint(p, Marked[id]);
	if (p == Wanted)
		Dye(drawn.outline, WantedTint);
}

function HyperClarity::Scope(p, now) {
	local id = p.entindex();
	local fov = NetProps.GetPropInt(p, "m_iFOV");
	if (fov > 0 && fov < ScopeFov) {
		Scoped[id] <- now + ScopeOut;
		NetProps.SetPropBool(p, "m_Local.m_bDrawViewmodel", false);
	}
	else if (id in Scoped && now >= Scoped[id]) {
		delete Scoped[id];
		NetProps.SetPropBool(p, "m_Local.m_bDrawViewmodel", true);
	}
}

function HyperClarity::Tick(now) {
	foreach (p in ::HyperDM.Players())
		Scope(p, now);
	if (now < ScanAt)
		return;
	ScanAt = now + ScanEvery;
	foreach (p in ::HyperDM.Players())
		Mark(p);
}

function HyperClarity::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Unmark(p.entindex());
}

function HyperClarity::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Unmark(p.entindex());
}

::HyperDM.Register(HyperClarity);
