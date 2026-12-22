dofile("mock.nut");
dofile("../addon/scripts/vscripts/hyperdm.nut");

local K = getconsttable().HyperKey;
local D = getconsttable().HyperDmg;

::Resets <- [ function() {
	::HyperDM.Userids.clear();
	::HyperDM.Texts.clear();
	::HyperDM.Health.clear();
	::HyperLook.Base = null;
	::HyperLook.Overlay = null;
	::HyperLook.Tonemap = null;
	::HyperDM.LastHurt = null;
	::HyperBots.Named.clear();
	::HyperBots.Next = 0;
	::HyperBots.LabelAt = 0.0;
	::HyperBots.Quota = 0;
	::HyperBots.RampAt = 0.0;
	::HyperSpawn.Pending.clear();
	::HyperSpawn.Guarded.clear();
	::HyperFeedback.Dealt.clear();
	::HyperFeedback.HitAt.clear();
	foreach (t in [ ::HyperChat.Fov, ::HyperChat.Model, ::HyperChat.Seen, ::HyperChat.Deaths, ::HyperChat.Rtv ])
		t.clear();
	::HyperChat.Vote = null;
	::HyperClarity.Seen.clear();
	::HyperClarity.Marked.clear();
	::HyperClarity.ScanAt = 0.0;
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

function Sounds(p, sound) {
	local n = 0;
	foreach (s in ::T.sounds)
		if (s.ent == p && s.sound == sound)
			n++;
	return n;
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
		foreach (id in [ "bots", "spawn", "feedback", "chat", "clarity", "balance", "look" ])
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
		Check("first bot", ::HyperBots.Quota == 1);
		Tick(1.0);
		Check("not yet", ::HyperBots.Quota == 1);
		for (local i = 0; i < 20; i++)
			Tick(::HyperBots.RampEvery);
		Check("up to the fill", ::HyperBots.Quota == ::HyperBots.Fill);
		Fire("player_disconnect", { userid = 1 });
		Check("back to empty when the last human leaves", ::HyperBots.Quota == 0 && ::T.console.top() == "hl2mp_bot_quota 0");
	},

	bots_wait_for_humans = function() {
		local bot = MakePlayer(1, 0, 0, 2, true);
		Tick();
		Tick(::HyperBots.RampEvery + 1.0);
		Check("no ramp without humans", ::HyperBots.Quota == 0);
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
		Check("recap names killer", Has(recap, "Killed by player1 with SMG"));
		Check("recap health and dealt", Has(recap, "They had 70 health") && Has(recap, "You dealt 30"));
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

	dealt_resets_each_life = function() {
		local a = MakePlayer(1);
		local v = MakePlayer(2);
		Spawn(a);
		Spawn(v);
		Fire("player_hurt", { userid = 1, attacker = 2, health = 50 });
		Spawn(v);
		Fire("player_death", { userid = 2, attacker = 1, weapon = "pistol" });
		Check("dealt cleared on respawn", Has(Texts(v), "You dealt 0"));
	},

	fov_command = function() {
		local p = MakePlayer(1);
		Fire("player_say", { userid = 1, text = "!fov 100" });
		Check("fov set", p.props.m_iDefaultFOV == 100);
		Fire("player_say", { userid = 1, text = "!fov 150" });
		Check("fov clamped out", p.props.m_iDefaultFOV == 100 && Has(Said(p), "between"));
		p.props.m_iDefaultFOV = 90;
		Spawn(p);
		Check("fov kept across respawn", p.props.m_iDefaultFOV == 100);
	},

	model_command = function() {
		::T.cvars.mp_teamplay <- true;
		local p = MakePlayer(1, 0, 0, 3);
		Fire("player_say", { userid = 1, text = "!model combine_soldier" });
		Check("other team model refused", p.model == "" && Has(Said(p), "Unknown model"));
		Fire("player_say", { userid = 1, text = "!model female_02" });
		Check("own team model", p.model == "models/humans/group03/female_02.mdl");
		Fire("player_say", { userid = 1, text = "!model list" });
		Check("list", Has(Said(p), "male_01"));
	},

	map_vote = function() {
		local a = MakePlayer(1);
		local b = MakePlayer(2);
		local bot = MakePlayer(3, 0, 0, 0, true);
		Fire("player_say", { userid = 1, text = "!rtv" });
		Check("vote started at half the humans", ::HyperChat.Vote != null);
		Fire("player_say", { userid = 1, text = "2" });
		Fire("player_say", { userid = 2, text = "2" });
		Fire("player_say", { userid = 3, text = "1" });
		Tick(::HyperChat.VoteTime + 0.1);
		Check("changelevel to the winner", ::T.console.find("changelevel " + ::HyperChat.Maps[1]) != null);
		Check("vote closed", ::HyperChat.Vote == null);
	},

	rtv_needs_half = function() {
		local a = MakePlayer(1);
		local b = MakePlayer(2);
		local c = MakePlayer(3);
		Fire("player_say", { userid = 1, text = "!rtv" });
		Check("one of three not enough", ::HyperChat.Vote == null);
		Fire("player_say", { userid = 1, text = "!rtv" });
		Check("same player twice still not enough", ::HyperChat.Vote == null);
		Fire("player_say", { userid = 2, text = "!rtv" });
		Check("two of three starts", ::HyperChat.Vote != null);
	},

	welcome_once_and_tips = function() {
		local p = MakePlayer(1, 0, 0, 2);
		::T.clientCvars[p.entindex() + ":fps_max"] <- "1000";
		Spawn(p);
		Spawn(p);
		local welcomes = 0;
		foreach (t in Texts(p))
			if (t.find("Hyper Deathmatch") != null)
				welcomes++;
		Check("welcome once", welcomes == 1);
		Check("fps warned", Has(Said(p), "fps_max"));
		Fire("player_death", { userid = 1, attacker = 1, weapon = "world" });
		Check("first tip", Has(Texts(p), ::HyperChat.Tips[0]));
	},

	projectile_trails = function() {
		local bolt = Ent("crossbow_bolt");
		Tick();
		Tick(1.0);
		local trails = 0;
		foreach (e in ::T.ents)
			if (e.cls == "env_spritetrail")
				trails++;
		Check("one trail", trails == 1);
		bolt.valid = false;
		Tick(1.0);
		Check("forgotten", ::HyperClarity.Seen.len() == 0);
	},

	team_markers = function() {
		local p = MakePlayer(1, 0, 0, 2);
		Tick();
		Check("no markers in ffa", ::HyperClarity.Marked.len() == 0);
		::T.cvars.mp_teamplay <- true;
		Tick(1.0);
		Check("marked in tdm", ::HyperClarity.Marked.len() == 1);
		local sprite = ::HyperClarity.Marked[p.entindex()].sprite;
		Check("team colour", sprite.kv.rendercolor == ::HyperClarity.TeamColors[2]);
		Check("parented", sprite.inputs[0].input == "SetParent");
		p.alive = false;
		Fire("player_death", { userid = 1 });
		Check("removed on death", !sprite.IsValid() && ::HyperClarity.Marked.len() == 0);
	},

	stunstick_bonus = function() {
		local a = MakePlayer(1, 0, 0, 2);
		local v = MakePlayer(2, 0, 0, 3);
		local stick = Ent("weapon_stunstick");
		a.props.m_hActiveWeapon <- stick;
		Spawn(v);
		Fire("player_hurt", { userid = 2, attacker = 1, health = 60 });
		Check("bonus added", v.damage.len() == 1 && v.damage[0].amount == 10);
		local bar = Ent("weapon_crowbar");
		a.props.m_hActiveWeapon = bar;
		Fire("player_hurt", { userid = 2, attacker = 1, health = 35 });
		Check("no crowbar bonus", v.damage.len() == 1);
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

	look_event_overlay = function() {
		::HyperLook.Event("hyperdm_blackout");
		local first = ::HyperLook.Overlay;
		Check("overlay on", first != null && first.kv.filename == "materials/correction/hyperdm_blackout.raw");
		::HyperLook.Event(null);
		Check("overlay faded out", first.inputs.top().input == "Disable" && ::HyperLook.Overlay == null);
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
