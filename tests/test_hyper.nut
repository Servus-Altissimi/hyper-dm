dofile("mock.nut");
dofile("../addon/scripts/vscripts/hyperdm.nut");

local K = getconsttable().HyperKey;

::Resets <- [ function() {
	::HyperDM.Userids.clear();
	::HyperDM.Texts.clear();
	::HyperDM.Health.clear();
	::HyperDM.LastHurt = null;
	::HyperDM.LastTick = 0.0;
	::HyperSpawn.Pending.clear();
	::HyperSpawn.Guarded.clear();
	::HyperClarity.Seen.clear();
	::HyperClarity.Marked.clear();
	::HyperIce.State.clear();
	::HyperIce.Blocks.clear();
	::HyperIce.HudAt = 0.0;
	::HyperGrav.State.clear();
	::HyperGrav.Surge = false;
	::HyperMotion.Tracked.clear();
	::HyperMotion.Blasts.clear();
	::HyperDirector.Phase = "idle";
	::HyperDirector.Current = null;
	::HyperDirector.PhaseEnds = 0.0;
	::HyperDirector.Previous = null;
	::HyperDirector.Saved.clear();
	::HyperDirector.Pending.clear();
	::HyperDirector.Spawned.clear();
	::HyperBounty.Kills.clear();
	::HyperBounty.Leader = null;
	::HyperBounty.Marker = null;
	::HyperBounty.LeadAt = 0.0;
} ];

function Spawn(p) {
	Fire("player_spawn", { userid = p.userid });
}

function Tick(seconds = 0.015) {
	::T.now += seconds;
	::HyperDM.Tick();
}

function Wait(seconds) {
	for (local left = seconds; left > 0.0; left -= 0.1)
		Tick(left < 0.1 ? left : 0.1);
}

function Hold(p, cls) {
	local w = Ent(cls);
	w.owner = p;
	p.props.m_hActiveWeapon <- w;
	return w;
}

function Count(cls) {
	local n = 0;
	foreach (e in ::T.ents)
		if (e.valid && e.cls == cls)
			n++;
	return n;
}

function AimAt(pos, ent = null, normal = null) {
	::T.trace = function(t) {
		t.hit = true;
		t.pos = pos;
		t.enthit <- ent;
		t.plane_normal <- normal == null ? Vector(-1, 0, 0) : normal;
	};
}

function Blocks() {
	return ::HyperIce.Blocks.len();
}

Run({
	hyper_features_registered = function() {
		local ids = [];
		foreach (f in ::HyperDM.Features)
			ids.append(f.Id);
		foreach (id in [ "ice", "grav", "motion", "director", "bounty" ])
			Check("registered " + id, ids.find(id) != null);
	},

	ice_wall_builds_and_costs = function() {
		local p = MakePlayer(1);
		local gun = Hold(p, "weapon_stunstick");
		AimAt(Vector(300, 0, 40));
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("block placed", Blocks() == 1);
		Check("meter spent", ::HyperIce.StateOf(p).meter == ::HyperIce.MeterMax - ::HyperIce.Cost);
		Check("swing suppressed", gun.props.m_flNextPrimaryAttack > ::T.now);
		Tick(0.05);
		Check("build rate", Blocks() == 1);
		AimAt(Vector(300, 60, 40));
		Tick(0.1);
		Check("second block after the interval", Blocks() == 2);
		Check("beam on", ::HyperIce.StateOf(p).beam != null && ::HyperIce.StateOf(p).beam.inputs.top().input == "TurnOn");
	},

	ice_needs_the_gun = function() {
		local p = MakePlayer(1);
		Hold(p, "weapon_smg1");
		AimAt(Vector(300, 0, 40));
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("no ice without the gun", Blocks() == 0);
	},

	ice_no_overlap = function() {
		local p = MakePlayer(1);
		Hold(p, "weapon_stunstick");
		AimAt(Vector(300, 0, 40));
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Tick(0.2);
		Check("same spot not stacked", Blocks() == 1);
	},

	ice_meter_runs_dry_and_refills = function() {
		local p = MakePlayer(1);
		Hold(p, "weapon_stunstick");
		local s = ::HyperIce.StateOf(p);
		s.meter = ::HyperIce.Cost - 1;
		AimAt(Vector(300, 0, 40));
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("dry", Blocks() == 0);
		p.props.m_nButtons = 0;
		s.spentAt = ::T.now;
		Wait(::HyperIce.RefillDelay + 1.0);
		Check("refilled", s.meter > ::HyperIce.Cost);
	},

	ice_ramp_rises_with_view = function() {
		local p = MakePlayer(1);
		Hold(p, "weapon_stunstick");
		p.angles = QAngle(-20, 0, 0);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("ramp block", Blocks() == 1);
		local block = null;
		foreach (id, b in ::HyperIce.Blocks)
			block = b.ent;
		Check("ahead of the feet", block.origin.x > 0.0);
		Check("raised by the pitch", block.origin.z > -::HyperIce.SlabDrop);
		Check("laid flat", block.kv.angles.x == ::HyperIce.SlabPitch);
		p.origin = Vector(48, 0, 14);
		Tick(0.1);
		Check("path continues as you move", Blocks() == 2);
	},

	ice_cap_and_melt = function() {
		local p = MakePlayer(1);
		Hold(p, "weapon_stunstick");
		local s = ::HyperIce.StateOf(p);
		for (local i = 0; i <= ::HyperIce.Cap; i++) {
			s.meter = ::HyperIce.MeterMax;
			::HyperIce.Place(p, s, Vector(i * 50, 500, 0), QAngle(0, 0, 0), ::T.now);
		}
		Check("capped", Blocks() == ::HyperIce.Cap && s.blocks.len() == ::HyperIce.Cap);
		Wait(::HyperIce.Life - ::HyperIce.Melt + 0.1);
		local melting = 0;
		foreach (id, b in ::HyperIce.Blocks)
			if (b.melting && b.ent.GetModelScale() < 1.0)
				melting++;
		Check("melting before the end", melting == ::HyperIce.Cap);
		Wait(::HyperIce.Melt + 0.1);
		Check("melted away", Blocks() == 0);
	},

	ice_breaks_under_fire = function() {
		local p = MakePlayer(1);
		local s = ::HyperIce.StateOf(p);
		local ent = ::HyperIce.Place(p, s, Vector(100, 0, 0), QAngle(0, 0, 0), ::T.now);
		ent.health = 100000 - 50;
		::HyperIce.Hit(ent);
		Check("chipped", ::HyperIce.Blocks[ent.entindex()].hp == ::HyperIce.Health - 50);
		ent.health = 100000 - 90;
		::HyperIce.Hit(ent);
		Check("shattered", !ent.IsValid() && Blocks() == 0);
		Check("shards", Count("env_shooter") == 1);
	},

	ice_freezes_enemies = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 200, 0, 3);
		Spawn(enemy);
		Hold(p, "weapon_stunstick");
		AimAt(Vector(200, 0, 40), enemy);
		p.props.m_nButtons = K.ATTACK;
		for (local i = 0; i < 30; i++)
			Tick(0.05);
		local s = ::HyperIce.StateOf(enemy);
		Check("frozen solid", ::HyperIce.Frozen(enemy));
		Check("slowed", enemy.props.m_flLaggedMovementValue < 0.5);
		Check("tinted", enemy.kv.rendercolor == ::HyperIce.FrostColor);
		Check("frost damage", enemy.damage.len() > 0 && enemy.damage[0].attacker == p);
		Check("no blocks on a player hit", Blocks() == 0);
	},

	frozen_hit_doubles_and_thaws = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 200, 0, 3);
		Spawn(enemy);
		local s = ::HyperIce.StateOf(enemy);
		s.frozenUntil = ::T.now + 1.0;
		s.frost = 1.0;
		Fire("player_hurt", { userid = 2, attacker = 1, health = 70 });
		Check("doubled", enemy.damage.len() == 1 && enemy.damage[0].amount == 30);
		Check("thawed", !::HyperIce.Frozen(enemy));
	},

	frost_wears_off = function() {
		local enemy = MakePlayer(2);
		local s = ::HyperIce.StateOf(enemy);
		s.frost = 0.5;
		Wait(1.5);
		Check("frost gone", s.frost == 0.0);
		Check("speed back", fabs(enemy.props.m_flLaggedMovementValue - 1.0) < 0.01);
	},

	ice_respects_engine_speed = function() {
		local enemy = MakePlayer(2);
		enemy.props.m_flLaggedMovementValue = 0.5;
		local s = ::HyperIce.StateOf(enemy);
		s.frost = 0.5;
		Tick(0.001);
		Check("multiplies the engine value", enemy.props.m_flLaggedMovementValue < 0.5 && enemy.props.m_flLaggedMovementValue > 0.25);
	},

	grav_pulls_ice_loose = function() {
		local p = MakePlayer(1);
		local s = ::HyperIce.StateOf(p);
		local ent = ::HyperIce.Place(p, s, Vector(100, 0, 0), QAngle(0, 0, 0), ::T.now);
		Hold(p, "weapon_physcannon");
		AimAt(Vector(100, 0, 0), ent);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("motion enabled", ent.inputs.top().input == "EnableMotion" && ::HyperIce.Blocks[ent.entindex()].loose);
	},

	grav_punts_enemies = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 100, 0, 3);
		Hold(p, "weapon_physcannon");
		AimAt(Vector(100, 0, 40), enemy);
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("shoved", enemy.vel.x > 500 && enemy.vel.z > 0);
		Check("hurt", enemy.damage.len() == 1);
		p.props.m_nButtons = 0;
		Tick();
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("cooldown", enemy.damage.len() == 1);
	},

	citadel_surge_hits_harder = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 300, 0, 3);
		Hold(p, "weapon_physcannon");
		AimAt(Vector(300, 0, 40), enemy);
		::HyperDirector.Start_citadel(::T.now);
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("surge reach and damage", enemy.damage.len() == 1 && enemy.damage[0].amount == ::HyperGrav.SurgeDamage);
		Check("surge force", enemy.vel.x > ::HyperGrav.PuntForce * 1.5);
		::HyperDirector.Stop_citadel();
		Check("surge over", !::HyperGrav.Surge);
	},

	grav_spares_mates = function() {
		::T.cvars.mp_teamplay <- true;
		local p = MakePlayer(1, 0, 0, 2);
		local mate = MakePlayer(2, 100, 0, 2);
		Hold(p, "weapon_physcannon");
		AimAt(Vector(100, 0, 40), mate);
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("mate untouched", mate.damage.len() == 0 && mate.vel.x == 0);
	},

	grav_jump_off_the_floor = function() {
		local p = MakePlayer(1);
		p.angles = QAngle(89, 0, 0);
		Hold(p, "weapon_physcannon");
		local world = Ent("worldspawn");
		AimAt(Vector(0, 0, 0), world, Vector(0, 0, 1));
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("launched up", p.vel.z > 400);
	},

	grav_leaves_carried_props = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 100, 0, 3);
		local gun = Hold(p, "weapon_physcannon");
		gun.props.m_hAttachedObject <- Ent("prop_physics");
		AimAt(Vector(100, 0, 40), enemy);
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("carrying: native throw only", enemy.damage.len() == 0);
	},

	motion_cvars = function() {
		::HyperMotion.Start();
		Check("air control", ::T.console.find("sv_airaccelerate 30") != null);
		local p = MakePlayer(1);
		p.props["m_HL2Local.m_flSuitPower"] <- 20.0;
		Tick();
		Check("suit refilled", p.props["m_HL2Local.m_flSuitPower"] == ::HyperMotion.SuitMax);
	},

	rocket_jump_refund = function() {
		local p = MakePlayer(1);
		Spawn(p);
		local rocket = Ent("rpg_missile");
		rocket.origin = Vector(0, 0, 10);
		Tick();
		rocket.valid = false;
		Tick();
		p.health = 40;
		Fire("player_hurt", { userid = 1, attacker = 1, health = 40 });
		Check("healed back", p.health == 40 + (60 * ::HyperMotion.SelfHeal).tointeger());
		Check("launched", p.vel.z > 100);
	},

	no_refund_from_enemies = function() {
		local p = MakePlayer(1);
		Spawn(p);
		::HyperMotion.Blasts.append({ pos = Vector(0, 0, 10), at = ::T.now });
		p.health = 40;
		Fire("player_hurt", { userid = 1, attacker = 2, health = 40 });
		Check("enemy rockets hurt", p.health == 40);
	},

	director_cycle = function() {
		local human = MakePlayer(1);
		Tick();
		Check("waits first", ::HyperDirector.Phase == "idle");
		Tick(::HyperDirector.First + 0.1);
		Check("warns", ::HyperDirector.Phase == "warn" && ::HyperDirector.Current != null);
		::HyperDirector.Current = "lowgrav";
		::T.cvars.sv_gravity <- "600";
		Tick(::HyperDirector.Warn + 0.1);
		Check("live", ::HyperDirector.Phase == "live" && ::T.console.find("sv_gravity 250") != null);
		Tick(::HyperDirector.Last + 0.1);
		Check("restored", ::HyperDirector.Phase == "idle" && ::T.console.top() == "sv_gravity 600");
		Check("next pick differs", ::HyperDirector.Pick() != "lowgrav");
	},

	director_needs_humans = function() {
		local bot = MakePlayer(1, 0, 0, 2, true);
		Tick();
		Tick(::HyperDirector.First + 1.0);
		Check("no events for bots alone", ::HyperDirector.Phase == "idle");
	},

	director_blackout_fog = function() {
		local p = MakePlayer(1);
		::HyperDirector.Start_blackout(::T.now);
		Check("fog spawned", Count("env_fog_controller") == 1);
		Check("flashlight on", (p.props.m_fEffects & 4) != 0);
		::HyperDirector.Stop_blackout();
		Check("fog removed", Count("env_fog_controller") == 0);
		Check("flashlight off", (p.props.m_fEffects & 4) == 0);
	},

	director_canister_drop = function() {
		local human = MakePlayer(1);
		local spot = Ent("item_battery");
		spot.origin = Vector(500, 0, 0);
		::HyperDirector.Start_canister(::T.now);
		Check("canister fired", Count("env_headcrabcanister") == 1);
		Tick(::HyperDirector.CanisterFlight + 1.1);
		Check("supplies dropped", Count("item_healthkit") == 1 && Count("item_battery") == 2);
	},

	streaks_and_bounty = function() {
		local a = MakePlayer(1, 0, 0, 2);
		local b = MakePlayer(2, 0, 0, 3);
		a.props.m_iFrags <- 0;
		b.props.m_iFrags <- 0;
		for (local i = 0; i < 3; i++) {
			a.props.m_iFrags++;
			Fire("player_death", { userid = 2, attacker = 1 });
		}
		Check("streak announced", ::T.sounds.top().sound == ::HyperBounty.Streaks[3]);
		Tick(1.0);
		Check("leader", ::HyperBounty.Leader == a && ::HyperBounty.Marker != null);
		b.health = 30;
		Fire("player_death", { userid = 1, attacker = 2 });
		Check("bounty frag", b.props.m_iFrags == ::HyperBounty.BountyFrags);
		Check("bounty refill", b.health == ::HyperBounty.BountyHealth && b.props.m_ArmorValue == ::HyperBounty.BountyArmor);
		Check("marker gone", ::HyperBounty.Marker == null);
	},

	catch_up_heals_the_far_behind = function() {
		local lead = MakePlayer(1, 0, 0, 2);
		local low = MakePlayer(2, 0, 0, 3);
		lead.props.m_iFrags <- 10;
		low.props.m_iFrags <- 1;
		Spawn(low);
		low.health = 50;
		Fire("player_hurt", { userid = 2, attacker = 1, health = 50 });
		Check("healed a share", low.health == 50 + (50 * ::HyperBounty.CatchupShare).tointeger());
	}
});
