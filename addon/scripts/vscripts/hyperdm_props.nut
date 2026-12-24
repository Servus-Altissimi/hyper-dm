const JUNK_GROUP = 11;
const NO_DRAW = 32;
const ALWAYS_SENT = 131072;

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
	Shown = null,

	// A game that missed the word that the walls are off hears it again this long after its player came, by a blink of this length.
	TellAfter = 3.0,
	Blink = 0.1,
	Told = {},
	CheckEvery = 2.0,
	CheckAt = 0.0,
	TellAt = null,
	BlinkAt = null,

	// How far around a player a report looks.
	ReportRange = 700.0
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
	Walls("Deactivate");
	local e = null;
	while ((e = Entities.FindByClassname(e, "func_lod")) != null)
		NetProps.SetPropFloat(e, "m_fDisappearDist", Always);
}

function HyperProps::Walls(input) {
	local e = null;
	while ((e = Entities.FindByClassname(e, "func_occluder")) != null)
		e.AcceptInput(input, "", null, null);
}

function HyperProps::WallsOn() {
	local on = 0, e = null;
	while ((e = Entities.FindByClassname(e, "func_occluder")) != null)
		on += NetProps.GetPropInt(e, "m_bActive");
	return on;
}

// Whatever turned them back on, they do not stay on. A door also shuts the view behind it, gun portals or not.
function HyperProps::Check() {
	local on = WallsOn();
	if (on > 0) {
		::HyperDM.Log("props: " + on + " hiding walls were on again");
		Walls("Deactivate");
	}
	local e = null;
	while ((e = Entities.FindByClassname(e, "func_areaportal")) != null)
		e.AcceptInput("Open", "", null, null);
}

function HyperProps::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null || IsPlayerABot(p) || p.entindex() in Told)
		return;
	Told[p.entindex()] <- true;
	TellAt = Time() + TellAfter;
}

function HyperProps::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p.entindex() in Told)
		delete Told[p.entindex()];
}

function HyperProps::Retell(now) {
	if (BlinkAt != null && now >= BlinkAt) {
		BlinkAt = null;
		Walls("Deactivate");
	}
	if (TellAt != null && now >= TellAt) {
		TellAt = null;
		BlinkAt = now + Blink;
		Walls("Activate");
	}
}

// Writes to the server log what stands around a player who sees something missing.
function HyperProps::Report(p) {
	local eye = p.EyePosition(), a = p.EyeAngles(), on = WallsOn(), e = null;
	local held = ::HyperPortal.Burden(p);
	::HyperDM.Log("bug: " + GetMapName() + " eye " + eye.x + " " + eye.y + " " + eye.z + " angles " + a.x + " " + a.y + " walls on " + on
	              + " holds " + (held == null ? "nothing" : held.entindex().tostring()));
	while ((e = Entities.FindInSphere(e, eye, ReportRange)) != null) {
		if (e.GetClassname().find("prop_physics") != 0)
			continue;
		local way = e.GetCenter() - eye;
		local body = ::HyperCorpse.Entry(e);
		::HyperDM.Log("bug: " + e.entindex() + " " + e.GetClassname() + " " + e.GetModelName() + " gap " + way.Length().tointeger() + " ahead "
		              + way.Dot(a.Forward()).tointeger() + " seen " + TraceLine(eye, e.GetCenter(), e) + " effects " + NetProps.GetPropInt(e, "m_fEffects")
		              + " mode " + NetProps.GetPropInt(e, "m_nRenderMode") + " group " + e.GetCollisionGroup() + " awake " + NetProps.GetPropInt(e, "m_bAwake")
		              + (body == null ? "" : " body, ragdoll " + (body.ragdoll != null)));
	}
}

function HyperProps::Meet(prop) {
	// The engine sends what has this skybox flag to everyone, whether or not it thinks they can see it.
	prop.AddEFlags(ALWAYS_SENT);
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
		// Only a lying body's box is meant to be unseen.
		if ((NetProps.GetPropInt(prop, "m_fEffects") & NO_DRAW) && ::HyperCorpse.Entry(prop) == null) {
			::HyperDM.Log("props: " + prop.GetModelName() + " was not drawn");
			prop.SetDrawEnabled(true);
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
	Retell(now);
	if (now >= CheckAt && BlinkAt == null) {
		CheckAt = now + CheckEvery;
		Check();
	}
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
