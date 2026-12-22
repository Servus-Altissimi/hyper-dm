::HyperClarity <- {
	Id = "clarity",
	Trails = { crossbow_bolt = "255 230 150", rpg_missile = "255 140 60", grenade_ar2 = "160 255 160", npc_grenade_frag = "255 90 70" },
	TrailSprite = "sprites/laserbeam.vmt",
	TrailLife = 0.35,
	TrailWidth = 6.0,
	TrailAlpha = 180,
	ScanEvery = 0.05,

	Markers = true,
	MarkerSprite = "sprites/arrow.vmt",
	MarkerHeight = 86.0,
	MarkerScale = 0.12,
	MarkerAlpha = 200,
	TeamColors = { [2] = "90 170 255", [3] = "255 150 60" },

	Seen = {},
	Marked = {},
	ScanAt = 0.0
}

function HyperClarity::Precache() {
	PrecacheModel(TrailSprite);
	PrecacheModel(MarkerSprite);
}

function HyperClarity::Attach(parent, ent) {
	ent.AcceptInput("SetParent", "!activator", parent, parent);
}

function HyperClarity::Trail(projectile, color) {
	local trail = SpawnEntityFromTable("env_spritetrail", { origin = projectile.GetOrigin(), spritename = TrailSprite, rendercolor = color,
	                                                        rendermode = 5, renderamt = TrailAlpha, lifetime = TrailLife,
	                                                        startwidth = TrailWidth, endwidth = 0.5 });
	Attach(projectile, trail);
	return trail;
}

function HyperClarity::ScanProjectiles() {
	foreach (cls, color in Trails) {
		local e = null;
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			local id = e.entindex();
			if (id in Seen && Seen[id].projectile == e)
				continue;
			Seen[id] <- { projectile = e, trail = Trail(e, color) };
		}
	}
	foreach (id, entry in clone Seen)
		if (!entry.projectile.IsValid()) {
			if (entry.trail.IsValid())
				EntFireByHandle(entry.trail, "Kill", "", TrailLife, null, null);
			delete Seen[id];
		}
}

function HyperClarity::Unmark(id) {
	if (!(id in Marked))
		return;
	local entry = Marked[id];
	if (entry.sprite.IsValid())
		entry.sprite.Kill();
	delete Marked[id];
}

function HyperClarity::Mark(p) {
	local id = p.entindex();
	local team = p.GetTeam();
	if (id in Marked && Marked[id].team == team && Marked[id].sprite.IsValid())
		return;
	Unmark(id);
	if (!(team in TeamColors))
		return;
	local sprite = SpawnEntityFromTable("env_sprite", { origin = p.GetOrigin() + Vector(0, 0, MarkerHeight), model = MarkerSprite,
	                                                    rendermode = 5, renderamt = MarkerAlpha, rendercolor = TeamColors[team],
	                                                    scale = MarkerScale, spawnflags = 1 });
	Attach(p, sprite);
	Marked[id] <- { team = team, sprite = sprite };
}

function HyperClarity::UpdateMarkers() {
	local teamplay = ::HyperDM.Teamplay();
	foreach (p in ::HyperDM.Players()) {
		if (teamplay && Markers && ::HyperDM.Playing(p))
			Mark(p);
		else
			Unmark(p.entindex());
	}
}

function HyperClarity::Tick(now) {
	if (now < ScanAt)
		return;
	ScanAt = now + ScanEvery;
	ScanProjectiles();
	UpdateMarkers();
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
