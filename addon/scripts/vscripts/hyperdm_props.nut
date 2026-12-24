const JUNK_GROUP = 11;
const NO_DRAW = 32;

// Bots throw what lies around, and small things never stand in a player's way.
::HyperProps <- {
	Id = "props",
	ThrowEvery = 5.0,
	ThrowReach = 220.0,
	ThrowRange = 1100.0,
	ThrowSpeed = 1300.0,
	ThrowLift = 0.12,
	ThrowChance = 60,

	SoftEvery = 0.5,
	// Junk is at most this long, or has two sides thinner than Thin.
	Small = 30.0,
	Thin = 12.0,
	// Faster than this it hits players again.
	Rolling = 120.0,

	// Farther than any map is long.
	Always = 60000.0,

	NextThrow = {},
	ThrowAt = 0.0,
	SoftAt = 0.0,
	Known = {},
	Shown = null
}

function HyperProps::Junk(prop) {
	local size = prop.GetBoundingMaxs() - prop.GetBoundingMins();
	local sides = [ size.x, size.y, size.z ];
	sides.sort();
	return sides[2] <= Small || sides[1] <= Thin;
}

// Old maps save work by hiding props behind walls and pieces of map far away, both in plain sight.
function HyperProps::Show() {
	Shown = SpawnEntityFromTable("info_target", { targetname = "hyperdm_shown" });
	local e = null;
	while ((e = Entities.FindByClassname(e, "func_occluder")) != null)
		e.AcceptInput("Deactivate", "", null, null);
	while ((e = Entities.FindByClassname(e, "func_lod")) != null)
		NetProps.SetPropFloat(e, "m_fDisappearDist", Always);
}

function HyperProps::Meet(prop) {
	// Props fade out with distance, some of them right in front of a player.
	NetProps.SetPropFloat(prop, "m_fadeMinDist", -1.0);
	NetProps.SetPropFloat(prop, "m_fadeMaxDist", 0.0);
	NetProps.SetPropFloat(prop, "m_flFadeScale", 0.0);
	if (prop.GetClassname() == "prop_physics_respawnable") {
		prop.ValidateScriptScope();
		// The game only hides a broken one, and leaves it solid.
		prop.GetScriptScope().Gone <- function() { EntFireByHandle(self, "Kill", "", 0.0, null, null); };
		prop.ConnectOutput("OnBreak", "Gone");
	}
	if (prop.GetMoveType() != 6 || prop.GetCollisionGroup() != 0 || prop.GetModelName().find("models/hyperdm/") == 0 || !Junk(prop))
		return false;
	prop.ValidateScriptScope();
	prop.GetScriptScope().Harden <- function() { self.SetCollisionGroup(0); };
	foreach (output in [ "OnPhysGunPickup", "OnPhysGunPunt" ])
		prop.ConnectOutput(output, "Harden");
	return true;
}

function HyperProps::Soften() {
	local seen = {}, broken = [];
	local prop = null;
	while ((prop = Entities.FindByClassname(prop, "prop_physics*")) != null) {
		// Broken before it was met.
		if (prop.GetClassname() == "prop_physics_respawnable" && (NetProps.GetPropInt(prop, "m_fEffects") & NO_DRAW)) {
			broken.append(prop);
			continue;
		}
		seen[prop] <- (prop in Known) ? Known[prop] : Meet(prop);
		if (seen[prop])
			prop.SetCollisionGroup(prop.GetPhysVelocity().Length() > Rolling ? 0 : JUNK_GROUP);
	}
	foreach (prop in broken)
		prop.Kill();
	Known = seen;
}

function HyperProps::Target(p) {
	local eye = p.EyePosition();
	local best = null;
	local near = ThrowRange;
	foreach (other in ::HyperDM.Players()) {
		if (!::HyperDM.Enemy(p, other))
			continue;
		local gap = (other.GetCenter() - eye).Length();
		if (gap < near && TraceLine(eye, other.GetCenter(), p) > 0.95) {
			near = gap;
			best = other;
		}
	}
	return best;
}

function HyperProps::Throw(p, target) {
	local from = p.EyePosition();
	local prop = null;
	while ((prop = Entities.FindInSphere(prop, p.GetOrigin(), ThrowReach)) != null) {
		if (!::HyperGrav.Liftable(prop) || TraceLine(from, prop.GetCenter(), prop) < 0.98)
			continue;
		local way = target.GetCenter() - prop.GetCenter();
		way.Norm();
		NetProps.SetPropEntity(prop, "m_hPhysicsAttacker", p);
		NetProps.SetPropFloat(prop, "m_flLastPhysicsInfluenceTime", Time());
		if (prop in Known && Known[prop])
			prop.SetCollisionGroup(0);
		prop.SetPhysVelocity((way + Vector(0, 0, ThrowLift)) * ThrowSpeed);
		if (::HyperCorpse.Entry(prop) != null) {
			::HyperCorpse.Grab(prop);
			::HyperCorpse.Release(prop);
		}
		EmitSoundOn(::HyperGrav.Sounds.Punt, p);
		return true;
	}
	return false;
}

function HyperProps::Tick(now) {
	if (Shown == null || !Shown.IsValid())
		Show();
	if (now >= SoftAt) {
		SoftAt = now + SoftEvery;
		Soften();
	}
	if (now < ThrowAt)
		return;
	ThrowAt = now + 0.25;
	foreach (p in ::HyperDM.Players()) {
		if (!IsPlayerABot(p) || !::HyperDM.Playing(p))
			continue;
		local id = p.entindex();
		if (id in NextThrow && now < NextThrow[id])
			continue;
		NextThrow[id] <- now + ThrowEvery * RandomFloat(0.7, 1.3);
		if (RandomInt(1, 100) > ThrowChance)
			continue;
		local target = Target(p);
		if (target != null)
			Throw(p, target);
	}
}

::HyperDM.Register(HyperProps);
