const STATUE_GROUP = 11;
// Stands still until a gravity gun takes hold of it.
const STATUE_STILL = 72;

// The ray of the materializer (hyperdm_matter.nut), and the statues of matter it turns its victims into. They stand until someone breaks them.
::HyperStatue <- {
	Id = "statue",
	// From tools/statue.py. Bodies of one build share a statue.
	Path = "models/hyperdm/statue_",
	Models = [ "male_07", "female_02", "combine_soldier", "combine_super_soldier", "police", "teto", "miku", "gordon", "hecu" ],
	Shared = { male_ = "male_07", female_ = "female_02", combine_soldier_prisonguard = "combine_soldier" },
	Health = 40,
	Max = 24,
	// Nobody gets stuck in a new one: it is solid to players once none is this close.
	Clear = 44.0,
	Sounds = { Make = "physics/glass/glass_impact_hard1.wav", Break = "physics/glass/glass_sheet_break1.wav" },

	Standing = []
}

// The gluon gun's beam in the colour of matter, a little weaker. What it changes while it runs has to be listed here, or it would change the gluon gun's.
::HyperStatue.Ray <- {
	Damage = 26,
	Splash = 9,
	Sounds = { Start = "ambient/levels/citadel/portal_beam_shoot2.wav", Run = "ambient/levels/citadel/portal_beam_loop1.wav", Off = "physics/glass/glass_sheet_impact_soft2.wav" },
	HumAfter = 1.5,
	Layers = [ { look = "ray", width = 16.0, amount = 190, scroll = 30 }, { look = "plain", width = 1.0, amount = 230 }, { look = "plain", width = 0.8, amount = 180, noise = 3.0 } ],

	Glow = "",
	Beams = [],
	Hit = "",
	Mouth = "",
	Left = 0.0,
	Then = 0.0,
	Firing = false,
	Dry = false,
	Humming = false,
	Since = 0.0,
	HurtAt = 0.0,
	ShakeAt = 0.0,
	Parts = null,
	Beyond = null,
	Burnt = {}
}.setdelegate(::HyperGluon);

function HyperStatue::Ray::Take(p) {
	local side = p.GetTeam() == HyperTeam.COMBINE ? "combine" : "rebels";
	Glow = ::HyperMatter.Color(p);
	Hit = "hyperdm_matter_" + side + "_hit";
	Mouth = "hyperdm_matter_" + side + "_muzzle";
	Beams = [];
	foreach (layer in Layers) {
		local beam = clone layer;
		beam.color <- Glow;
		Beams.append(beam);
	}
	::HyperGluon.Take.call(this, p);
}

function HyperStatue::Ray::Burn(p, victim, damage, dir, spot) {
	if (!::HyperStatue.New(victim))
		::HyperGluon.Burn.call(this, p, victim, damage, dir, spot);
}

function HyperStatue::Precache() {
	foreach (name in Models)
		PrecacheModel(Path + name + ".mdl");
	foreach (list in [ Sounds, Ray.Sounds ])
		foreach (name, path in list)
			PrecacheSound(path);
}

function HyperStatue::Look(model) {
	local parts = split(model, "/");
	local name = parts[parts.len() - 1];
	name = name.slice(0, name.len() - 4);
	foreach (start, one in Shared)
		if (name.find(start) == 0)
			name = one;
	return Models.find(name) == null ? null : Path + name + ".mdl";
}

// The ray that made a statue leaves it whole until the trigger is let go.
function HyperStatue::New(ent) {
	foreach (s in Standing)
		if (s.ent == ent)
			return s.born >= Ray.Since;
	return false;
}

// Puts a statue in the place of whoever the ray has just killed. Returns whether it did.
function HyperStatue::Make(p) {
	local look = Ray.Burst(p) ? Look(p.GetModelName()) : null;
	if (look == null)
		return false;
	local standing = NetProps.GetPropEntity(p, "m_hGroundEntity") != null;
	local ent = SpawnEntityFromTable("prop_physics_override", { targetname = "hyperdm_statue", model = look, origin = p.GetOrigin() + Vector(0, 0, 1), angles = QAngle(0, p.EyeAngles().y, 0),
	                                                            health = Health, skin = ::HyperMatter.Skin(::HyperPrize.Holder, "live"), disableshadows = 1, spawnflags = standing ? STATUE_STILL : 0 });
	if (ent == null)
		return false;
	local body = NetProps.GetPropEntity(p, "m_hRagdoll");
	if (body != null)
		body.Kill();
	ent.SetCollisionGroup(STATUE_GROUP);
	ent.SetPhysVelocity(p.GetAbsVelocity() * 0.5);
	ent.ValidateScriptScope();
	ent.GetScriptScope().Broken <- function() { ::HyperStatue.Shatter(self); };
	ent.ConnectOutput("OnBreak", "Broken");
	EmitSoundOn(Sounds.Make, ent);
	Standing.append({ ent = ent, born = Time(), solid = false });
	if (Standing.len() > Max && Standing[0].ent.IsValid())
		Standing[0].ent.AcceptInput("Break", "", null, null);
	return true;
}

// The client makes the splinters. HL2DM keeps a broken prop around, so it has to go by hand.
function HyperStatue::Shatter(ent) {
	EmitSoundOn(Sounds.Break, ent);
	EntFireByHandle(ent, "Kill", "", 0.0, null, null);
	Standing = Standing.filter(@(i, s) s.ent != ent);
}

function HyperStatue::Alone(ent) {
	foreach (p in ::HyperDM.Players())
		if (p.IsAlive() && (p.GetCenter() - ent.GetCenter()).Length2D() < Clear && fabs(p.GetCenter().z - ent.GetCenter().z) < Clear * 2)
			return false;
	return true;
}

function HyperStatue::Tick(now) {
	for (local i = Standing.len() - 1; i >= 0; i--) {
		local s = Standing[i];
		if (!s.ent.IsValid())
			Standing.remove(i);
		else if (!s.solid && Alone(s.ent)) {
			s.solid = true;
			s.ent.SetCollisionGroup(0);
		}
	}
}

::HyperDM.Register(HyperStatue);
