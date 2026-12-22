dofile("mock.nut");
dofile("../addon/scripts/vscripts/hyperdm.nut");

local H = ::HyperDM;
local K = getconsttable().HyperKey;
local D = getconsttable().HyperDmg;

function Press(p, buttons) {
	NetProps.SetPropInt(p, "m_nButtons", buttons);
	H.Tick();
	::T.now += 0.05;
}

function Tap(p, key) {
	Press(p, key);
	Press(p, 0);
}

function Air(p) {
	NetProps.SetPropInt(p, "m_fFlags", 0);
}

function Hits(ent, type = null) {
	local n = 0;
	foreach (d in ent.damage)
		if (type == null || (d.type & type))
			n++;
	return n;
}

Run({
	double_tap_dashes = function() {
		local p = MakePlayer(1);
		p.vel = Vector(200, 0, 0);
		Tap(p, K.FORWARD);
		Tap(p, K.FORWARD);
		local s = H.StateOf(p);
		Check("dash move", s.move == "dash");
		Check("dash cost", Near(s.stamina, H.StaminaMax - H.Cost.dash));
		Check("dash speed", Near(p.vel.x, H.DashSpeed));
	},

	slow_taps_ignored = function() {
		local p = MakePlayer(1);
		p.vel = Vector(200, 0, 0);
		Tap(p, K.FORWARD);
		::T.now += 0.5;
		Tap(p, K.FORWARD);
		Check("no move", H.StateOf(p).move == "");
	},

	alt2_dashes = function() {
		local p = MakePlayer(1);
		p.vel = Vector(200, 0, 0);
		Tap(p, K.ALT2);
		Check("dash on key", H.StateOf(p).move == "dash");
	},

	still_charges = function() {
		local p = MakePlayer(1);
		Tap(p, K.ALT2);
		Check("heavy", H.StateOf(p).move == "heavy");
	},

	crouch_slides = function() {
		local p = MakePlayer(1);
		p.vel = Vector(200, 0, 0);
		Press(p, K.DUCK);
		Press(p, K.DUCK | K.ALT2);
		Check("slide", H.StateOf(p).move == "slide");
		Check("slide friction", Near(p.friction, H.SlideFriction));
		Press(p, 0);
		Check("slide ends on release", H.StateOf(p).move == "" && Near(p.friction, 1.0));
	},

	short_stamina_denies = function() {
		local p = MakePlayer(1);
		p.vel = Vector(200, 0, 0);
		H.StateOf(p).stamina = 10.0;
		Tap(p, K.ALT2);
		Check("no dash", H.StateOf(p).move == "");
		Check("deny sound", ::T.sounds.len() > 0 && ::T.sounds.top().sound == H.Sounds.Deny);
	},

	regen_waits = function() {
		local p = MakePlayer(1);
		local s = H.StateOf(p);
		s.stamina = 50.0;
		s.spentAt = ::T.now;
		H.Tick();
		::T.now += 0.1;
		H.Tick();
		Check("no regen in delay", Near(s.stamina, 50.0));
		::T.now += 1.0;
		H.Tick();
		::T.now += 0.1;
		H.Tick();
		Check("regen after delay", s.stamina > 50.0 && s.stamina < 60.0);
	},

	air_tap_kicks = function() {
		local p = MakePlayer(1);
		Press(p, 0);
		Air(p);
		Tap(p, K.ALT2);
		local s = H.StateOf(p);
		Check("kick", s.kick && s.kicks == 0);
		Check("kick gravity", Near(p.gravity, H.KickGravity));
		Tap(p, K.ALT2);
		Check("no second kick", ::T.sounds.top().sound == H.Sounds.Deny);
	},

	kick_hits_enemy = function() {
		local p = MakePlayer(1);
		local enemy = MakePlayer(2, 50, 0);
		Press(p, 0);
		Air(p);
		Tap(p, K.ALT2);
		local s = H.StateOf(p);
		Check("enemy kicked", Hits(enemy, D.CLUB) == 1 && enemy.health == 100 - H.KickDamage);
		Check("enemy launched", enemy.vel.x > 0.0 && enemy.vel.z > 0.0);
		Check("kicker bounced", p.vel.x < 0.0 && !s.kick);
		Check("kick refunded", s.kicks == H.AirKicks);
		H.Tick();
		Check("hit once", Hits(enemy) == 1);
	},

	kick_spares_self_and_behind = function() {
		local p = MakePlayer(1);
		local behind = MakePlayer(2, -50, 0);
		Press(p, 0);
		Air(p);
		Tap(p, K.ALT2);
		Check("behind untouched", Hits(behind) == 0);
		Check("self untouched", Hits(p) == 0);
	},

	teamplay_spares_team = function() {
		::T.cvars.mp_teamplay <- true;
		local p = MakePlayer(1);
		local mate = MakePlayer(2, 50, 0);
		p.team = 2;
		mate.team = 2;
		Press(p, 0);
		Air(p);
		Tap(p, K.ALT2);
		Check("mate untouched", Hits(mate) == 0);
	},

	double_jump_waits = function() {
		local p = MakePlayer(1);
		Press(p, 0);
		Air(p);
		Press(p, K.JUMP);
		Check("no jump on takeoff", H.StateOf(p).jumps == H.ExtraJumps);
		Press(p, 0);
		::T.now += 0.2;
		Press(p, K.JUMP);
		Check("double jump", H.StateOf(p).jumps == 0 && Near(p.vel.z, H.JumpSpeed));
		p.vel = Vector();
		Press(p, 0);
		Press(p, K.JUMP);
		Check("one extra jump", Near(p.vel.z, 0.0));
		NetProps.SetPropInt(p, "m_fFlags", 1);
		Press(p, 0);
		Check("landing restores", H.StateOf(p).jumps == H.ExtraJumps);
	},

	dive_is_brief_god = function() {
		local p = MakePlayer(1);
		Tap(p, K.MOVERIGHT);
		Tap(p, K.MOVERIGHT);
		local s = H.StateOf(p);
		Check("dive", s.dive != "");
		Check("god", NetProps.GetPropInt(p, "m_takedamage") == 0);
		::T.now += H.DiveGod;
		H.Tick();
		Check("mortal again", NetProps.GetPropInt(p, "m_takedamage") == 2);
	},

	speed_multiplies_engine = function() {
		local p = MakePlayer(1);
		NetProps.SetPropFloat(p, "m_flLaggedMovementValue", 0.5);
		H.Tick();
		Check("multiplied", Near(H.GetLag(p), 0.5 * H.BaseSpeed));
		H.Tick();
		Check("stable", Near(H.GetLag(p), 0.5 * H.BaseSpeed));
	},

	three_kills_hyper = function() {
		local p = MakePlayer(1);
		local s = H.StateOf(p);
		s.stamina = 10.0;
		H.Scored(p);
		H.Scored(p);
		Check("not yet", !H.Hyper(s, ::T.now));
		H.Scored(p);
		Check("hyper", H.Hyper(s, ::T.now) && Near(s.stamina, H.StaminaMax));
		local trail = s.trail;
		Check("trail", trail != null && trail.inputs[0].input == "SetParent");
		Check("stacks", s.stacks == 3);
		::T.now += H.HyperSeconds + 0.1;
		H.Tick();
		Check("hyper ends", !H.Hyper(s, ::T.now) && !trail.IsValid());
	},

	spread_kills_no_hyper = function() {
		local p = MakePlayer(1);
		local s = H.StateOf(p);
		H.Scored(p);
		::T.now += H.HyperWindow + 1.0;
		H.Scored(p);
		H.Scored(p);
		Check("no hyper", !H.Hyper(s, ::T.now));
	},

	glory_finish = function() {
		local p = MakePlayer(1);
		local target = MakePlayer(2, 50, 0);
		local near = MakePlayer(3, 120, 0);
		p.vel = Vector(200, 0, 0);
		target.health = 20;
		H.OnGameEvent_player_hurt({ userid = 2, health = 20 });
		H.StateOf(p).stamina = 40.0;
		Tap(p, K.ALT2);
		Check("target gibbed", Hits(target, D.ALWAYSGIB) == 1 && target.health <= 0);
		Check("near blasted", Hits(near, D.BLAST) == 1 && near.vel.x > 0.0);
		Check("healed", p.health == 100 + H.GloryHeal);
		Check("refilled", Near(H.StateOf(p).stamina, H.StaminaMax));
	},

	healthy_takes_plain_hit = function() {
		local p = MakePlayer(1);
		local target = MakePlayer(2, 50, 0);
		p.vel = Vector(200, 0, 0);
		target.health = 80;
		Tap(p, K.ALT2);
		Check("plain dash hit", Hits(target, D.ALWAYSGIB) == 0 && target.health == 80 - H.DashDamage);
	},

	reel_expires = function() {
		local target = MakePlayer(2);
		target.health = 20;
		H.OnGameEvent_player_hurt({ userid = 2, health = 20 });
		local s = H.StateOf(target);
		Check("reeling", s.reelUntil > ::T.now);
		::T.now += H.GlorySeconds + 0.1;
		H.Tick();
		Check("reel over", s.reelUntil == 0.0);
	},

	shockwave_rings = function() {
		local victim = MakePlayer(1);
		local close = MakePlayer(2, 100, 0);
		local far = MakePlayer(3, 400, 0);
		local out = MakePlayer(4, 900, 0);
		victim.alive = false;
		H.OnGameEvent_player_death({ userid = 1, attacker = 2 });
		H.Tick();
		Check("first ring close only", Hits(close) == 1 && Hits(far) == 0);
		for (local i = 0; i < H.ShockRings; i++) {
			::T.now += H.ShockGap;
			H.Tick();
		}
		Check("far hit", Hits(far) == 1 && far.vel.x > 0.0);
		Check("close hit once", Hits(close) == 1);
		Check("outside untouched", Hits(out) == 0);
		Check("waves done", H.Shocks.len() == 0);
		Check("killer scored", H.StateOf(close).stacks == 1);
	},

	parry_takes_rocket = function() {
		local p = MakePlayer(1);
		local foe = MakePlayer(2, 600, 0);
		local rocket = Ent("rpg_missile");
		rocket.origin = Vector(60, 0, 30);
		rocket.vel = Vector(-500, 0, 0);
		rocket.owner = foe;
		p.vel = Vector(200, 0, 0);
		Tap(p, K.ALT2);
		Check("owned", rocket.owner == p);
		Check("sent back", rocket.vel.x >= H.ParryMin);
	},

	death_resets_lag = function() {
		local p = MakePlayer(1);
		H.Tick();
		p.alive = false;
		H.OnGameEvent_player_death({ userid = 1 });
		Check("lag restored", Near(H.GetLag(p), 1.0));
		Check("state gone", !(p.entindex() in H.State));
	},

	hud_shows_bar = function() {
		local p = MakePlayer(1);
		H.EnsureTick();
		H.Tick();
		Check("hud text", H.Hud.kv.message == "[||||||||||]");
		Check("hud to player", H.Hud.inputs.top().activator == p);
	}
});
