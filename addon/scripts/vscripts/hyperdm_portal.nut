const PORTAL_SKY = 6;
const PORTAL_PLAYER_MASK = 33636363;
const PORTAL_WALK = 2;
const PORTAL_FLY = 4;
const PORTAL_TOSS = 5;
const PORTAL_AT_CONTROLS = 128;

// The portal gun, for whoever carries the match's great gun (hyperdm_prize.nut): one portal on each trigger, and anyone can use them.
// Sizes, fitting and exit speeds are Portal's.
::HyperPortal <- {
	Id = "portal",
	Wide = 32.0,
	Tall = 56.0,
	// A fresh portal catches this much more for a moment, so that one can be opened under somebody; at an edge it takes the size that fits.
	Swells = [ 1.7, 1.35 ],
	SwellFor = 0.4,
	Settle = 0.25,
	// Corridors are exactly as high as a portal, so its edge may sink in this far.
	Slack = 3.0,
	Reach = 8192.0,
	FireDelay = 0.25,
	HeldDelay = 0.5,
	// A portal moves this far at most to fit where it was shot.
	Bump = 88.0,
	Tries = 20,
	LeastUp = 300.0,
	LeastUpThing = 225.0,
	LeastOut = 80.0,
	Most = 1000.0,
	Again = 0.1,
	// A player's own game runs ahead by their lag, so they are sent through that much before the wall, or they would see themselves stop at it.
	// Scripts cannot read a ping: it is the time that a new view takes to come back, at each spawn and each way through.
	LagGuess = 0.06,
	LeadMost = 0.15,
	// Their keys and view are still those of the way in for that long as well, and would pull them back.
	SteerMost = 0.4,
	// Someone who is a little too high or low for the hole is still let in.
	Give = 12.0,
	// Who stands in front of an exit is pushed out of the way.
	Shove = 260.0,
	// Two portals that face each other would pass a shot on for ever.
	Doors = 4,
	// Ledges and pipes stand out this far from a wall that holds a portal, and shots pass them.
	Bulge = 12.0,
	StepDown = 18.0,
	Steep = 0.7071,

	Model = "models/hyperdm/portal.mdl",
	Grow = 0.2,
	Look = [ { color = "40 140 255", beam = [ { look = "ray", color = "40 140 255", width = 8.0, amount = 230, life = 0.25, scroll = 30 }, { look = "plain", color = "40 140 255", width = 0.7, amount = 255, life = 0.18 } ] }, { color = "255 140 20", beam = [ { look = "ray", color = "255 140 20", width = 8.0, amount = 230, life = 0.25, scroll = 30 }, { look = "plain", color = "255 140 20", width = 0.7, amount = 255, life = 0.18 } ] } ],
	Things = [ "prop_physics", "npc_grenade_frag", "grenade_ar2", "rpg_missile", "crossbow_bolt", "prop_combine_ball" ],
	Sounds = { Blue = "weapons/portalgun/shoot_blue.wav", Orange = "weapons/portalgun/shoot_orange.wav", Bad = "weapons/portalgun/invalid.wav",
	           Open = "weapons/portalgun/open.wav", Close = "weapons/portalgun/close.wav", Enter = "weapons/portalgun/enter.wav" },

	// The game has one camera picture, so of all pairs one portal is seen through: Live is its entity.
	Every = [],
	Seen = { live = null, at = 0.0, portal = null, eye = null, near = false },
	WatchEvery = 0.1,
	// The picture is 256 dots wide, so the camera sees no wider than those who look need. The first is what the model is made for.
	Fovs = [ 110, 85, 65, 50, 38, 28 ],
	See = "hyperdm/portal_see",
	// The camera moves to where the eyes will come out as they get this near, so that the jump does not show.
	Near = 200.0,
	Links = [],
	Portals = [ null, null ],
	// Who opened these, by their number.
	By = 0,
	ShotAt = -1.0,
	// What the gun shot last, whose colour it glows in: 1 blue, 2 orange.
	Glow = 0,
	Glowing = false,
	Held = 0,
	Passed = {},
	Speeds = {},
	Steered = {},
	Lags = {},
	CheckEvery = 0.3,
	CheckAt = 0.0
}

function HyperPortal::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
	PrecacheModel(Model);
}

function HyperPortal::Trace(from, to, ignore = null) {
	local t = { start = from, end = to, mask = HyperMask.BRUSH, ignore = ignore };
	TraceLineEx(t);
	return t;
}

// Walls, floors and brushes that stand still.
function HyperPortal::Holds(t) {
	if (!t.hit || ("startsolid" in t && t.startsolid) || !("plane_normal" in t) || ("surface_flags" in t && (t.surface_flags & PORTAL_SKY)))
		return false;
	local ent = "enthit" in t ? t.enthit : null;
	return ent == null || ent.GetClassname() == "worldspawn" || ent.GetClassname().find("func_") == 0 && ent.GetAbsVelocity().Length() < 0.1;
}

// How far one edge of a portal is from fitting, 0 when it does.
function HyperPortal::Short(pos, n, edge) {
	local wall = Trace(pos + n, pos + edge + n);
	if (wall.hit && wall.fraction < 1.0)
		return (1.0 - wall.fraction) * edge.Length() + 0.5;
	local back = Trace(pos + edge + n * 3, pos + edge - n * 6);
	return Holds(back) && back.plane_normal.Dot(n) > 0.95 ? 0.0 : 6.0;
}

// Moves a portal off corners, ledges and other portals, or gives null where there is no room.
function HyperPortal::Fit(pos, n, up, others) {
	local left = ::HyperMatter.Cross(up, n);
	local at = pos;
	for (local i = 0; i < Tries; i++) {
		local most = 0.0;
		local push = null;
		for (local k = 0; k < 8; k++) {
			local edge = left * (cos(k * 0.785398) * (Wide - Slack)) + up * (sin(k * 0.785398) * (Tall - Slack));
			local short = Short(at, n, edge);
			if (short > most) {
				most = short;
				push = ::HyperMatter.Unit(edge) * -short;
			}
		}
		foreach (other in others) {
			if (push != null)
				break;
			if (other.n.Dot(n) <= 0.9 || fabs((at - other.pos).Dot(n)) >= 8.0)
				continue;
			local apart = at - other.pos;
			local a = apart.Dot(left);
			local b = apart.Dot(up);
			if (a * a / (4.0 * Wide * Wide) + b * b / (4.0 * Tall * Tall) < 1.0)
				push = fabs(a) / Wide >= fabs(b) / Tall ? left * (a < 0.0 ? -8.0 : 8.0) : up * (b < 0.0 ? -8.0 : 8.0);
		}
		if (push == null)
			return at;
		at += push;
		if ((at - pos).Length() > Bump)
			return null;
	}
	return null;
}

// Upright on walls; on floors and ceilings the top points away from the shooter.
function HyperPortal::Up(n, ahead) {
	local along = fabs(n.z) > Steep ? ahead : Vector(0, 0, 1);
	local up = along - n * along.Dot(n);
	if (up.Length() < 0.01)
		up = fabs(n.x) < 0.9 ? Vector(1, 0, 0) - n * n.x : Vector(0, 1, 0) - n * n.y;
	return ::HyperMatter.Unit(up);
}

function HyperPortal::Shut(i, loud = true) {
	local portal = Portals[i];
	if (portal == null)
		return;
	Portals[i] = null;
	if (loud && portal.ent.IsValid())
		EmitSoundEx({ sound_name = Sounds.Close, entity = portal.ent, channel = 0, volume = 0.7, sound_level = 75 });
	foreach (ent in [ portal.ent, portal.light ])
		if (ent.IsValid())
			EntFireByHandle(ent, "Kill", "", 0.0, null, null);
	Join();
	Paint();
}

// A portal with nowhere to go shows a closed middle.
function HyperPortal::Paint() {
	local open = Portals[0] != null && Portals[1] != null;
	foreach (i, portal in Portals)
		if (portal != null && portal.ent.IsValid())
			portal.ent.SetSkin(!open ? i + 2 : Seen.live == portal.ent ? i + 4 : i);
}

// The largest size that stays on its wall. A floor always gets the largest, to catch who stands there.
function HyperPortal::Swell(pos, n, up, left, others) {
	if (n.z > Steep)
		return Swells[0];
	foreach (size in Swells) {
		local fits = true;
		foreach (other in others)
			fits = fits && (other.n.Dot(n) <= 0.9 || (other.pos - pos).Length() > Tall * (size + 1.0));
		for (local k = 0; fits && k < 8; k++)
			fits = Short(pos, n, (left * (cos(k * 0.785398) * Wide) + up * (sin(k * 0.785398) * Tall)) * size) == 0.0;
		if (fits)
			return size;
	}
	return 1.0;
}

function HyperPortal::Size(portal) {
	local left = (portal.settled - Time()) / Settle;
	return left <= 0.0 ? 1.0 : left >= 1.0 ? portal.swell : 1.0 + (portal.swell - 1.0) * left;
}

function HyperPortal::Open(i, pos, n, up) {
	Shut(i, false);
	local left = ::HyperMatter.Cross(up, n);
	local ent = SpawnEntityFromTable("prop_dynamic_override", { origin = pos + n * 0.5, angles = ::HyperMatter.Angles(n, left, up), model = Model, solid = 0, disableshadows = 1 });
	NetProps.SetPropFloat(ent, "m_flModelScale", 0.1);
	local swell = Swell(pos, n, up, left, Others(i));
	ent.SetModelScale(swell, Grow);
	local light = SpawnEntityFromTable("light_dynamic", { origin = pos + n * 24, _light = Look[i].color + " 200", brightness = 1, distance = 160, spotlight_radius = 0, pitch = -90 });
	light.AcceptInput("TurnOn", "", null, null);
	Portals[i] = { ent = ent, light = light, pos = pos, n = n, up = up, left = left, swell = swell, settled = Time() + SwellFor + Settle, big = true };
	Join();
	EmitSoundEx({ sound_name = Sounds.Open, entity = ent, channel = 0, volume = 0.8, sound_level = 80 });
	Paint();
}

// Gives each portal a camera at the other one, off until it is the one seen through, and tells its window how it stands.
function HyperPortal::Join() {
	foreach (link in Links)
		if (link.IsValid())
			link.Kill();
	Links = [];
	// The new cameras start off, so the portal that is looked at has to be picked again.
	foreach (portal in Portals)
		if (portal != null && portal.ent == Seen.live) {
			Seen.live = null;
			Seen.at = 0.0;
		}
	if (Portals[0] == null || Portals[1] == null)
		return;
	foreach (i, portal in Portals) {
		local other = Portals[1 - i];
		local name = "hyperdm_portal_" + portal.ent.entindex();
		portal.exit <- other;
		portal.ent.KeyValueFromString("targetname", name);
		portal.camera <- SpawnEntityFromTable("point_camera", { targetname = name + "_eye", origin = other.pos + other.n * 2, angles = ::HyperMatter.Angles(other.n, other.left, other.up), FOV = Fovs[0] });
		portal.fov <- Fovs[0];
		portal.camera.AcceptInput("SetOff", "", null, null);
		Links.append(portal.camera);
		Links.append(SpawnEntityFromTable("info_camera_link", { target = name, PointCamera = name + "_eye" }));
		foreach (axis, v in { left = portal.left, up = portal.up, out = portal.n }) {
			local tell = SpawnEntityFromTable("material_modify_control", { materialName = See, materialVar = "$" + axis, origin = portal.pos });
			tell.AcceptInput("SetParent", "!activator", portal.ent, portal.ent);
			tell.AcceptInput("SetMaterialVar", format("[%f %f %f]", v.x, v.y, v.z), null, null);
			Links.append(tell);
		}
		portal.zoom <- SpawnEntityFromTable("material_modify_control", { materialName = See, materialVar = "$zoom", origin = portal.pos });
		portal.zoom.AcceptInput("SetParent", "!activator", portal.ent, portal.ent);
		portal.zoom.AcceptInput("SetMaterialVar", "1.000000", null, null);
		Links.append(portal.zoom);
	}
}

// Half the width, in tangents, that an eye needs of the picture to see all of the hole.
function HyperPortal::Need(portal, eye) {
	local to = eye - portal.pos;
	local out = to.Dot(portal.n);
	if (out < 1.0)
		return 0.0;
	local wide = fabs(to.Dot(portal.left)) + Wide;
	local tall = fabs(to.Dot(portal.up)) + Tall;
	return (wide > tall ? wide : tall) / out;
}

function HyperPortal::Narrow(portal) {
	local need = 0.0;
	foreach (p in ::HyperDM.Players()) {
		if (IsPlayerABot(p) || (p.EyePosition() - portal.pos).Length() > 2000.0)
			continue;
		local one = Need(portal, p.EyePosition());
		if (one > need)
			need = one;
	}
	local half = @(fov) tan(fov * 0.00872665);
	local pick = Fovs[0];
	foreach (fov in Fovs)
		if (half(fov) > need * (fov < portal.fov ? 1.35 : 1.15))
			pick = fov;
	if (pick == portal.fov)
		return;
	portal.fov = pick;
	NetProps.SetPropFloat(portal.camera, "m_FOV", pick.tofloat());
	portal.zoom.AcceptInput("SetMaterialVar", format("%f", half(Fovs[0]) / half(pick)), null, null);
}

// Picks the portal that a human looks at most directly, near ones first.
function HyperPortal::Watch(now) {
	if (now < Seen.at)
		return;
	Seen.at = now + WatchEvery;
	local best = null;
	local most = 0.0;
	foreach (p in ::HyperDM.Players()) {
		if (IsPlayerABot(p))
			continue;
		local eye = p.EyePosition();
		local ahead = p.EyeAngles().Forward();
		foreach (pair in Every) {
			if (pair.Portals[0] == null || pair.Portals[1] == null)
				continue;
			foreach (portal in pair.Portals) {
				local to = portal.pos - eye;
				local far = to.Norm();
				if (to.Dot(portal.n) > 0.0 || to.Dot(ahead) < 0.2 && far > 100.0)
					continue;
				local worth = (1.2 + to.Dot(ahead)) / (far + 200.0) * (portal.ent == Seen.live ? 1.3 : 1.0);
				if (worth > most) {
					most = worth;
					best = portal;
					Seen.eye = p;
				}
			}
		}
	}
	Seen.portal = best;
	if (best != null)
		Narrow(best);
	local ent = best == null ? null : best.ent;
	if (ent == Seen.live)
		return;
	Seen.live = ent;
	foreach (pair in Every) {
		foreach (portal in pair.Portals)
			if (portal != null && "camera" in portal && portal.camera.IsValid())
				portal.camera.AcceptInput(portal.ent == ent ? "SetOn" : "SetOff", "", null, null);
		pair.Paint();
	}
}

// The picture only depends on which way is looked, so the camera is free to stand where the eyes will come out: nothing jumps when they do.
function HyperPortal::Approach() {
	local a = Seen.portal;
	if (a == null || !("camera" in a) || !a.camera.IsValid() || Seen.eye == null || !Seen.eye.IsValid())
		return;
	local rel = Seen.eye.EyePosition() - a.pos;
	local out = rel.Dot(a.n);
	local share = out < 16.0 ? 1.0 : 1.0 - (out - 16.0) / Near;
	if (share <= 0.0 && !Seen.near)
		return;
	Seen.near = share > 0.0;
	share = Seen.near ? share : 0.0;
	local b = a.exit;
	a.camera.SetAbsOrigin(b.pos + b.n * (2.0 + 15.0 * share) + b.left * (Clamp(-rel.Dot(a.left), Wide - 6.0) * share) + b.up * (Clamp(rel.Dot(a.up), Tall - 6.0) * share));
}

// The trace that ends at a player in front of the wall, or null.
function HyperPortal::Struck(p, from, to) {
	local t = { start = from, end = to, mask = HyperMask.SHOT, ignore = p };
	TraceLineEx(t);
	return t.hit && "enthit" in t && t.enthit != null && t.enthit.IsPlayer() && ::HyperDM.Playing(t.enthit) ? t : null;
}

// Sends a player who was hit out of the other colour's portal, else out of the only one, else to one of their spawn points.
function HyperPortal::Throw(p, i, now) {
	local tall = p.GetBoundingMaxs().z;
	foreach (b in [ Portals[1 - i], Portals[i] ]) {
		local feet = b == null || !b.ent.IsValid() ? null : Exit(p, b, 0.0, 0.0, tall);
		if (feet == null)
			continue;
		NetProps.SetPropEntity(p, "m_hGroundEntity", null);
		// They leave as if they had fallen in: looking out of a wall.
		Land(p, feet, Speed(Vector(0, 0, 0), b, b, LeastUp), View(p.EyeAngles(), { n = Vector(0, 0, 1) }, b), now);
		return true;
	}
	local free = ::HyperSpawn.Points(p).filter(@(_, point) ::HyperSpawn.Free(p, point.GetOrigin()));
	if (free.len() == 0)
		return false;
	local point = free[RandomInt(0, free.len() - 1)];
	Land(p, point.GetOrigin(), Vector(0, 0, 0), point.GetAbsAngles(), now);
	return true;
}

function HyperPortal::Fire(p, i) {
	local eye = p.EyePosition();
	local ahead = p.EyeAngles().Forward();
	local t = Trace(eye, eye + ahead * Reach, p);
	local struck = Struck(p, eye, t.pos);
	if (struck != null)
		t = struck;
	By = p.entindex();
	::HyperTau.Beam(::HyperGrav.Muzzle(p), t.pos, Look[i].beam);
	::HyperFx.Flash(t.pos - ahead * 8, Look[i].color, 2, 140, 0.15);
	::HyperTau.Animate(p, "fire");
	Glow = i + 1;
	::HyperTau.Play(p, i == 0 ? Sounds.Blue : Sounds.Orange);
	if (struck != null) {
		if (!Throw(struck.enthit, i, Time()))
			EmitSoundOnClient(Sounds.Bad, p);
		return;
	}
	local spot = null;
	if (Holds(t)) {
		local up = Up(t.plane_normal, ahead);
		spot = Fit(t.pos, t.plane_normal, up, Others(i));
		if (spot != null)
			Open(i, spot, ::HyperMatter.Unit(t.plane_normal), up);
	}
	if (spot == null)
		EmitSoundOnClient(Sounds.Bad, p);
}

// A vector as it comes out of the other side.
function HyperPortal::Turn(v, a, b) {
	return b.n * -v.Dot(a.n) + b.left * -v.Dot(a.left) + b.up * v.Dot(a.up);
}

function HyperPortal::Within(portal, rel, give = 0.0) {
	local size = Size(portal);
	local a = rel.Dot(portal.left) / Wide;
	local b = fabs(rel.Dot(portal.up)) - give;
	b = b < 0.0 ? 0.0 : b / Tall;
	return a * a + b * b < size * size;
}

// The portal that a shot reaches before what it hit, as the place it goes in and where and which way it comes out, or null.
function HyperPortal::Door(from, dir, t) {
	local best = null;
	local near = (t.pos - from).Length();
	foreach (pair in Every) {
		if (pair.Portals[0] == null || pair.Portals[1] == null)
			continue;
		foreach (i, a in pair.Portals) {
			local into = -dir.Dot(a.n);
			if (into < 0.01)
				continue;
			local far = (from - a.pos).Dot(a.n) / into;
			local rel = from + dir * far - a.pos;
			local clear = into > 0.3 ? Bulge / into : Bulge / 0.3;
			if (far < 0.0 || far - clear > near || !Within(a, rel))
				continue;
			local b = pair.Portals[1 - i];
			local way = Turn(dir, a, b);
			near = far - clear;
			best = { at = a.pos + rel, out = b.pos + Turn(rel, a, b) + way * clear, dir = way };
		}
	}
	return best;
}

// Follows a shot through portals to what it hits in the end; doors holds the way it took.
function HyperPortal::Follow(from, dir, reach, ignore) {
	local doors = [];
	while (true) {
		local t = { start = from, end = from + dir * reach, mask = HyperMask.SHOT, ignore = ignore };
		TraceLineEx(t);
		local door = doors.len() < Doors ? Door(from, dir, t) : null;
		if (door == null)
			return { t = t, from = from, dir = dir, doors = doors };
		doors.append(door);
		reach -= (door.at - from).Length();
		from = door.out;
		dir = door.dir;
	}
}

function HyperPortal::Clamp(value, limit) {
	if (limit < 0.0)
		return 0.0;
	return value > limit ? limit : value < -limit ? -limit : value;
}

function HyperPortal::Speed(v, a, b, least) {
	local out = Turn(v, a, b);
	if (b.n.z > Steep) {
		if (out.z < least)
			out.z = least;
	}
	else if (out.Dot(b.n) < LeastOut)
		out += b.n * (LeastOut - out.Dot(b.n));
	return out.Length() > Most ? out * (Most / out.Length()) : out;
}

// What stands where a player would come out: null for nothing, true for a wall. Things to pick up are in nobody's way.
function HyperPortal::Blocker(p, feet, tall) {
	local t = { start = feet, end = feet, hullmin = Vector(-16, -16, 0), hullmax = Vector(16, 16, tall), mask = PORTAL_PLAYER_MASK, ignore = p };
	TraceHull(t);
	if (!("startsolid" in t && t.startsolid))
		return null;
	local ent = "enthit" in t ? t.enthit : null;
	local cls = ent == null ? "worldspawn" : ent.GetClassname();
	if (cls == "worldspawn" || cls.find("func_") == 0)
		return true;
	if (cls.find("item_") != 0 && cls.find("weapon_") != 0)
		return ent;
	t = { start = feet, end = feet, hullmin = Vector(-16, -16, 0), hullmax = Vector(16, 16, tall), mask = HyperMask.BRUSH, ignore = p };
	TraceHull(t);
	return "startsolid" in t && t.startsolid ? true : null;
}

// Pushes a player or a loose thing away from an exit.
function HyperPortal::Budge(ent, b) {
	if (ent == null || ent == true)
		return;
	if (ent.IsPlayer())
		ent.SetAbsVelocity(ent.GetAbsVelocity() + b.n * (Shove - ent.GetAbsVelocity().Dot(b.n)));
	else if (ent.GetMoveType() == 6 && ::HyperMatter.BlockOf(ent) == null)
		ent.SetPhysVelocity(b.n * Shove + Vector(0, 0, 60));
}

// The floor a step below, or null: who walks in walks out, without a drop that costs speed.
function HyperPortal::Floor(p, feet, tall) {
	local t = { start = feet, end = feet - Vector(0, 0, StepDown), hullmin = Vector(-16, -16, 0), hullmax = Vector(16, 16, tall), mask = PORTAL_PLAYER_MASK, ignore = p };
	TraceHull(t);
	return t.hit ? t.pos + Vector(0, 0, 0.03) : null;
}

// Where a player walks to, from their keys.
function HyperPortal::Wish(p) {
	local keys = NetProps.GetPropInt(p, "m_nButtons");
	local a = QAngle(0, p.EyeAngles().y, 0);
	local wish = Vector(0, 0, 0);
	if (keys & HyperKey.FORWARD) wish += a.Forward();
	if (keys & HyperKey.BACK) wish -= a.Forward();
	// The game's Left() points right.
	if (keys & HyperKey.MOVELEFT) wish -= a.Left();
	if (keys & HyperKey.MOVERIGHT) wish += a.Left();
	return wish;
}

// Out of a floor the view stays as it was. A fall that ends at a wall looks where it did through the hole, unless that is at the ceiling or the ground.
function HyperPortal::View(eyes, a, b) {
	if (fabs(b.n.z) > Steep)
		return QAngle(eyes.x, eyes.y, 0);
	if (fabs(a.n.z) <= Steep) {
		local way = Turn(QAngle(0, eyes.y, 0).Forward(), a, b);
		return QAngle(eyes.x, atan2(way.y, way.x) * 57.29578, 0);
	}
	local way = "left" in a ? Turn(eyes.Forward(), a, b) : b.n;
	if (way.Dot(b.n) < 0.7)
		way = b.n;
	return QAngle(asin(-way.z) * 57.29578, atan2(way.y, way.x) * 57.29578, 0);
}

function HyperPortal::Extent(axis, tall) {
	return 16.0 * (fabs(axis.x) + fabs(axis.y)) + tall * 0.5 * fabs(axis.z);
}

// Where the feet go of a player who comes out of a portal, or null when there is no room, after a push to who is in the way.
function HyperPortal::Exit(p, b, side, rise, tall) {
	local crowd = null;
	foreach (try_ in [ [ side, rise, 1.0 ], [ side, rise, 8.0 ], [ 0.0, 0.0, 1.0 ], [ 0.0, 0.0, 12.0 ], [ side * 0.5, rise, 20.0 ] ]) {
		local spot = b.pos + b.left * try_[0] + b.up * try_[1] + b.n * (Extent(b.n, tall) + try_[2]) - Vector(0, 0, tall * 0.5);
		local ent = Blocker(p, spot, tall);
		if (ent == null)
			return spot;
		if (ent != true)
			crowd = ent;
	}
	Budge(crowd, b);
	return null;
}

function HyperPortal::Land(p, feet, out, view, now) {
	local id = p.entindex();
	local was = p.EyeAngles();
	// Anything less than a teleport is drawn as a slide from one portal to the other, and leaves the player's physics behind.
	p.Teleport(true, feet, false, QAngle(), true, out);
	p.SnapEyeAngles(view);
	Speeds[id] <- out;
	Passed[id] <- now + Again;
	Steer(p, was, view, now);
	EmitSoundOn(Sounds.Enter, p);
}

function HyperPortal::Apart(a, b) {
	return a.Forward().Dot(b.Forward());
}

function HyperPortal::Lag(p) {
	if (IsPlayerABot(p))
		return 0.0;
	return p.entindex() in Lags ? Lags[p.entindex()] : LagGuess;
}

// Until the first keys that know of the new view arrive, a player keeps going as they came out.
function HyperPortal::Steer(p, was, view, now) {
	if (IsPlayerABot(p) || Apart(was, view) > 0.985)
		return;
	p.SetMoveType(NetProps.GetPropEntity(p, "m_hGroundEntity") == null ? PORTAL_TOSS : PORTAL_FLY, 0);
	p.AddFlag(PORTAL_AT_CONTROLS);
	Steered[p.entindex()] <- { p = p, was = was, view = view, at = now, old = false, hold = true };
}

function HyperPortal::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && !IsPlayerABot(p) && ::HyperDM.Playing(p))
		Steered[p.entindex()] <- { p = p, was = null, view = p.EyeAngles(), at = Time(), old = false, hold = false };
}

// The game first says it has the new view, then hears the old one from the player until the new one has gone there and back.
function HyperPortal::Unsteer(now) {
	foreach (id, one in clone Steered) {
		local p = one.p;
		if (p.IsValid() && ::HyperDM.Playing(p) && now < one.at + SteerMost) {
			local eyes = p.EyeAngles();
			if (one.was == null && Apart(eyes, one.view) < 0.985)
				one.was = eyes;
			if (one.was == null)
				continue;
			if (Apart(eyes, one.was) > Apart(eyes, one.view)) {
				one.old = true;
				continue;
			}
			if (!one.old && now < one.at + Lag(p) + 0.05)
				continue;
			if (one.old)
				Lags[id] <- (id in Lags ? Lags[id] : now - one.at) * 0.5 + (now - one.at) * 0.5;
		}
		delete Steered[id];
		if (!one.hold || !p.IsValid())
			continue;
		p.RemoveFlag(PORTAL_AT_CONTROLS);
		if (p.GetMoveType() == PORTAL_FLY || p.GetMoveType() == PORTAL_TOSS)
			p.SetMoveType(PORTAL_WALK, 0);
	}
}

// How a player goes into a portal right now, or null when they do not.
function HyperPortal::Entry(p, a) {
	local tall = p.GetBoundingMaxs().z;
	local rel = p.GetOrigin() + Vector(0, 0, tall * 0.5) - a.pos;
	local out = rel.Dot(a.n);
	local gap = out - Extent(a.n, tall);
	if (gap > 120.0 || out < -4.0)
		return null;
	// The wall has already stopped them by the time they touch it, so the tick before counts too.
	local v = p.GetAbsVelocity();
	local id = p.entindex();
	if (id in Speeds && Speeds[id].Dot(a.n) < v.Dot(a.n))
		v = Speeds[id];
	local into = -v.Dot(a.n);
	if (into < 10.0 && (a.n.z > Steep ? into < -50.0 : Wish(p).Dot(a.n) > -0.5))
		return null;
	local lead = Lag(p) > LeadMost ? LeadMost : Lag(p);
	if (gap > 2.0) {
		if (into <= 0.0 || gap > 2.0 + into * (0.03 + lead))
			return null;
		// Where they will be when they get there.
		rel += v * (gap / into);
	}
	// Someone who runs along the floor is over the hole by then.
	else if (a.n.z > Steep)
		rel += (v + a.n * into) * lead;
	return Within(a, rel, fabs(a.n.z) > Steep ? 0.0 : Give) ? { rel = rel, v = v, tall = tall } : null;
}

function HyperPortal::Out(p, way, a, b) {
	return Exit(p, b, Clamp(-way.rel.Dot(a.left), Wide - Extent(b.left, way.tall)), Clamp(way.rel.Dot(a.up), Tall - Extent(b.up, way.tall)), way.tall);
}

function HyperPortal::Send(p, way, a, b, feet, now) {
	local speed = Speed(way.v, a, b, LeastUp);
	local floor = fabs(b.n.z) < 0.1 && NetProps.GetPropEntity(p, "m_hGroundEntity") != null ? Floor(p, feet, way.tall) : null;
	if (floor != null)
		feet = floor;
	else
		NetProps.SetPropEntity(p, "m_hGroundEntity", null);
	local held = Burden(p);
	local arm = held == null ? 0.0 : (held.GetCenter() - p.EyePosition()).Length();
	Land(p, feet, speed, View(p.EyeAngles(), a, b), now);
	if (held != null)
		Bring(p, held, arm);
	// Whoever queues for the way back makes room.
	Budge(Blocker(p, feet + b.n * 24.0, way.tall), b);
}

function HyperPortal::Through(p, a, b, now) {
	local way = Entry(p, a);
	if (way == null)
		return false;
	local feet = Out(p, way, a, b);
	if (feet == null)
		return Swap(p, way, a, b, now);
	Send(p, way, a, b, feet, now);
	return true;
}

// Two who go in from both sides at once stand in each other's exit, so they trade places.
function HyperPortal::Swap(p, way, a, b, now) {
	foreach (q in ::HyperDM.Players()) {
		if (q == p || !::HyperDM.Playing(q) || (q.GetOrigin() - b.pos).Length() > 120.0)
			continue;
		local back = Entry(q, b);
		if (back == null || back.tall != way.tall)
			continue;
		// The very place of the other one is sure to be free.
		local here = p.GetOrigin();
		Send(p, way, a, b, q.GetOrigin(), now);
		Send(q, back, b, a, here, now);
		return true;
	}
	return false;
}

// What a player holds with the gravity gun, or null.
function HyperPortal::Burden(p) {
	local gun = NetProps.GetPropEntity(p, "m_hActiveWeapon");
	return gun == null || gun.GetClassname() != ::HyperGrav.Weapon ? null : NetProps.GetPropEntity(gun, "m_hAttachedObject");
}

// It comes along, in front of the eyes as before.
function HyperPortal::Bring(p, held, arm) {
	local eye = p.EyePosition();
	local to = eye + p.EyeAngles().Forward() * arm;
	local t = Trace(eye, to, p);
	held.Teleport(true, t.pos + held.GetOrigin() - held.GetCenter(), false, QAngle(), true, p.GetAbsVelocity());
}

function HyperPortal::Moves(ent) {
	local cls = ent.GetClassname();
	foreach (thing in Things)
		if (cls.find(thing) == 0)
			return ent.GetMoveParent() == null && ::HyperMatter.BlockOf(ent) == null;
	return false;
}

function HyperPortal::IsHeld(ent) {
	foreach (p in ::HyperDM.Players())
		if (Burden(p) == ent)
			return true;
	return false;
}

function HyperPortal::Free(ent, spot, size) {
	local half = size < 8.0 ? size : 8.0;
	local t = { start = spot, end = spot, hullmin = Vector(-half, -half, -half), hullmax = Vector(half, half, half), mask = HyperMask.SHOT, ignore = ent };
	TraceHull(t);
	return !("startsolid" in t && t.startsolid);
}

function HyperPortal::Carried(ent, a, b, now) {
	local solid = ent.GetMoveType() == 6;
	local body = ::HyperCorpse.Entry(ent);
	if (body != null && body.held || solid && IsHeld(ent))
		return;
	// Between two floors a dead body would never come to rest.
	if (body != null && body.ragdoll != null && a.n.z > Steep && b.n.z > Steep)
		return;
	local v = solid ? ent.GetPhysVelocity() : ent.GetAbsVelocity();
	local rel = ent.GetCenter() - a.pos;
	local into = -v.Dot(a.n);
	local size = (ent.GetBoundingMaxs() - ent.GetBoundingMins()).Length() * 0.5;
	local far = rel.Dot(a.n);
	if (into < (a.n.z > Steep ? -50.0 : 10.0) || far > size + 2.0 + (into > 0.0 ? into * 0.025 : 0.0) || far < -8.0)
		return;
	// Quick things are met well before the wall, and may still be beside the hole then.
	if (far > size && into > 10.0)
		rel += v * ((far - size) / into);
	if (!Within(a, rel))
		return;
	local quick = v.Length() > Most;
	local out = quick ? Turn(v, a, b) : Speed(v, a, b, a.n.z > Steep ? LeastUpThing : LeastOut);
	local spot = b.pos + b.left * (-rel.Dot(a.left) * 0.5) + b.up * (rel.Dot(a.up) * 0.5) + ent.GetOrigin() - ent.GetCenter();
	foreach (gap in [ 4.0, 12.0, 20.0 ])
		if (Free(ent, spot + b.n * (size + gap), size) || gap == 20.0) {
			spot += b.n * (size + gap);
			break;
		}
	Passed[ent.entindex()] <- now + Again;
	ent.Teleport(true, spot, false, QAngle(), true, out);
	if (!solid)
		ent.SetForwardVector(::HyperMatter.Unit(out));
	if (ent in ::HyperBalance.Rockets)
		::HyperBalance.Rockets[ent] = ::HyperMatter.Unit(out);
	// A sudden turn counts as an impact for a thrown body.
	if (body != null && "velocity" in body)
		body.velocity = out;
	// The body on the floor is each player's own, so the other side gets a new one.
	if (body != null && body.ragdoll != null)
		::HyperCorpse.Lay(body);
}

function HyperPortal::Fresh(ent, now) {
	local id = ent.entindex();
	if (!(id in Passed))
		return true;
	if (now < Passed[id])
		return false;
	delete Passed[id];
	return true;
}

// Every open portal but the one about to move.
function HyperPortal::Others(i) {
	local list = [];
	foreach (pair in ::HyperPortal.Every)
		foreach (k, portal in pair.Portals)
			if (portal != null && portal != Portals[i])
				list.append(portal);
	return list;
}

function HyperPortal::Tick(now) {
	local check = now >= CheckAt;
	if (check)
		CheckAt = now + CheckEvery;
	foreach (i, portal in Portals)
		if (portal != null && !portal.ent.IsValid())
			Shut(i, false);
		// The glass it was on broke, or the door opened.
		else if (portal != null && check && !Holds(Trace(portal.pos + portal.n * 3, portal.pos - portal.n * 6)))
			Shut(i);
		else if (portal != null && portal.big && now >= portal.settled - Settle) {
			portal.big = false;
			portal.ent.SetModelScale(1.0, Settle);
		}
	if (this == ::HyperPortal) {
		Unsteer(now);
		Watch(now);
		Approach();
	}
	if (Portals[0] == null || Portals[1] == null) {
		Speeds.clear();
		return;
	}
	foreach (p in ::HyperDM.Players()) {
		if (!::HyperDM.Playing(p) || p.entindex() in Steered && Steered[p.entindex()].hold)
			continue;
		Speeds[p.entindex()] <- Fresh(p, now) && (Through(p, Portals[0], Portals[1], now) || Through(p, Portals[1], Portals[0], now))
			? Speeds[p.entindex()] : p.GetAbsVelocity();
	}
	foreach (i, a in Portals) {
		local near = [];
		local ent = null;
		while ((ent = Entities.FindInSphere(ent, a.pos, 74.0 + Tall * Size(a))) != null)
			if (Moves(ent) && Fresh(ent, now))
				near.append(ent);
		foreach (thing in near)
			Carried(thing, a, Portals[1 - i], now);
	}
}

function HyperPortal::Close() {
	Shut(0);
	Shut(1);
}

// Portals outlive their owner's death, but not their leaving.
function HyperPortal::OnGameEvent_player_disconnect(params) {
	local p = GetPlayerFromUserID(params.userid);
	if (p == null)
		return;
	if (p.entindex() in Lags)
		delete Lags[p.entindex()];
	foreach (pair in Every)
		if (pair.By == p.entindex()) {
			pair.By = 0;
			pair.Close();
		}
}

function HyperPortal::Take(p) {
	Held = 0;
}

function HyperPortal::Tint(p, skin) {
	local view = p == null || !p.IsValid() ? null : NetProps.GetPropEntityArray(p, "m_hViewModel", 0);
	if (view != null && NetProps.GetPropInt(view, "m_nSkin") != skin)
		NetProps.SetPropInt(view, "m_nSkin", skin);
}

function HyperPortal::Hush(p) {
	Held = 0;
	if (Glowing)
		Tint(p, 0);
	Glowing = false;
}

function HyperPortal::Carry(p, now, inhand, keys) {
	keys = inhand ? keys & (HyperKey.ATTACK | HyperKey.ATTACK2 | HyperKey.RELOAD) : 0;
	local pressed = keys & ~Held;
	Held = keys;
	if (inhand || Glowing)
		Tint(p, inhand ? Glow : 0);
	Glowing = inhand;
	if (pressed & HyperKey.RELOAD)
		Close();
	else if ((keys & (HyperKey.ATTACK | HyperKey.ATTACK2)) && now - ShotAt >= (pressed ? FireDelay : HeldDelay)) {
		ShotAt = now;
		Fire(p, keys & HyperKey.ATTACK ? 0 : 1);
	}
	return 100.0;
}

::HyperPortal.Every.append(::HyperPortal);
::HyperDM.Register(HyperPortal);
