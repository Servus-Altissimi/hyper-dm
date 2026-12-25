dofile("mock.nut");
dofile("../addon/scripts/vscripts/hyperdm.nut");

local K = getconsttable().HyperKey;
local D = getconsttable().HyperDmg;

::Resets <- [ function() {
	::HyperDM.Userids.clear();
	::HyperSkins.Worn.clear();
	::HyperDials.State.clear();
	::HyperDials.Shape.clear();
	::HyperDials.Feed.clear();
	::HyperDM.Blamed.clear();
	::HyperDM.BlamedAt = -1.0;
	::HyperDials.NextAt = 0.0;
	::HyperDM.Texts.clear();
	::HyperDM.Health.clear();
	::HyperLook.Base = null;
	::HyperLook.Tonemap = null;
	::HyperDM.LastHurt = null;
	::HyperBots.Named.clear();
	::HyperBots.Next = 0;
	::HyperBots.LabelAt = 0.0;
	::HyperBots.Quota = 0;
	::HyperBots.RampAt = 0.0;
	::HyperSpawn.Pending.clear();
	::HyperSpawn.Guarded.clear();
	::HyperFeedback.HitAt.clear();
	foreach (t in [ ::HyperChat.Fov, ::HyperChat.Model, ::HyperChat.Seen, ::HyperChat.Rtv, ::HyperChat.Called ])
		t.clear();
	::HyperChat.Vote = null;
	::HyperChat.MapVoted = false;
	::HyperFx.Tracked.clear();
	::HyperFx.Clips.clear();
	::HyperFx.Lights.clear();
	::HyperFx.ScanAt = 0.0;
	::HyperClarity.Marked.clear();
	::HyperClarity.ScanAt = 0.0;
	::HyperCorpse.Bodies.clear();
} ];

function Spawn(p) {
	Fire("player_spawn", { userid = p.userid });
}

function Tick(seconds = 0.0) {
	::T.now += seconds;
	::HyperDM.Tick();
}

function Texts(p) {
	local out = [];
	foreach (e in ::T.ents)
		if (e.cls == "game_text")
			foreach (i in e.inputs)
				if (i.activator == p)
					out.append(e.kv.message);
	return out;
}

function Said(p) {
	local out = [];
	foreach (x in ::T.prints)
		if (x.ent == p)
			out.append(x.text);
	return out;
}

// What a counter's dials spell.
function Read(s, first, count) {
	local text = "";
	for (local i = first; i < first + count; i++)
		if (s.dials[i] > 0)
			text += (s.dials[i] - 1).tostring();
	return text;
}

function Sounds(p, sound) {
	local n = 0;
	foreach (s in ::T.sounds)
		if (s.ent == p && s.sound == sound)
			n++;
	return n;
}

function Ragdoll(p) {
	p.model = "models/humans/group03/male_07.mdl";
	p.props.m_hRagdoll <- SpawnEntityFromTable("hl2mp_ragdoll", {});
}

function Dead(p) {
	Ragdoll(p);
	return ::HyperCorpse.Make(p);
}

function Has(list, text) {
	foreach (line in list)
		if (line.find(text) != null)
			return true;
	return false;
}

Run({
	features_register = function() {
		local ids = [];
		foreach (f in ::HyperDM.Features)
			ids.append(f.Id);
		foreach (id in [ "bots", "spawn", "feedback", "chat", "clarity", "balance", "look", "fx" ])
			Check("registered " + id, ids.find(id) != null);
		Check("spawn handlers collected", ::T.callbacks.player_spawn.len() >= 4);
	},

	text_only_to_humans = function() {
		local human = MakePlayer(1);
		local bot = MakePlayer(2, 0, 0, 0, true);
		::HyperDM.Text(human, 1, "hello", 2.0);
		::HyperDM.Text(bot, 1, "hello", 2.0);
		Check("human sees", Texts(human).len() == 1);
		Check("bot does not", Texts(bot).len() == 0);
	},

	enemies_and_mates = function() {
		local a = MakePlayer(1, 0, 0, 2);
		local b = MakePlayer(2, 0, 0, 2);
		local c = MakePlayer(3, 0, 0, 3);
		Check("ffa enemy", ::HyperDM.Enemy(a, b));
		::T.cvars.mp_teamplay <- true;
		Check("tdm mate", ::HyperDM.Mate(a, b) && !::HyperDM.Enemy(a, b));
		Check("tdm enemy", ::HyperDM.Enemy(a, c));
		Check("self never enemy", !::HyperDM.Enemy(a, a));
	},

	bots_fill_quota = function() {
		::HyperBots.Start();
		Check("fill mode", ::T.console.find("hl2mp_bot_quota_mode fill") != null);
		Check("quota starts empty", ::T.console.top() == "hl2mp_bot_quota 0");
	},

	bots_ramp_one_at_a_time = function() {
		local human = MakePlayer(1);
		Tick();
		Check("first bot beside the human", ::HyperBots.Quota == 2);
		Check("bot timer reset", ::T.console.find("hl2mp_bot_add") != null);
		Tick(1.0);
		Check("not yet", ::HyperBots.Quota == 2);
		for (local i = 0; i < ::HyperBots.Fill; i++)
			Tick(::HyperBots.RampEvery);
		Check("up to the fill", ::HyperBots.Quota == ::HyperBots.Fill);
		Fire("player_disconnect", { userid = 1 });
		Check("back to empty when the last human leaves", ::HyperBots.Quota == 0 && ::T.console.top() == "hl2mp_bot_quota 0");
	},

	bot_names_stay_unique = function() {
		for (local i = 1; i <= ::HyperBots.Fill; i++)
			MakePlayer(i, 0, 0, 2, true);
		Tick(2.0);
		Fire("player_disconnect", { userid = 3 });
		::T.ents[2].valid = false;
		MakePlayer(99, 0, 0, 2, true);
		Tick(2.0);
		local seen = {};
		foreach (name in ::HyperBots.Named)
			seen[name] <- true;
		Check("every bot has its own name", ::HyperBots.Named.len() == ::HyperBots.Fill && seen.len() == ::HyperBots.Fill);
	},

	bots_wait_for_humans = function() {
		local bot = MakePlayer(1, 0, 0, 2, true);
		Tick();
		Tick(::HyperBots.RampEvery + 1.0);
		Check("no ramp without humans", ::HyperBots.Quota == 0);
	},

	dead_bots_even_the_teams = function() {
		::T.cvars.mp_teamplay <- true;
		local dead = [];
		for (local i = 1; i <= 4; i++) {
			local bot = MakePlayer(i, 0, 0, 2, true);
			bot.alive = false;
			bot.props.m_lifeState <- 2;
			dead.append(bot);
		}
		MakePlayer(5, 0, 0, 3);
		MakePlayer(6, 0, 0, 1);
		Check("spectators do not count", ::HyperBots.Lead(2) == 3);
		Tick();
		Check("the model moves too", dead[0].props.cvar_cl_playermodel == "models/humans/group03/male_01.mdl");
		Check("one bot moved", dead[0].team == 3 && dead[1].team == 2 && dead[2].team == 2 && dead[3].team == 2);
		dead[1].alive = false;
		dead[1].props.m_lifeState = 2;
		Tick();
		Check("a lead of one is left alone", dead[1].team == 2 && ::HyperBots.Lead(2) == 1);
	},

	bots_respawned_outside_their_ai = function() {
		local bot = MakePlayer(5, 0, 0, 2, true);
		local human = MakePlayer(6, 0, 0, 3);
		bot.alive = false;
		bot.props.m_lifeState <- 1;
		human.alive = false;
		human.props.m_lifeState <- 2;
		Tick();
		Check("dying bot left alone", !bot.alive);
		bot.props.m_lifeState = 2;
		Tick();
		Check("dead bot respawned by script", bot.alive && ::T.fired.top().input == "DispatchSpawn" && ::T.fired.top().ent == bot);
		Check("humans keep their own respawn", !human.alive);
	},

	switching_teams_costs_no_point = function() {
		local bot = MakePlayer(1);
		bot.bot = true;
		bot.team = 3;
		bot.props.m_iFrags <- -1;
		local team = Ent("team_manager");
		team.props.m_iTeamNum <- 3;
		team.props.m_iScore <- 4;
		::HyperBots.Switched.clear();
		::HyperBots.OnGameEvent_player_team({ userid = bot.userid });
		::HyperBots.OnGameEvent_player_death({ userid = bot.userid, attacker = bot.userid });
		bot.team = 2;
		::HyperBots.Repay();
		Check("point back", team.props.m_iScore == 5 && bot.props.m_iFrags == 0);
		::T.now += 5.0;
		bot.team = 3;
		bot.props.m_iFrags = -1;
		::HyperBots.OnGameEvent_player_death({ userid = bot.userid, attacker = bot.userid });
		::HyperBots.Repay();
		Check("later suicides count", team.props.m_iScore == 5 && bot.props.m_iFrags == -1);
	},

	bots_labelled_once = function() {
		local bot = MakePlayer(5, 0, 0, 2, true);
		local human = MakePlayer(6, 0, 0, 2);
		Tick();
		Check("bot renamed", bot.props.cvar_name == "[BOT] Kleiner");
		bot.props.m_szNetname = "Bot Name";
		bot.props.cvar_name = "";
		Tick(0.5);
		Check("not before the interval", bot.props.cvar_name == "");
		Tick(1.0);
		Check("renamed again with the same name", bot.props.cvar_name == "[BOT] Kleiner" && ::HyperBots.Next == 1);
		Check("human untouched", !("cvar_name" in human.props));
	},

	spawn_moves_away = function() {
		::T.cvars.mp_teamplay <- true;
		local near = Ent("info_player_rebel");
		near.origin = Vector(100, 0, 0);
		local far = Ent("info_player_rebel");
		far.origin = Vector(2000, 0, 0);
		local enemy = MakePlayer(2, 0, 0, 2);
		local p = MakePlayer(1, 100, 0, 3);
		Spawn(p);
		Tick();
		Check("moved to far point", Near(p.origin.x, 2000));
	},

	spawn_leaves_bots = function() {
		local far = Ent("info_player_deathmatch");
		far.origin = Vector(2000, 0, 0);
		local enemy = MakePlayer(2);
		local bot = MakePlayer(1, 100, 0, 0, true);
		Spawn(bot);
		Tick();
		Check("bot not moved", Near(bot.origin.x, 100));
	},

	spawn_guard_ends_on_fire = function() {
		local p = MakePlayer(1);
		Spawn(p);
		Tick();
		Check("protected", p.props.m_takedamage == 0);
		Tick(0.5);
		Check("still protected", p.props.m_takedamage == 0);
		p.props.m_nButtons = K.ATTACK;
		Tick(0.1);
		Check("released on fire", p.props.m_takedamage == 2 && p.kv.renderamt == 255);
	},

	spawn_guard_times_out = function() {
		local p = MakePlayer(1);
		Spawn(p);
		Tick();
		Tick(::HyperSpawn.Guard + 0.1);
		Check("released after guard", p.props.m_takedamage == 2);
	},

	hitsound_and_recap = function() {
		local a = MakePlayer(1, 0, 0, 2);
		local v = MakePlayer(2, 0, 0, 3);
		Spawn(a);
		Spawn(v);
		Fire("player_hurt", { userid = 1, attacker = 2, health = 70 });
		Fire("player_hurt", { userid = 2, attacker = 1, health = 60 });
		Check("hitsound to attacker", Sounds(a, ::HyperFeedback.HitSound) == 1);
		::T.now += 0.01;
		Fire("player_hurt", { userid = 2, attacker = 1, health = 50 });
		Check("rate limited", Sounds(a, ::HyperFeedback.HitSound) == 1);
		a.health = 70;
		v.alive = false;
		Fire("player_death", { userid = 2, attacker = 1, weapon = "smg1" });
		Check("kill sound", Sounds(a, ::HyperFeedback.KillSound) == 1);
		local recap = Texts(v);
		Check("recap", Has(recap, "player1  70 HP"));
	},

	no_hitsound_on_mates = function() {
		::T.cvars.mp_teamplay <- true;
		local a = MakePlayer(1, 0, 0, 2);
		local b = MakePlayer(2, 0, 0, 2);
		Spawn(a);
		Spawn(b);
		Fire("player_hurt", { userid = 2, attacker = 1, health = 90 });
		Check("silent", Sounds(a, ::HyperFeedback.HitSound) == 0);
	},

	fov_command = function() {
		local p = MakePlayer(1);
		p.props.m_szNetworkIDString <- "[U:1:7]";
		p.props.m_iDefaultFOV <- 90;
		p.props.m_iFOV <- 0;
		Fire("player_say", { userid = 1, text = "!fov 80" });
		Check("narrow", p.props.m_iDefaultFOV == 80 && p.props.m_iFOV == 0);
		Fire("player_say", { userid = 1, text = "!fov 110" });
		Check("wide goes in the zoom field", p.props.m_iDefaultFOV == 90 && p.props.m_iFOV == 110);
		Fire("player_say", { userid = 1, text = "!fov 100" });
		Check("wide to wide", p.props.m_iFOV == 100);
		Fire("player_say", { userid = 1, text = "!fov 150" });
		Check("fov clamped out", p.props.m_iFOV == 100 && Has(Said(p), "between"));
		p.props.m_iFOV = 20;
		Tick();
		Check("scope left alone", p.props.m_iFOV == 20);
		p.props.m_iFOV = 0;
		Tick();
		Check("back after the scope", p.props.m_iFOV == 100);
		Fire("player_say", { userid = 1, text = "!fov 90" });
		Check("back to stock", p.props.m_iDefaultFOV == 90 && p.props.m_iFOV == 0);
	},

	fov_outlives_the_map = function() {
		local p = MakePlayer(1);
		p.props.m_szNetworkIDString <- "[U:1:7]";
		Fire("player_say", { userid = 1, text = "!fov 105" });
		::HyperChat.Fov.clear();
		::HyperChat.Seen.clear();
		p.props.m_iFOV = 0;
		p.team = 2;
		Spawn(p);
		Tick();
		Check("loaded again", p.props.m_iFOV == 105);
	},

	wide_slider_is_fixed_too = function() {
		local p = MakePlayer(1);
		p.props.m_iDefaultFOV <- 110;
		Tick();
		Check("moved over", p.props.m_iDefaultFOV == 90 && p.props.m_iFOV == 110);
	},

	model_command = function() {
		::T.cvars.mp_teamplay <- true;
		local p = MakePlayer(1, 0, 0, 3);
		Fire("player_say", { userid = 1, text = "!model combine_soldier" });
		Check("other team model refused", p.model == "" && Has(Said(p), "Unknown model"));
		Fire("player_say", { userid = 1, text = "!model female_02" });
		Check("own team model", p.model == "models/humans/group03/female_02.mdl");
		Tick();
		Check("a choice stays", p.model == "models/humans/group03/female_02.mdl");
		Fire("player_say", { userid = 1, text = "!model teto" });
		Tick();
		Check("own team skin", p.model == "models/teto.mdl");
		Fire("player_say", { userid = 1, text = "!model list" });
		Check("list", Has(Said(p), "teto") && Has(Said(p), "male_01") && !Has(Said(p), "miku"));
	},

	map_vote = function() {
		local a = MakePlayer(1);
		local b = MakePlayer(2);
		local bot = MakePlayer(3, 0, 0, 0, true);
		Fire("player_say", { userid = 1, text = "!rtv" });
		Check("not in the first minutes", ::HyperChat.Vote == null && Has(Said(a), "opens in"));
		::T.now += ::HyperChat.MapWait;
		Fire("player_say", { userid = 1, text = "!rtv" });
		Check("vote started at half the humans", ::HyperChat.Vote != null);
		Fire("player_say", { userid = 1, text = "2" });
		Fire("player_say", { userid = 2, text = "2" });
		Fire("player_say", { userid = 3, text = "1" });
		Tick();
		Check("changelevel once all have voted", ::T.console.find("changelevel " + ::HyperChat.Maps[0]) != null);
		Check("vote closed", ::HyperChat.Vote == null);
	},

	map_vote_can_stay = function() {
		local a = MakePlayer(1);
		::T.now += ::HyperChat.MapWait;
		Fire("player_say", { userid = 1, text = "!rtv" });
		Tick(::HyperChat.VoteTime + 0.1);
		Check("no votes, no change", !Has(::T.console, "changelevel") && ::HyperChat.Vote == null);
		Fire("player_say", { userid = 1, text = "!rtv" });
		Check("one to a map", ::HyperChat.Vote == null && Has(Said(a), "One map vote"));
	},

	votekick = function() {
		local names = [ "Ann", "Bob", "Bobby", "Dirk" ];
		local all = [];
		foreach (i, name in names) {
			local p = MakePlayer(i + 1);
			p.props.m_szNetname <- name;
			p.props.m_szNetworkIDString <- "[U:1:" + i + "]";
			Spawn(p);
			all.append(p);
		}
		Fire("player_say", { userid = 1, text = "!votekick bo" });
		Check("two match", ::HyperChat.Vote == null && Has(Said(all[0]), "#3 Bobby"));
		Fire("player_say", { userid = 1, text = "!votekick ann" });
		Check("not oneself", ::HyperChat.Vote == null);
		Fire("player_say", { userid = 1, text = "!votekick bob" });
		Check("whole name wins", ::HyperChat.Vote != null && ::HyperChat.Vote.target == all[1]);
		Fire("player_say", { userid = 2, text = "2" });
		Check("the target has no vote", ::HyperChat.Vote.ballots.len() == 1);
		Fire("player_say", { userid = 3, text = "2" });
		Fire("player_say", { userid = 4, text = "2" });
		Tick();
		Check("voted down", ::HyperChat.Vote == null && !Has(::T.console, "kickid"));
		Fire("player_say", { userid = 1, text = "!votekick bob" });
		Check("not again at once", ::HyperChat.Vote == null);
		Fire("player_say", { userid = 3, text = "!votekick #2" });
		Fire("player_say", { userid = 4, text = "1" });
		Tick(::HyperChat.VoteTime + 0.1);
		Check("kicked and kept out", ::T.console.find("kickid 2 Voted off") != null && ::T.console.find("banid 15 2") != null);
	},

	votekick_needs_two = function() {
		local a = MakePlayer(1);
		local b = MakePlayer(2);
		a.props.m_szNetname <- "Ann";
		b.props.m_szNetname <- "Bob";
		Spawn(a);
		Spawn(b);
		Fire("player_say", { userid = 1, text = "!votekick bob" });
		Check("no duel by vote", ::HyperChat.Vote == null);
	},

	rtv_needs_half = function() {
		local a = MakePlayer(1);
		local b = MakePlayer(2);
		local c = MakePlayer(3);
		::T.now += ::HyperChat.MapWait;
		Fire("player_say", { userid = 1, text = "!rtv" });
		Check("one of three not enough", ::HyperChat.Vote == null);
		Fire("player_say", { userid = 1, text = "!rtv" });
		Check("same player twice still not enough", ::HyperChat.Vote == null);
		Fire("player_say", { userid = 2, text = "!rtv" });
		Check("two of three starts", ::HyperChat.Vote != null);
	},

	joining_shows_no_text = function() {
		local p = MakePlayer(1, 0, 0, 2);
		::T.clientCvars[p.entindex() + ":fps_max"] <- "1000";
		Spawn(p);
		Fire("player_death", { userid = 1, attacker = 1, weapon = "world" });
		Check("quiet", Texts(p).len() == 0);
		Check("fps warned", Has(Said(p), "fps_max"));
	},

	projectile_effects = function() {
		local rocket = Ent("rpg_missile");
		Tick();
		Tick(1.0);
		local trails = 0, lights = 0;
		foreach (e in ::T.ents) {
			if (e.cls == "info_particle_system" && ::HyperFx.Projectiles.rpg_missile.trail.find(e.kv.effect_name) != null)
				trails++;
			if (e.cls == "light_dynamic")
				lights++;
		}
		Check("one trail set and one light", trails == ::HyperFx.Projectiles.rpg_missile.trail.len() && lights == 1);
		::T.particles.clear();
		rocket.valid = false;
		Tick(1.0);
		Check("forgotten", ::HyperFx.Tracked.len() == 0);
		Check("one blast", ::T.particles.len() == 1 && ::T.particles[0].name == "hl2mmod_explosion_rpg");
	},

	bolt_has_no_blast = function() {
		local bolt = Ent("crossbow_bolt");
		Tick();
		::T.particles.clear();
		bolt.valid = false;
		Tick(1.0);
		Check("no blast", ::T.particles.len() == 0 && ::HyperFx.Tracked.len() == 0);
	},

	muzzle_flash = function() {
		local p = MakePlayer(1, 0, 0, 0, true);
		local gun = Ent("weapon_smg1");
		gun.clip = 45;
		p.props.m_hActiveWeapon <- gun;
		Tick();
		Check("quiet at rest", ::HyperFx.Lights.len() == 0);
		gun.clip = 44;
		Tick(0.1);
		Check("lit on a shot", ::HyperFx.Lights.len() == 1);
		gun.clip = 45;
		Tick(0.1);
		Check("quiet on reload", ::HyperFx.Lights.len() == 1);
	},

	blood = function() {
		local a = MakePlayer(1);
		local b = MakePlayer(2, 200);
		Tick();
		::T.particles.clear();
		Fire("player_hurt", { userid = 2, attacker = 1, health = 90 });
		Check("light hit", ::T.particles.len() == 1);
		Fire("player_hurt", { userid = 2, attacker = 1, health = 0 });
		Check("kill sprays twice", ::T.particles.len() == 3);
	},

	blood_pool = function() {
		MakePlayer(1);
		::T.trace <- function(t) { t.hit = true; };
		Fire("player_death", { userid = 1, attacker = 1, weapon = "world" });
		::T.trace = null;
		local pools = 0, splats = 0, gibs = 0;
		foreach (e in ::T.ents) {
			if (e.cls == "infodecal" && e.kv.texture.find("pool") != null)
				pools++;
			if (e.cls == "infodecal" && e.kv.texture.find("splat") != null)
				splats++;
			if (e.cls == "prop_physics_override" && ::HyperGore.Gibs.find(e.kv.model) != null)
				gibs++;
		}
		Check("one decal per step", pools == ::HyperGore.PoolSteps.len());
		Check("one wall splat", splats == 1);
		Check("plain kills leave a body", gibs == 0);
	},

	gibs = function() {
		local count = function() {
			local n = 0;
			foreach (e in ::T.ents)
				if (e.cls == "prop_physics_override" && e.valid && ::HyperGore.Gibs.find(e.kv.model) != null)
					n++;
			return n;
		};
		local a = MakePlayer(1);
		local b = MakePlayer(2, 200);
		Fire("player_death", { userid = 2, attacker = 1, weapon = "combine_ball" });
		Check("dissolving leaves nothing", count() == 0);
		Ragdoll(b);
		Fire("player_death", { userid = 2, attacker = 1, weapon = "grenade_frag" });
		Check("a light blast leaves a body", count() == 0 && ::HyperCorpse.Bodies.len() == 1);
		local overkill = function(weapon) {
			Ragdoll(b);
			b.health = ::HyperGore.Overkill;
			Fire("player_hurt", { userid = 2, attacker = 1, health = 0 });
			Fire("player_death", { userid = 2, attacker = 1, weapon = weapon });
		};
		overkill("357");
		Check("bullets never gib", count() == 0 && ::HyperCorpse.Bodies.len() == 2);
		overkill("rpg_missile");
		Check("a heavy blast gibs", count() == ::HyperGore.Gibs.len() && ::HyperCorpse.Bodies.len() == 2);
		for (local i = 0; i < 10; i++)
			overkill("slam");
		Check("gibs are capped", count() <= ::HyperGore.MaxGibs);
	},

	body_lifts_and_lands = function() {
		local entry = Dead(MakePlayer(1));
		local first = entry.ragdoll;
		Check("the box stays unseen", !entry.handle.kv.drawn && first.valid);
		entry.handle.vel = Vector(0, 0, -200);
		::T.now += ::HyperCorpse.SettleAfter + 0.1;
		::HyperCorpse.Tick(::T.now);
		Check("solid while it falls", !entry.hollow);
		entry.handle.vel = Vector();
		::HyperCorpse.SweepAt = 0.0;
		::HyperCorpse.Tick(::T.now);
		Check("bullets pass it once it lies", entry.handle.kv.solidflags == 4);
		::HyperCorpse.Grab(entry.handle);
		Check("the ragdoll makes way", entry.held && entry.handle.kv.drawn && entry.handle.kv.solidflags == 0 && !first.valid);
		::HyperCorpse.Release(entry.handle);
		Check("a soft drop lays it down", ::HyperCorpse.Bodies.len() == 1 && !entry.handle.kv.drawn && entry.ragdoll.valid);
	},

	turning_drop_keeps_the_body = function() {
		local entry = Dead(MakePlayer(1));
		::HyperCorpse.Grab(entry.handle);
		entry.handle.vel = Vector(500, 0, 0);
		entry.handle.GetScriptScope().Dropped.call({ self = entry.handle });
		Check("lies down", entry.thrownAt < 0.0 && !entry.handle.kv.drawn);
	},

	bots_aim_a_bit_off = function() {
		local bot = MakePlayer(2);
		bot.bot = true;
		local p = MakePlayer(1);
		::HyperBots.SwayAt = 0.0;
		::HyperBots.Tick(::T.now);
		Check("only the bot sways", ("punch" in bot.kv) && fabs(bot.kv.punch.x) <= ::HyperBots.Sway && !("punch" in p.kv));
	},

	thrown_body_splits = function() {
		local entry = Dead(MakePlayer(1));
		::HyperCorpse.Grab(entry.handle);
		entry.handle.vel = Vector(900, 0, 0);
		::HyperCorpse.Release(entry.handle);
		::HyperCorpse.Tick(::T.now);
		Check("whole in flight", entry.handle.valid && entry.handle.kv.drawn);
		entry.handle.vel = Vector();
		::HyperCorpse.Tick(::T.now);
		Check("breaks on impact", ::HyperCorpse.Bodies.len() == 0 && entry.handle.inputs.top().input == "Break");
	},

	missed_throw_lies_down = function() {
		local entry = Dead(MakePlayer(1));
		::HyperCorpse.Grab(entry.handle);
		entry.handle.vel = Vector(400, 0, 0);
		::HyperCorpse.Release(entry.handle);
		for (local speed = 300; speed >= 0; speed -= 100) {
			::T.now += 0.3;
			entry.handle.vel = Vector(speed, 0, 0);
			::HyperCorpse.Tick(::T.now);
		}
		Check("whole on the floor", ::HyperCorpse.Bodies.len() == 1 && !entry.handle.kv.drawn && entry.ragdoll.valid);
	},

	towed_body_lies_down = function() {
		local entry = Dead(MakePlayer(1));
		::HyperCorpse.Tow(entry);
		Check("limp on the way", entry.handle.kv.drawn);
		::T.now += ::HyperCorpse.TowedFor + 0.1;
		::HyperCorpse.Tick(::T.now);
		Check("lies down when let go", !entry.handle.kv.drawn && entry.ragdoll.valid);
	},

	body_outlives_its_player = function() {
		local p = MakePlayer(1);
		local entry = Dead(p);
		p.alive = false;
		::T.now += ::HyperCorpse.SettleAfter + 0.1;
		::HyperCorpse.Tick(::T.now);
		Check("the death camera keeps it", p.props.m_hRagdoll == entry.ragdoll);
		p.alive = true;
		Fire("player_spawn", { userid = 1 });
		Check("not theirs any more", p.props.m_hRagdoll == null && entry.ragdoll.props.m_hPlayer == null && entry.ragdoll.valid);
	},

	body_stays_when_its_player_leaves = function() {
		local entry = Dead(MakePlayer(1));
		Fire("player_disconnect", { userid = 1 });
		Check("kept", entry.owner == null && entry.ragdoll.valid);
		entry.ragdoll.Kill();
		::HyperCorpse.SweepAt = 0.0;
		::HyperCorpse.Tick(::T.now);
		Check("no box without a ragdoll", ::HyperCorpse.Bodies.len() == 0 && !entry.handle.valid);
	},

	bodies_are_capped = function() {
		local first = Dead(MakePlayer(1));
		local ragdoll = first.ragdoll;
		for (local i = 0; i < ::HyperCorpse.MaxBodies; i++)
			Dead(MakePlayer(2));
		Check("oldest body goes first", ::HyperCorpse.Bodies.len() == ::HyperCorpse.MaxBodies && !first.handle.valid && !ragdoll.valid);
	},

	drip = function() {
		::HyperGore.DripAt = 0.0;
		::HyperGore.Drips.clear();
		local a = MakePlayer(1);
		::T.trace <- function(t) { t.hit = true; };
		local count = function() {
			local n = 0;
			foreach (e in ::T.ents)
				if (e.cls == "infodecal")
					n++;
			return n;
		};
		Tick(1.0);
		Check("healthy players stay clean", count() == 0);
		a.health = ::HyperGore.DripUnder;
		Tick(1.0);
		Tick(1.0);
		Check("standing still drips once", count() == 1);
		::T.trace = null;
	},

	model_pool = function() {
		::T.cvars.mp_teamplay <- true;
		local p = MakePlayer(1, 0, 0, 3);
		local share = ::HyperSkins.Share;
		::HyperSkins.Share = 0.0;
		Tick();
		Check("stock model", p.model.find("models/humans/group03/") == 0);
		::HyperSkins.Share = 1.0;
		local worn = p.model;
		Tick();
		Check("keeps its model", p.model == worn);
		p.team = 2;
		Tick();
		Check("new side, new model", p.model == "models/miku.mdl");
		::HyperSkins.Share = share;
	},

	team_outlines = function() {
		local p = MakePlayer(1, 0, 0, 2);
		::HyperChat.Model[p.entindex()] <- "miku";
		Tick();
		Check("no outlines in ffa", ::HyperClarity.Marked.len() == 0);
		::T.cvars.mp_teamplay <- true;
		Tick(1.0);
		Check("outlined in tdm", ::HyperClarity.Marked.len() == 1);
		local entry = ::HyperClarity.Marked[p.entindex()];
		Check("shape and colour", entry.outline.kv.model == ::HyperClarity.OutlinePath + "miku.mdl" && entry.outline.kv.skin == 0);
		Check("knows its team", entry.outline.props.m_iTeamNum == 2);
		Check("worn by the player", entry.outline.inputs[0].input == "SetAttached" && entry.outline.inputs[0].activator == p);
		local tint = @() entry.outline.inputs.top().param;
		Check("team colour when healthy", tint() == "26 115 255");
		p.health = 50;
		Tick(1.0);
		Check("halfway to red", tint() == "140 57 127");
		p.health = 0;
		Tick(1.0);
		Check("red at the end", tint() == "255 0 0");
		p.health = 125;
		Tick(1.0);
		Check("and back", tint() == "26 115 255");
		Check("rebels start orange", ::HyperClarity.Shade(3, 1.0) == "255 89 13");
		p.model = "models/police.mdl";
		Tick(1.0);
		Check("follows a model change", !entry.outline.IsValid() && ::HyperClarity.Marked[p.entindex()].shape == "police");
		entry = ::HyperClarity.Marked[p.entindex()];
		p.alive = false;
		Fire("player_death", { userid = 1 });
		Check("removed on death", !entry.outline.IsValid() && !entry.beacon.IsValid() && ::HyperClarity.Marked.len() == 0);
	},

	stunstick_bonus = function() {
		local a = MakePlayer(1, 0, 0, 2);
		local v = MakePlayer(2, 0, 0, 3);
		local stick = Ent("weapon_stunstick");
		a.props.m_hActiveWeapon <- stick;
		local function Deal(type) {
			local params = { const_entity = v, attacker = a, damage = 30.0, damage_type = type };
			::HyperBalance.OnScriptHook_OnTakeDamage(params);
			return params.damage;
		}
		Check("bonus added", Deal(128) == 40.0);
		Check("not to a charged swing", Deal(256) == 30.0);
		a.props.m_hActiveWeapon = Ent("weapon_crowbar");
		Check("no crowbar bonus", Deal(128) == 30.0);
	},

	hurt_shared_between_features = function() {
		local v = MakePlayer(1);
		Spawn(v);
		local params = { userid = 1, attacker = 2, health = 70 };
		Check("first reader", ::HyperDM.Hurt(params) == 30);
		Check("second reader same event", ::HyperDM.Hurt(params) == 30);
		::T.now += 0.1;
		Check("next event", ::HyperDM.Hurt({ userid = 1, attacker = 2, health = 60 }) == 10);
		v.health = 60;
		::HyperDM.Heal(v, 25);
		Check("heal tracked", v.health == 85 && ::HyperDM.Hurt({ userid = 1, attacker = 2, health = 80 }) == 5);
	},

	kills_give_shield = function() {
		local a = MakePlayer(1, 0, 0, 2), mate = MakePlayer(2, 0, 0, 2), foe = MakePlayer(3, 0, 0, 3);
		::T.cvars.mp_teamplay <- true;
		local shield = @() NetProps.GetPropInt(a, "m_ArmorValue");
		Fire("player_death", { userid = 3, attacker = 1 });
		Check("kill", shield() == 25);
		Fire("player_death", { userid = 2, attacker = 1 });
		Fire("player_death", { userid = 1, attacker = 1 });
		Fire("player_death", { userid = 3, attacker = 0 });
		Check("no team kill, suicide or fall", shield() == 25);
		NetProps.SetPropInt(a, "m_ArmorValue", 90);
		Fire("player_death", { userid = 3, attacker = 1 });
		Check("full at 100", shield() == 100);
	},

	steps_follow_the_gait = function() {
		local S = ::HyperSteps, p = MakePlayer(1, 0, 0, 2), floor = MakePlayer(2, 0, 0, 2);
		S.Feet.clear();
		NetProps.SetPropInt(p, "m_iPlayerSoundType", 1);
		local heard = function(speed, seconds, rise = 0) {
			::T.sounds.clear();
			p.vel = Vector(speed, 0, rise);
			for (local t = 0.0; t < seconds; t += 0.02)
				Tick(0.02);
			return ::T.sounds.filter(@(i, s) s.ent == p && s.sound.find(S.Boots[1]) == 0);
		};
		NetProps.SetPropEntity(p, "m_hGroundEntity", floor);
		Check("still", heard(0, 1.0).len() == 0);
		local walk = heard(250, 4.0), run = heard(370, 4.0);
		Check("walks quietly", walk.len() >= 9 && walk.len() <= 11 && walk[0].volume == S.Walk.volume);
		Check("sprints louder and faster", run.len() > walk.len() && run[1].volume == S.Run.volume);
		NetProps.SetPropInt(p, "m_fFlags", 2);
		Check("ducks silently", heard(250, 2.0).len() == 0);
		NetProps.SetPropInt(p, "m_fFlags", 0);
		NetProps.SetPropEntity(p, "m_hGroundEntity", null);
		local jump = heard(0, 0.5, 200);
		Check("jumps once", jump.len() == 1 && jump[0].volume == S.Jump);
		heard(0, 0.5, -400);
		NetProps.SetPropEntity(p, "m_hGroundEntity", floor);
		local land = heard(0, 0.5);
		Check("lands once", land.len() == 1 && land[0].volume == S.Land);
	},

	floors_sound_like_themselves = function() {
		local S = ::HyperSteps, p = MakePlayer(1, 0, 0, 2), kind = 6;
		::T.trace <- function(t) {
			t.hit = true;
			t.surface_props <- kind;
		};
		local heard = function() {
			::T.sounds.clear();
			S.Play(p, { left = false, wet = 0 }, 0.2);
			return ::T.sounds;
		};
		local grate = heard();
		Check("grate over softer boots", grate.len() == 2 && grate[0].sound.find("player/footsteps/metalgrate") == 0 && grate[1].volume == 0.2 * S.Under);
		kind = 30;
		local concrete = heard();
		Check("concrete is boots alone", concrete.len() == 1 && concrete[0].volume == 0.2);
		delete ::T.trace;
	},

	shafts_skip_doorways = function() {
		local at = Vector(0, 0, 70), angles = QAngle(30, 0, 0), wall = false;
		::T.trace <- function(t) {
			if (!("hullmin" in t)) {
				t.hit = true;
				t.pos = Vector(t.start.x, t.start.y, 0);
			}
			else
				t.hit = wall;
		};
		Check("open", ::HyperShafts.Doorway(at, angles));
		wall = true;
		Check("a sill", !::HyperShafts.Doorway(at, angles));
		delete ::T.trace;
	},

	puddles_wet_the_steps = function() {
		local W = ::HyperWet, p = MakePlayer(1, 0, 0, 2), here = W.Here, foot = { wet = 0, left = false };
		W.Here = [ [ Vector(1000, 0, 0), 100, 50, 90 ] ];
		local step = function(spot) {
			p.origin = spot;
			::T.sounds.clear();
			W.Step(p, foot);
			return ::T.sounds;
		};
		Check("dry floor", step(Vector(500, 0, 0)).len() == 0);
		Check("beside the short side", step(Vector(1080, 0, 0)).len() == 0);
		local first = step(Vector(1000, 80, 0));
		Check("in it", first.len() == 1 && first[0].volume == W.Volume);
		local last = W.Volume, count = 0;
		while (count < 20) {
			local heard = step(Vector(500, 0, 0));
			if (heard.len() == 0)
				break;
			Check("quieter", heard[0].volume < last);
			last = heard[0].volume;
			count++;
		}
		Check("dries", count == W.Dry);
		Check("a floor above stays dry", step(Vector(1000, 0, 128)).len() == 0);
		::T.trace <- function(t) {
			t.hit = true;
			t.pos = t.end;
			t.plane_normal <- Vector(0, 0, 1);
		};
		p.vel = Vector(250, 0, 0);
		local prints = W.Prints.len();
		step(Vector(1000, 0, 0));
		Check("no print under water", W.Prints.len() == prints);
		for (local i = 0; i < 9; i++)
			step(Vector(500, 0, 0));
		Check("a print a step until dry", W.Prints.len() == prints + W.Dry);
		delete ::T.trace;
		W.Here = here;
	},

	nothing_hides = function() {
		::HyperProps.Shown = null;
		local wall = SpawnEntityFromTable("func_occluder", {}), far = SpawnEntityFromTable("func_lod", {});
		Tick();
		Check("occluder off", wall.inputs.len() == 1 && wall.inputs[0].input == "Deactivate");
		Check("lod stays", NetProps.GetPropFloat(far, "m_fDisappearDist") == ::HyperProps.Always);
		Tick();
		Check("once a map", wall.inputs.len() == 1);
	},

	walls_off_told_to_who_comes = function() {
		local P = ::HyperProps;
		P.Told = {};
		P.Shown = null;
		local wall = SpawnEntityFromTable("func_occluder", {});
		local p = MakePlayer(1);
		Tick();
		P.OnGameEvent_player_spawn({ userid = p.userid });
		Tick(P.TellAfter + 0.1);
		Check("blinks", wall.inputs.top().input == "Activate");
		Tick(P.Blink + 0.05);
		Check("and stays off", wall.inputs.len() == 3 && wall.inputs.top().input == "Deactivate");
		P.OnGameEvent_player_spawn({ userid = p.userid });
		Tick(P.TellAfter + 0.1);
		Check("once per player", wall.inputs.len() == 3);
	},

	hiding_never_lasts = function() {
		local P = ::HyperProps;
		P.CheckAt = P.SoftAt = 0.0;
		P.BlinkAt = null;
		local wall = SpawnEntityFromTable("func_occluder", {}), portal = SpawnEntityFromTable("func_areaportal", {}), can = Ent("prop_physics");
		Tick();
		wall.props.m_bActive <- 1;
		can.props.m_fEffects <- 32;
		wall.inputs.clear();
		Tick(P.CheckEvery + 0.1);
		Check("walls go off again", wall.inputs.len() == 1 && wall.inputs[0].input == "Deactivate");
		Check("portals stay open", portal.inputs.top().input == "Open");
		Check("props are drawn", can.kv.drawn);
	},

	props_are_always_sent = function() {
		local can = Ent("prop_physics"), crate = Ent("prop_physics_respawnable");
		::HyperProps.SoftAt = 0.0;
		Tick();
		Check("both kinds", (can.eflags & 131072) != 0 && (crate.eflags & 131072) != 0);
	},

	dials_show_health_and_ammo = function() {
		local p = MakePlayer(1), gun = Ent("weapon_smg1");
		gun.clip = 45;
		gun.clipMax = 45;
		gun.ammo = [ 4, 9 ];
		p.props.m_hActiveWeapon <- gun;
		p.props.m_iAmmo <- { ["004"] = 225, ["009"] = 3 };
		::HyperDials.NextAt = 0.0;
		Tick();
		local s = ::HyperDials.State[p.entindex()];
		Check("in the second slot", p.props.m_hViewModel1 == s.view);
		Check("the game's own counters hidden", (p.props["m_Local.m_iHideHUD"] & 8) != 0);
		Check("health", Read(s, ::HyperDials.Health, 3) == p.GetHealth().tostring());
		Check("clip", Read(s, ::HyperDials.Ammo, 3) == "45");
		Check("reserve", Read(s, ::HyperDials.Spare, 3) == "225");
		Check("no armour", s.dials[::HyperDials.Suit] == 0);
	},

	dials_leave_the_scope_to_the_game = function() {
		local p = MakePlayer(1);
		p.props.m_iFOV <- 20;
		Tick();
		Check("counters back", (NetProps.GetPropInt(p, "m_Local.m_iHideHUD") & 8) == 0);
		p.props.m_iFOV <- 110;
		::HyperDials.NextAt = 0.0;
		Tick();
		Check("counters gone", (p.props["m_Local.m_iHideHUD"] & 8) != 0);
	},

	dials_fit_the_screen = function() {
		local p = MakePlayer(1);
		Spawn(p);
		Tick();
		local s = ::HyperDials.State[p.entindex()];
		Check("wide by default", s.dials[0] == "16:9");
		::HyperChat.Command(p, "!hud 4:3");
		::HyperDials.NextAt = 0.0;
		Tick();
		Check("narrow", s.dials[0] == "4:3" && s.view.props.m_flPoseParameter0 < 0.1);
		::HyperChat.Command(p, "!hud 7:2");
		Check("unknown refused", ::HyperDials.Shape[p.entindex()] == "4:3" && Has(Said(p), "Usage"));
	},

	greets_once = function() {
		local p = MakePlayer(1);
		p.props.m_szNetworkIDString <- "[U:1:77]";
		::HyperChat.Greet(p);
		Check("told", Has(Said(p), "cl_downloadfilter"));
		::T.prints.clear();
		::HyperChat.Greet(p);
		Check("not again", !Has(Said(p), "cl_downloadfilter"));
	},

	dials_show_the_team = function() {
		::T.cvars.mp_teamplay <- true;
		local p = MakePlayer(1, 0, 0, 2);
		Spawn(p);
		Tick();
		Check("combine", ::HyperDials.State[p.entindex()].dials[::HyperDials.Team] == 1);
		p.team = 3;
		::HyperDials.NextAt = 0.0;
		Tick();
		Check("rebels", ::HyperDials.State[p.entindex()].dials[::HyperDials.Team] == 2);
		Check("no label", ::HyperMotion.SuitMax < 100.0);
	},

	dials_cap_and_blank = function() {
		local s = { view = Ent("predicted_viewmodel"), dials = {} };
		::HyperDials.Digits(s, 2, 3, 1234);
		Check("capped", Read(s, 2, 3) == "999");
		::HyperDials.Digits(s, 2, 3, 0);
		Check("zero is a number", Read(s, 2, 3) == "0");
		::HyperDials.Digits(s, 2, 3, -1);
		Check("blank", Read(s, 2, 3) == "");
	},

	kill_blamed_on_an_icon = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local blame = ::HyperDM.Blame(p, "combine_ball");
		Check("named", blame.kv.classname == "combine_ball");
		Check("reused", ::HyperDM.Blame(p, "combine_ball") == blame);
		blame.valid = false;
		Check("made again", ::HyperDM.Blame(p, "combine_ball").valid);
	},

	feed_has_faces = function() {
		local a = MakePlayer(1, 0, 0, 2), b = MakePlayer(2, 0, 0, 3);
		a.model = "models/police.mdl";
		b.model = "models/humans/group03/male_04.mdl";
		local d = ::HyperDials, first = d.Rows, next = function() { d.NextAt = 0.0; Tick(); };
		d.OnGameEvent_player_death({ userid = 1, attacker = 0, weapon = "world" });
		d.OnGameEvent_player_death({ userid = 2, attacker = 1, weapon = "ar2" });
		next();
		local s = d.State[a.entindex()];
		Check("oldest first, no killer", s.dials[first + 1] == 0 && s.dials[first + 2] == d.Faces.find("police") + 1);
		Check("killer and victim", s.dials[first + 4] == d.Faces.find("police") + 1 && s.dials[first + 5] == d.Faces.find("male_04") + 1);
		Check("moved aside", s.dials[first + 3] > d.Icons.ar2 * d.IconSize / 1000.0 / d.Slide && s.dials[first + 3] < 1.0);
		foreach (i in [ 1, 2, 3, 4 ])
			d.OnGameEvent_player_death({ userid = 1, attacker = 2, weapon = "smg1" });
		Check("as many as the game", d.Feed.len() == d.FeedMost);
		Tick(d.FeedLife + 0.1);
		next();
		Check("gone", d.Feed.len() == 0 && s.dials[first + 2] == 0);
	},

	name_width_counts_letters = function() {
		local d = ::HyperDials;
		Check("wider name", d.Width("MM") > d.Width("ii"));
		Check("one letter of two bytes", fabs(d.Width("\xC3\xA9") - d.OtherLetter * d.NameSize / 1000.0) < 0.01);
		Check("empty", d.Width("") == 0);
	},

	dials_skip_bots_and_leavers = function() {
		local bot = MakePlayer(1), p = MakePlayer(2);
		bot.bot = true;
		::HyperDials.NextAt = 0.0;
		Tick();
		Check("no bot", !(bot.entindex() in ::HyperDials.State));
		local id = p.entindex(), view = ::HyperDials.State[id].view;
		p.valid = false;
		::HyperDials.NextAt = 0.0;
		Tick();
		Check("cleaned up", !view.valid && !(id in ::HyperDials.State));
	},

	unseen_body_box_stays_unseen = function() {
		local entry = Dead(MakePlayer(1));
		entry.handle.props.m_fEffects <- 32;
		::HyperProps.SoftAt = 0.0;
		Tick(::HyperProps.SoftEvery + 0.1);
		Check("left alone", !entry.handle.kv.drawn);
	},

	bug_reports_what_stands_around = function() {
		local p = MakePlayer(1);
		local can = Ent("prop_physics");
		::HyperChat.Command(p, "!bug");
		Check("report written", can.valid);
	},

	shafts_at_windows = function() {
		local map = ::GetMapName;
		::GetMapName <- function() { return "hyper_steamlab1"; };
		::HyperShafts.First = null;
		Tick();
		Tick();
		::GetMapName <- map;
		local count = 0;
		foreach (e in ::T.ents)
			if (e.valid && e.model != null && e.model.find(::HyperShafts.Path) == 0)
				count++;
		Check("one for every window, once", count == ::HyperWindows.steamlab.places.len());
	},

	shots_strike_walls = function() {
		local p = MakePlayer(1, 0, 0, 3);
		local named = @(name) ::T.particles.filter(@(i, e) e.name == name).len();
		::T.particles.clear();
		::T.trace <- function(t) { t.hit = true; t.pos = Vector(100, 0, 0); t.plane_normal <- Vector(-1, 0, 0); t.enthit <- SpawnEntityFromTable("worldspawn", {}); };
		::HyperFx.Fired(p, ::HyperFx.Muzzles.weapon_pistol, "weapon_pistol");
		Check("sparks and smoke", named(::HyperFx.Spark) == 1 && named(::HyperFx.Smoke) == 1);
		::HyperFx.Fired(p, ::HyperFx.Muzzles.weapon_shotgun, "weapon_shotgun");
		Check("no guess for pellets", named(::HyperFx.Spark) == 1);
		::T.trace = null;
	},

	skins_by_team = function() {
		local names = ::HyperSkins.Names;
		Check("two for each", names[2].len() == 2 && names[3].len() == 2 && ::HyperSkins.All().len() == 4);
		foreach (name in ::HyperSkins.All())
			Check(name + " has a body and an outline", ::HyperCorpse.Models.find(name) != null && ::HyperClarity.Shapes.find(name) != null);
	},

	rain_on_overwatch_only = function() {
		local map = ::GetMapName, showers = @() ::T.ents.filter(@(i, e) e.valid && e.cls == "info_particle_system").len();
		::HyperRain.First = null;
		local before = showers();
		::HyperRain.Tick(0.0);
		Check("dry elsewhere", showers() == before);
		::GetMapName <- function() { return "hyper_overwatch1"; };
		::HyperRain.Tick(0.0);
		::HyperRain.Tick(1.0);
		::GetMapName <- map;
		Check("one on every square, once", showers() == before + ::HyperShowers.overwatch.len());
	},

	sign_on_known_maps = function() {
		local map = ::GetMapName, signs = @() ::T.ents.filter(@(i, e) e.valid && e.cls == "prop_dynamic" && ("targetname" in e.kv) && e.kv.targetname == "hyperdm_sign").len();
		::HyperSign.Start();
		Check("none on an unknown map", signs() == 0);
		::GetMapName <- function() { return "hyper_overwatch4"; };
		::HyperSign.Start();
		::GetMapName <- map;
		Check("one on overwatch", signs() == 1);
	},

	shafts_skip_other_maps = function() {
		local map = ::GetMapName;
		::GetMapName <- function() { return "dm_other"; };
		::HyperShafts.First = null;
		Tick();
		::GetMapName <- map;
		Check("nothing placed", ::HyperShafts.First == null);
	},

	look_applies_grade_and_bloom = function() {
		Tick();
		local cc = ::HyperLook.Base;
		Check("grade spawned", cc != null && cc.kv.filename == "materials/correction/" + ::HyperLook.Grade + ".raw");
		Check("grade enabled", cc.inputs.top().input == "Enable");
		local tm = ::HyperLook.Tonemap;
		Check("bloom set", tm.inputs[0].input == "SetBloomScale" && tm.inputs[0].param == ::HyperLook.Bloom.tostring());
		Tick(1.0);
		local grades = 0;
		foreach (e in ::T.ents)
			if (e.cls == "color_correction" && e.valid)
				grades++;
		Check("spawned once", grades == 1);
	},

	no_bonus_on_kill_or_mate = function() {
		::T.cvars.mp_teamplay <- true;
		local a = MakePlayer(1, 0, 0, 2);
		local mate = MakePlayer(2, 0, 0, 2);
		a.props.m_hActiveWeapon <- Ent("weapon_stunstick");
		Spawn(mate);
		Fire("player_hurt", { userid = 2, attacker = 1, health = 60 });
		Check("mate spared", mate.damage.len() == 0);
		local enemy = MakePlayer(3, 0, 0, 3);
		Spawn(enemy);
		Fire("player_hurt", { userid = 3, attacker = 1, health = 0 });
		Check("no bonus on a dead target", enemy.damage.len() == 0);
	}
});
