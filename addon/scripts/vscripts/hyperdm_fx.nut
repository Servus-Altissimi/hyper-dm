const FX_SHADEIN = 64;

::HyperFx <- {
	Id = "fx",
	ScanEvery = 0.03,
	Projectiles = {
		npc_grenade_frag = { trail = [ "hl2mmod_weapons_grenade_trailandblipglow" ], light = "255 60 40", bright = 2, radius = 160, blast = "hl2mmod_explosion_grenade" },
		grenade_ar2 = { trail = [ "hl2mmod_weapon_smg_grenadetrail_trail" ], light = "255 190 90", bright = 2, radius = 180, blast = "hl2mmod_explosion_grenade" },
		rpg_missile = { trail = [ "hl2mmod_weapon_rpg_smoketrail_fire", "hl2mmod_weapon_rpg_smoketrail_sparks", "hl2mmod_weapon_smg_grenadetrail_trail" ], light = "255 190 110", bright = 2, radius = 300, blast = "hl2mmod_explosion_rpg" },
		prop_combine_ball = { trail = [ "hl2mmod_ar2_energyshpere_trail_world" ], light = "150 200 255", bright = 3, radius = 350, blast = "hl2mmod_prop_combineballexplosion" },
		crossbow_bolt = { trail = [ "hl2mmod_weapon_crossbow_bolttrail" ], light = "255 150 50", bright = 2, radius = 200, blast = null }
	},
	BlastLight = "255 170 90",
	BlastBright = 3,
	BlastRadius = 480,
	BlastLife = 0.18,

	Muzzles = {
		weapon_pistol = { effect = "hl2mmod_muzzleflash_npc_pistol", light = "255 190 110", radius = 220 },
		weapon_357 = { effect = "hl2mmod_muzzleflash_npc_shotgun", light = "255 190 110", radius = 300 },
		weapon_smg1 = { effect = "hl2mmod_muzzleflash_npc_smg1", light = "255 190 110", radius = 240 },
		basehlcombatweapon = { effect = "hl2mmod_muzzleflash_npc_smg1", light = "255 190 110", radius = 260 },
		weapon_shotgun = { effect = "hl2mmod_muzzleflash_npc_shotgun", light = "255 180 100", radius = 320 },
		weapon_ar2 = { effect = "hl2mmod_muzzleflash_npc_ar2", light = "255 215 120", radius = 260 }
	},
	MuzzleLife = 0.06,
	// From tools/flares.py. Shotgun pellets land where the server cannot tell.
	Smoke = "hyperdm_shot_smoke",
	Spark = "hyperdm_shot_hit",
	Scattered = "weapon_shotgun",
	Reach = 8192.0,
	// The last two come from tools/rays.py.
	Rays = { plain = "sprites/laserbeam.vmt", ray = "sprites/hyperdm_beam_ray.vmt", coil = "sprites/hyperdm_beam_coil.vmt" },
	Narrow = 0.5,
	FadeIn = 24.0,

	MaxLights = 12,

	Tracked = {},
	Clips = {},
	Lights = [],
	ScanAt = 0.0
}

function HyperFx::Precache() {
	foreach (path in Rays)
		PrecacheModel(path);
}

function HyperFx::Glow(origin, color, bright, radius, parent = null) {
	local light = SpawnEntityFromTable("light_dynamic", { origin = origin, _light = color + " 255", brightness = bright, distance = radius,
	                                                       _inner_cone = 0, _cone = 0, pitch = 0, style = 0, spawnflags = 0 });
	light.AcceptInput("TurnOn", "", null, null);
	if (parent != null)
		light.AcceptInput("SetParent", "!activator", parent, parent);
	return light;
}

function HyperFx::Flash(origin, color, bright, radius, life) {
	local now = Time();
	for (local i = Lights.len() - 1; i >= 0; i--)
		if (now >= Lights[i])
			Lights.remove(i);
	if (Lights.len() >= MaxLights)
		return;
	local light = Glow(origin, color, bright, radius);
	Lights.append(now + life);
	// A client now and then keeps the light of one that is only removed.
	EntFireByHandle(light, "TurnOff", "", life, null, null);
	EntFireByHandle(light, "Kill", "", life + 0.2, null, null);
}

function HyperFx::Trail(projectile, effect) {
	local trail = SpawnEntityFromTable("info_particle_system", { origin = projectile.GetOrigin(), effect_name = effect, start_active = 1 });
	trail.AcceptInput("SetParent", "!activator", projectile, projectile);
}

function HyperFx::Track() {
	foreach (cls, kind in Projectiles) {
		local e = null;
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			local id = e.entindex();
			if (id in Tracked && Tracked[id].ent == e) {
				Tracked[id].at = e.GetOrigin();
				continue;
			}
			Tracked[id] <- { ent = e, kind = kind, at = e.GetOrigin() };
			foreach (effect in kind.trail)
				Trail(e, effect);
			Glow(e.GetOrigin(), kind.light, kind.bright, kind.radius, e);
		}
	}
	foreach (id, t in clone Tracked) {
		if (t.ent.IsValid())
			continue;
		delete Tracked[id];
		if (t.kind.blast != null)
			Blast(t.kind.blast, t.at);
	}
}

function HyperFx::Blast(effect, origin) {
	DispatchParticleEffect(effect, origin, Vector(0, 0, 0));
	Flash(origin + Vector(0, 0, 16), BlastLight, BlastBright, BlastRadius, BlastLife);
}

function HyperFx::Shots() {
	foreach (p in ::HyperDM.Players()) {
		local id = p.entindex();
		local gun = ::HyperDM.Playing(p) ? NetProps.GetPropEntity(p, "m_hActiveWeapon") : null;
		local cls = gun == null ? "" : gun.GetClassname();
		if (!(cls in Muzzles) || ::HyperPrize.Is(gun)) {
			if (id in Clips)
				delete Clips[id];
			continue;
		}
		local clip = gun.Clip1();
		if (id in Clips && Clips[id].gun == gun && clip < Clips[id].clip)
			Fired(p, Muzzles[cls], cls);
		Clips[id] <- { gun = gun, clip = clip };
	}
}

function HyperFx::Fired(p, muzzle, cls) {
	Muzzle(p, muzzle);
	if (cls != Scattered)
		Strike(p);
	::HyperWet.Shot(p);
}

// One layer of a beam between two named entities. It starts thin and faint, as the gun is close to the eye.
function HyperFx::Ray(from, to, layer) {
	local beam = SpawnEntityFromTable("env_beam", { LightningStart = from, LightningEnd = to, texture = Rays[layer.look], rendercolor = layer.color, renderamt = layer.amount, BoltWidth = layer.width,
	                                                NoiseAmplitude = "noise" in layer ? layer.noise : 0, TextureScroll = "scroll" in layer ? layer.scroll : 0, life = 0, spawnflags = 1 });
	NetProps.SetPropFloat(beam, "m_fWidth", layer.width * Narrow);
	NetProps.SetPropFloat(beam, "m_fFadeLength", FadeIn);
	NetProps.SetPropInt(beam, "m_nBeamFlags", NetProps.GetPropInt(beam, "m_nBeamFlags") | FX_SHADEIN);
	beam.AcceptInput("TurnOn", "", null, null);
	return beam;
}

// Sends a particle effect off along a direction.
function HyperFx::Burst(effect, origin, dir) {
	DispatchParticleEffect(effect, origin, Vector(-asin(dir.z) * 57.29578, atan2(dir.y, dir.x) * 57.29578, 0));
}

function HyperFx::Strike(p) {
	local eye = p.EyePosition(), dir = p.EyeAngles().Forward();
	local t = { start = eye, end = eye + dir * Reach, mask = HyperMask.SHOT, ignore = p };
	TraceLineEx(t);
	if (t.hit && "enthit" in t && t.enthit != null && !t.enthit.IsPlayer())
		Burst(Spark, t.pos, t.plane_normal);
}

function HyperFx::Muzzle(p, muzzle) {
	local ang = p.EyeAngles();
	local spot = p.EyePosition() + ang.Forward() * 34 + ang.Left() * 5 - Vector(0, 0, 8);
	Flash(spot, muzzle.light, 2, muzzle.radius, MuzzleLife);
	Burst(Smoke, spot, ang.Forward());
	// A human's own gun already draws its flame from the viewmodel.
	if (IsPlayerABot(p))
		DispatchParticleEffect(muzzle.effect, spot, Vector(ang.x, ang.y, ang.z));
}

function HyperFx::Tick(now) {
	Shots();
	if (now < ScanAt)
		return;
	ScanAt = now + ScanEvery;
	Track();
}

::HyperDM.Register(HyperFx);
