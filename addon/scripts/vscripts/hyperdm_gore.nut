const PROP_DEBRIS = 4;

::HyperGore <- {
	Id = "gore",
	Blood = "hyperdm_blood_impact_red_01",
	BigHit = 40,

	Splats = 8,
	SprayFrom = 8,
	SprayReach = 220.0,
	SprayEvery = 0.08,
	KillSprays = 5,

	Pools = 3,
	PoolSteps = [ 1.0, 2.2, 3.8 ],
	PoolReach = 200.0,

	Overkill = -30,
	Explosive = [ "grenade_frag", "frag", "smg1_grenade", "grenade_ar2", "rpg_missile", "rpg", "slam", "env_explosion" ],
	Dissolves = [ "combine_ball", "prop_combine_ball" ],
	Gibs = [ "models/gibs/hgibs.mdl", "models/gibs/hgibs_spine.mdl", "models/gibs/hgibs_rib.mdl", "models/gibs/hgibs_rib.mdl",
	         "models/gibs/hgibs_scapula.mdl", "models/gibsplat2/gibs/brain.mdl", "models/gibsplat2/gibs/heart.mdl" ],
	GibTint = "225 125 110",
	GibLife = 14.0,
	GibSpeed = 320.0,
	GibMarks = [ 0.5, 1.1, 1.9 ],
	MaxGibs = 35,

	DripUnder = 40,
	DripEvery = 0.35,
	DripStep = 40.0,

	Flying = [],
	Last = {},
	Drips = {},
	DripAt = 0.0
}

function HyperGore::Precache() {
	foreach (path in Gibs)
		PrecacheModel(path);
}

function HyperGore::Decal(origin, texture, delay = 0.0) {
	local decal = SpawnEntityFromTable("infodecal", { targetname = "hyperdm_blood", origin = origin, texture = "hyperdm/" + texture });
	EntFireByHandle(decal, "Activate", "", delay, null, null);
}

function HyperGore::Splat(from, dir, reach, size) {
	local t = { start = from, end = from + dir * reach, mask = HyperMask.BRUSH };
	TraceLineEx(t);
	if (t.hit)
		Decal(t.pos, "splat" + RandomInt(1, Splats) + "_" + size);
	return t.hit;
}

function HyperGore::Scatter(dir, spread) {
	local out = dir + Vector(RandomFloat(-spread, spread), RandomFloat(-spread, spread), RandomFloat(-spread, spread));
	out.Norm();
	return out;
}

function HyperGore::Burst(origin, dir) {
	DispatchParticleEffect(Blood, origin, Vector(-asin(dir.z) * 57.29578, atan2(dir.y, dir.x) * 57.29578, 0));
}

function HyperGore::OnGameEvent_player_hurt(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	local damage = ::HyperDM.Hurt(params);
	local attacker = ("attacker" in params) ? ::HyperDM.FromUserid(params.attacker) : null;
	local spot = p.GetCenter() + Vector(0, 0, 12);
	local dir = spot - (attacker == null ? p.GetOrigin() : attacker.EyePosition());
	if (dir.Norm() < 1.0)
		dir = Vector(0, 0, 1);
	local id = p.entindex();
	local before = (id in Last) ? Last[id].at : -1.0;
	// The event stops at zero; the entity still holds how far below it the hit went.
	Last[id] <- { dir = dir, health = p.GetHealth(), at = before };
	Burst(spot + dir * 6, dir);
	if (damage >= BigHit || params.health <= 0)
		Burst(spot + dir * 14 + Vector(0, 0, 10), dir);
	if (damage < SprayFrom || Time() - before < SprayEvery)
		return;
	Last[id].at = Time();
	Splat(spot, Scatter(dir, 0.15), SprayReach, damage >= BigHit ? "m" : "s");
	Splat(spot, Vector(dir.x * 0.6, dir.y * 0.6, -1.0), SprayReach, "s");
}

function HyperGore::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	local id = p.entindex();
	local hit = (id in Last) ? delete Last[id] : { dir = Vector(0, 0, 1), health = 0 };
	if (id in Drips)
		delete Drips[id];
	if (::HyperStatue.Make(p))
		return;
	local weapon = ("weapon" in params) ? params.weapon : "";
	// A real ball, not a gun that goes by its icon.
	if (Dissolves.find(weapon) != null && ::HyperDM.BlamedAt != Time())
		return;
	local spot = p.GetCenter() + Vector(0, 0, 12);
	Splat(spot, hit.dir, SprayReach * 1.5, "l");
	if (::HyperGluon.Burst(p) || hit.health <= Overkill && Explosive.find(weapon) != null)
		Gib(p, spot, hit.dir);
	else
		::HyperCorpse.Make(p);
	Pool(p.GetOrigin());
}

function HyperGore::Gib(p, spot, dir) {
	local body = NetProps.GetPropEntity(p, "m_hRagdoll");
	if (body != null)
		body.Kill();
	for (local i = 0; i < KillSprays; i++) {
		local way = Scatter(dir, 1.0);
		Burst(spot + way * 10, way);
		Splat(spot, way, SprayReach, i == 0 ? "l" : "m");
	}
	Splat(spot, Vector(0, 0, -1), SprayReach, "l");
	foreach (model in Gibs)
		Throw(model, spot + Scatter(Vector(0, 0, 0.3), 1.0) * 10, p.GetAbsVelocity() * 0.5 + Scatter(dir + Vector(0, 0, 0.8), 0.8) * RandomFloat(0.5, 1.0) * GibSpeed);
}

function HyperGore::Throw(model, origin, velocity) {
	while (Flying.len() >= MaxGibs) {
		local old = Flying.remove(0);
		if (old.ent.IsValid())
			old.ent.Kill();
	}
	local gib = SpawnEntityFromTable("prop_physics_override", { targetname = "hyperdm_gib", model = model, origin = origin, rendercolor = GibTint, spawnflags = PROP_DEBRIS,
	                                                           angles = QAngle(RandomInt(0, 359), RandomInt(0, 359), RandomInt(0, 359)) });
	if (gib == null)
		return;
	gib.ApplyAbsVelocityImpulse(velocity);
	EntFireByHandle(gib, "Kill", "", GibLife, null, null);
	Flying.append({ ent = gib, at = Time(), marks = 0 });
}

function HyperGore::Pool(origin) {
	local t = { start = origin + Vector(0, 0, 24), end = origin - Vector(0, 0, PoolReach), mask = HyperMask.BRUSH };
	TraceLineEx(t);
	if (!t.hit)
		return;
	local kind = RandomInt(1, Pools);
	foreach (i, delay in PoolSteps)
		Decal(t.pos, "pool" + kind + "_" + (i + 1), delay);
}

function HyperGore::Mark(now) {
	for (local i = Flying.len() - 1; i >= 0; i--) {
		local gib = Flying[i];
		if (!gib.ent.IsValid()) {
			Flying.remove(i);
			continue;
		}
		if (gib.marks >= GibMarks.len() || now < gib.at + GibMarks[gib.marks])
			continue;
		gib.marks++;
		Splat(gib.ent.GetOrigin() + Vector(0, 0, 4), Vector(0, 0, -1), 60.0, "s");
	}
}

function HyperGore::Drip() {
	foreach (p in ::HyperDM.Players()) {
		local id = p.entindex();
		if (!::HyperDM.Playing(p) || p.GetHealth() > DripUnder) {
			if (id in Drips)
				delete Drips[id];
			continue;
		}
		local at = p.GetOrigin();
		if (id in Drips && (at - Drips[id]).Length() < DripStep)
			continue;
		Drips[id] <- at;
		Splat(at + Vector(0, 0, 8), Vector(0, 0, -1), 60.0, "s");
	}
}

function HyperGore::Tick(now) {
	Mark(now);
	if (now < DripAt)
		return;
	DripAt = now + DripEvery;
	Drip();
}

::HyperDM.Register(HyperGore);
