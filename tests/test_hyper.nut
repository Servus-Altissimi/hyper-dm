dofile("mock.nut");
dofile("../addon/scripts/vscripts/hyperdm.nut");

local K = getconsttable().HyperKey;
local M = getconsttable().HyperMask;

::Resets <- [ function() {
	::HyperDM.Userids.clear();
	::HyperDM.Texts.clear();
	::HyperDM.Health.clear();
	::HyperDM.LastHurt = null;
	::HyperDM.LastTick = 0.0;
	::HyperSpawn.Pending.clear();
	::HyperSpawn.Guarded.clear();
	::HyperFx.Tracked.clear();
	::HyperClarity.Marked.clear();
	::HyperMatter.State.clear();
	::HyperStatue.Standing.clear();
	::HyperStatue.Ray.Firing = false;
	::HyperStatue.Ray.Burnt.clear();
	::HyperMatter.Blocks.clear();
	::HyperMatter.Structures.clear();
	::HyperHud.NextAt = 0.0;
	::HyperHud.State.clear();
	::HyperLoot.Equip = null;
	::HyperLoot.Due.clear();
	::HyperLoot.Offered.clear();
	::HyperLoot.Stations.clear();
	foreach (k in [ "SettleAt", "HealAt", "ChargeAt" ])
		::HyperLoot[k] = 0.0;
	::HyperSupply.Phase = "done";
	::HyperSupply.At = 0.0;
	::HyperDeath.Dead.clear();
	::T.world <- null;
	::HyperGrav.State.clear();
	::HyperGluon.Burnt.clear();
	::HyperGluon.Parts = null;
	::HyperGluon.Firing = ::HyperGluon.Humming = ::HyperGluon.Dry = false;
	::HyperPrize.Kind = "tau";
	foreach (k in [ "Home", "Holder", "Item", "Ground", "Gun" ])
		::HyperPrize[k] = null;
	::HyperPrize.Eyes.clear();
	::HyperPrize.ArmAt = ::HyperPrize.Look.at = 0.0;
	::HyperAk.Hands.clear();
	::HyperThrough.Hands.clear();
	::HyperClarity.Scoped.clear();
	::HyperGluon.Beyond = null;
	::HyperPortal.Seen.live = null;
	::HyperPortal.Seen.at = 0.0;
	::HyperTau.ChargedAt = -1.0;
	::HyperTau.ShotAt = ::HyperTau.UsedAt = 0.0;
	::HyperClarity.Wanted = null;
	::HyperPortal.Portals[0] = ::HyperPortal.Portals[1] = null;
	::HyperPortal.Passed.clear();
	::HyperPortal.Speeds.clear();
	::HyperPortal.Steered.clear();
	::HyperPortal.Lags.clear();
	::HyperPortal.ShotAt = -1.0;
	::HyperPortal.Held = 0;
	::HyperProps.NextThrow.clear();
	::HyperProps.ThrowAt = ::HyperProps.SoftAt = 0.0;
	::HyperProps.Known.clear();
	::HyperStick.Held.clear();
	::HyperStick.Ready.clear();
	::HyperSound.At = 0.0;
	::HyperSound.Said = 0;
	::HyperSound.Themed = false;
	::HyperSound.Beats.clear();
	::HyperChat.Client = null;
	::HyperChat.Moved.clear();
	::HyperBalance.Rockets.clear();
	::HyperBalance.Drawn.clear();
	::HyperDraw.Wanted.clear();
	::HyperCorpse.Bodies.clear();
	::HyperCorpse.SweepAt = 0.0;
	::HyperMotion.Tracked.clear();
	::HyperMotion.Blasts.clear();
	::HyperDash.State.clear();
	::HyperWin.Winner = ::HyperWin.View = null;
	::HyperWin.Done = false;
	::HyperWin.NextAt = ::HyperWin.CheckAt = 0.0;
	::HyperPortal.CheckAt = 1e9;
	::HyperLoot.Falling.clear();
	::HyperPrize.Taken.clear();
	::HyperBalance.Waits.clear();
	::HyperWin.Cameras.clear();
	::HyperClarity.ScanAt = 0.0;
} ];

function Scores(combine, rebels) {
	::T.cvars.mp_teamplay <- true;
	foreach (team, score in { [2] = combine, [3] = rebels }) {
		local t = Ent("team_manager");
		t.props.m_iTeamNum <- team;
		t.props.m_iScore <- score;
	}
}

function Count(cls) {
	local n = 0;
	foreach (e in ::T.ents)
		if (e.cls == cls && e.valid)
			n++;
	return n;
}

function Sounds(p, sound) {
	return ::T.sounds.filter(@(i, s) s.ent == p && s.sound == sound).len();
}

function Carry(p, kind) {
	::HyperPrize.Kind = kind;
	::HyperPrize.Take(p);
	local cls = ::HyperPrize.Weapon;
	Give(p, cls);
	Hold(p, cls);
	local gun = p.props.m_hActiveWeapon;
	gun.owner = p;
	::HyperPrize.Gun = gun;
	return gun;
}

// A shot along the x axis ends at a wall at 400, one down the y axis at a player.
function Beyond(who) {
	::T.trace <- function(t) {
		local way = t.end - t.start;
		way.Norm();
		if (way.x > 0.9) {
			t.hit = true;
			t.pos = t.start + way * ((400.0 - t.start.x) / way.x);
			t.plane_normal <- Vector(-1, 0, 0);
		}
		else if (way.y < -0.9) {
			t.hit = true;
			t.pos = t.start + way * ((200.0 - t.start.y) / way.y);
			t.enthit <- who;
		}
	};
}

// Taps the given keys one after another, each let go again.
function Tap(p, keys, gap = 0.1) {
	foreach (key in keys) {
		p.props.m_nButtons = key;
		Tick();
		p.props.m_nButtons = 0;
		Tick(gap);
	}
}

// A flat wall across the x axis.
function Wall(x) {
	::T.trace <- function(t) {
		local way = t.end.x - t.start.x;
		local share = way == 0.0 ? -1.0 : (x - t.start.x) / way;
		if (share < 0.0 || share > 1.0 || way < 0.0)
			return;
		t.hit = true;
		t.fraction = share;
		t.pos = t.start + (t.end - t.start) * share;
		t.plane_normal <- Vector(-1, 0, 0);
	};
}

function Pair(a, na, b, nb) {
	::HyperPortal.Open(0, a, na, ::HyperPortal.Up(na, Vector(1, 0, 0)));
	::HyperPortal.Open(1, b, nb, ::HyperPortal.Up(nb, Vector(1, 0, 0)));
}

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

function Give(p, cls) {
	local w = Ent(cls);
	w.owner = p;
	p.kids.append(w);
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
		if (t.mask == M.BRUSH && (t.end - t.start).Length() < ::HyperMatter.BuildRange - 1.0) {
			if ("world" in ::T && ::T.world != null)
				::T.world(t);
			return;
		}
		t.hit = true;
		t.pos = pos;
		t.enthit <- ent;
		t.plane_normal <- normal == null ? Vector(-1, 0, 0) : normal;
	};
}

function Blocks() {
	return ::HyperMatter.Blocks.len();
}

function Row(p, st, x, rooted = false) {
	local s = ::HyperMatter.StateOf(p);
	return ::HyperMatter.Place(p, s, st, Vector(x, 500, 0), Vector(0, 0, 1), Vector(1, 0, 0), rooted, ::T.now);
}

function Strip(p, count) {
	local st = ::HyperMatter.NewStructure(p, ::T.now);
	for (local i = 0; i < count; i++)
		Row(p, st, i * ::HyperMatter.Step, i == 0);
	return st;
}

function Live(st) {
	local n = 0;
	foreach (b in st.blocks)
		if (b != null && b.ent.IsValid() && !b.loose)
			n++;
	return n;
}

function Surfer(p, prev) {
	local M = ::HyperMatter;
	local s = M.StateOf(p);
	local st = M.NewStructure(p, ::T.now);
	local ground = Row(p, st, 2000, true);
	s.mode = "build";
	s.structure = st.id;
	s.prev = prev;
	s.right = Vector(0, -1, 0);
	p.props.m_hGroundEntity <- ground;
	return st;
}

Run({
	hyper_features_registered = function() {
		local ids = [];
		foreach (f in ::HyperDM.Features)
			ids.append(f.Id);
		foreach (id in [ "matter", "grav", "motion", "loot", "supply", "death", "props" ])
			Check("registered " + id, ids.find(id) != null);
	},

	every_team_gets_both_melee = function() {
		local rebel = MakePlayer(1, 0, 0, 3);
		local combine = MakePlayer(2, 0, 0, 2);
		local watcher = MakePlayer(3, 0, 0, 1);
		foreach (p in [ rebel, combine, watcher ])
			Spawn(p);
		local equip = ::HyperLoot.Equip;
		Check("equip kit", equip.kv.weapon_stunstick == 1 && equip.kv.weapon_crowbar == 1 && equip.kv.spawnflags == 1);
		local used = 0;
		foreach (f in ::T.fired)
			if (f.input == "Use" && f.ent == equip)
				used++;
		Check("both teams armed, spectators not", used == 2);
		Check("one equip entity", Count("game_player_equip") == 1);
	},

	matter_needs_the_gun = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		Hold(p, "weapon_smg1");
		AimAt(Vector(300, 0, 0), null, Vector(0, 0, 1));
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("no matter without the gun", Blocks() == 0);
	},

	matter_starts_on_a_surface = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		AimAt(Vector(300, 0, 0), null, Vector(0, 0, 1));
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		local s = ::HyperMatter.StateOf(p);
		Check("first row", Blocks() == 1);
		Check("building", s.mode == "build" && s.structure in ::HyperMatter.Structures);
		local block = null;
		foreach (id, b in ::HyperMatter.Blocks)
			block = b;
		Check("rooted", block.rooted);
		Check("lies flat on the floor", fabs(block.ent.kv.angles.x + 90.0) < 0.1);
		Check("beam on", s.beam.beam.inputs.top().input == "TurnOn");
		Check("charge shown", p.props.m_hActiveWeapon.clip == (::HyperMatter.Pool - 1) * 100 / ::HyperMatter.Pool);
		Check("pool spent", ::HyperMatter.Free(s) == ::HyperMatter.Pool - 1);
	},

	matter_paints_a_ribbon = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		p.angles = QAngle(12.04, 0, 0);
		AimAt(Vector(300, 0, 0), null, Vector(0, 0, 1));
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		local s = ::HyperMatter.StateOf(p);
		local start = s.prev;
		p.angles = QAngle(12.04, 30, 0);
		Tick();
		local swept = Blocks();
		Check("rows fill the sweep", swept >= 4 && swept <= ::HyperMatter.RowsPerTick + 1);
		local st = ::HyperMatter.Structures[s.structure];
		Check("chunks take turns", st.blocks[1].ent.model != st.blocks[2].ent.model);
		Check("a jump adds no height", fabs(s.prev.z - start.z) < 0.01);
		Tick();
		Check("steady aim settles", Blocks() <= swept + 2);
		p.props.m_nButtons = 0;
		Tick();
		Check("release ends the ribbon", s.mode == "none");
	},

	matter_surf_ramp_is_limited = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		local s = ::HyperMatter.StateOf(p);
		Surfer(p, Vector(60, 0, 0));
		p.angles = QAngle(-20, 0, 0);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		local rise = s.prev.z / (s.prev.x - 60.0);
		Check("climbs at the slope limit", fabs(rise - tan(::HyperMatter.UpSlope * 0.0174533)) < 0.01);
		Check("ahead of the surfer", s.prev.x > 60.0);
	},

	matter_surf_ducks_the_ceiling = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		local s = ::HyperMatter.StateOf(p);
		Surfer(p, Vector(60, 0, 0));
		AimAt(Vector(500, 0, 500));
		::T.world <- function(t) {
			if (fabs(t.end.z - t.start.z - ::HyperMatter.Headroom) < 0.01) {
				t.hit = true;
				t.fraction = 0.5;
				t.pos = t.start + Vector(0, 0, 64);
				t.enthit <- null;
			}
		};
		p.angles = QAngle(-20, 0, 0);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		::T.world = null;
		Check("bends down under a ceiling", s.prev.z < 0.0);
	},

	matter_surf_waits_for_the_rider = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		local s = ::HyperMatter.StateOf(p);
		Surfer(p, Vector(400, 0, 0));
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("edge holds until the rider closes in", Blocks() == 1);
	},

	matter_recycles_while_surfing = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		local s = ::HyperMatter.StateOf(p);
		local old = Strip(p, ::HyperMatter.Pool - 2);
		local first = old.blocks[0].ent;
		Surfer(p, Vector(60, 0, 0));
		p.angles = QAngle(-5, 0, 0);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("oldest row recycled", !first.IsValid());
		Check("pool kept a reserve", ::HyperMatter.Free(s) >= ::HyperMatter.Reserve - 1);
		Check("still building", s.mode == "build");
	},

	matter_melts_oldest_when_low = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		local s = ::HyperMatter.StateOf(p);
		local old = Strip(p, ::HyperMatter.Pool - 1);
		AimAt(Vector(300, 0, 0), null, Vector(0, 0, 1));
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("oldest melting", old.melting);
		Check("new row placed", s.mode == "build" && Live(::HyperMatter.Structures[s.structure]) == 1);
		p.props.m_nButtons = 0;
		Wait(::HyperMatter.MeltTime + 0.2);
		Check("melted away", Live(old) == 0);
	},

	matter_runs_out = function() {
		local p = MakePlayer(1);
		Carry(p, "matter");
		local s = ::HyperMatter.StateOf(p);
		local st = Strip(p, ::HyperMatter.Pool);
		s.mode = "build";
		s.structure = st.id;
		s.prev = Vector(0, 0, 0);
		s.dist = 300.0;
		s.right = Vector(0, -1, 0);
		p.angles = QAngle(0, 90, 0);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("out of matter", s.mode == "none" && s.debounce);
		Check("click", ::T.sounds.top().sound == ::HyperMatter.Sounds.Empty);
		Check("pool not exceeded", Blocks() == ::HyperMatter.Pool);
	},

	matter_breaks_and_loose_parts_fall = function() {
		local p = MakePlayer(1);
		local st = Strip(p, 5);
		local b = clone st.blocks;
		b[2].ent.health = 100000 - ::HyperMatter.Health;
		::HyperMatter.Hit(b[2].ent);
		Check("broken row gone", !b[2].ent.IsValid());
		Check("rooted side stands", b[0].ent.IsValid() && !b[0].loose && !b[1].loose);
		Check("cut side falls", b[3].loose && b[4].loose && b[4].ent.inputs.top().input == "EnableMotion");
		Check("falling matter frees the pool", ::HyperMatter.Free(::HyperMatter.StateOf(p)) == ::HyperMatter.Pool - 2);
		Wait(::HyperMatter.LooseLife + 0.2);
		Check("debris cleared", !b[3].ent.IsValid());
	},

	matter_lone_row_vanishes = function() {
		local p = MakePlayer(1);
		local st = Strip(p, 3);
		local b = clone st.blocks;
		b[1].ent.health = 100000 - ::HyperMatter.Health;
		::HyperMatter.Hit(b[1].ent);
		Check("single cut row vanishes", !b[2].ent.IsValid());
		Check("clients make the splinters", b[2].ent.inputs.top().input == "Break");
	},

	matter_chips_under_fire = function() {
		local p = MakePlayer(1);
		local st = Strip(p, 1);
		local ent = st.blocks[0].ent;
		ent.health = 100000 - 11;
		::HyperMatter.Hit(ent);
		Check("one SMG round chips", ::HyperMatter.Blocks[ent.entindex()].hp == ::HyperMatter.Health - 11);
		ent.health = 100000 - 22;
		::HyperMatter.Hit(ent);
		Check("the second breaks", !ent.IsValid());
	},

	matter_outlives_its_owner = function() {
		local p = MakePlayer(1);
		local other = MakePlayer(2);
		local st = Strip(p, 3);
		local b = clone st.blocks;
		p.valid = false;
		::HyperMatter.Break(b[2], true);
		Check("breaks", !b[2].ent.IsValid());
		Wait(::HyperMatter.Life + 0.2);
		Check("the rest goes", Blocks() == 0);
	},

	falling_matter_breaks_too = function() {
		local p = MakePlayer(1);
		local st = Strip(p, 5);
		local b = clone st.blocks;
		b[2].ent.health = 100000 - ::HyperMatter.Health;
		::HyperMatter.Hit(b[2].ent);
		b[4].ent.health = 100000 - ::HyperMatter.Health;
		::HyperMatter.Hit(b[4].ent);
		Check("shot in the air", !b[4].ent.IsValid() && b[3].ent.IsValid());
	},

	matter_lifetime = function() {
		local p = MakePlayer(1);
		local st = Strip(p, 3);
		local M = ::HyperMatter;
		local ent = st.blocks[2].ent;
		Check("starts hot", ent.GetSkin() == M.Look.hot + 1);
		Wait(M.Hot + 0.1);
		Check("cools", ent.GetSkin() == M.Look.live + 1);
		Wait(M.Life - M.Burnt - M.Hot);
		Check("burns out before the end", ent.GetSkin() == M.Look.spent + 1);
		Wait(M.Burnt + 0.1);
		Check("gone", Blocks() == 0 && Count("env_explosion") == 0);
	},

	grav_takes_a_body_beside_the_crosshair = function() {
		local p = MakePlayer(1);
		local dead = MakePlayer(2);
		dead.model = "models/humans/group03/male_07.mdl";
		dead.props.m_hRagdoll <- SpawnEntityFromTable("hl2mp_ragdoll", {});
		local box = ::HyperCorpse.Make(dead).handle;
		Hold(p, "weapon_physcannon");
		local gun = p.props.m_hActiveWeapon;
		box.origin = Vector(150, 50, 40);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("brought before the gun", box.origin.y == 0.0 && box.origin.x > 0.0 && box.origin.x < 100.0);
		Check("button held", (p.props.m_afButtonForced & K.ATTACK2) != 0);
		p.props.m_nButtons = 0;
		gun.props.m_hAttachedObject <- box;
		Tick();
		Check("button let go once it is held", (p.props.m_afButtonForced & K.ATTACK2) == 0);
		p.props.m_nButtons = K.ATTACK2;
		gun.props.m_hAttachedObject = null;
		box.origin = Vector(150, 50, 40);
		Tick();
		Check("letting go does not grab it again", box.origin.y == 50.0);
		p.props.m_nButtons = 0;
		Tick();
		box.origin = Vector(150, 200, 40);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("not from far beside", box.origin.y == 200.0 && (p.props.m_afButtonForced & K.ATTACK2) == 0);
	},

	grav_takes_back_a_slipped_body = function() {
		local p = MakePlayer(1);
		local dead = MakePlayer(2);
		dead.model = "models/humans/group03/male_07.mdl";
		dead.props.m_hRagdoll <- SpawnEntityFromTable("hl2mp_ragdoll", {});
		local entry = ::HyperCorpse.Make(dead), box = entry.handle;
		Hold(p, "weapon_physcannon");
		local gun = p.props.m_hActiveWeapon;
		local carry = function() {
			p.props.m_nButtons = 0;
			gun.props.m_hAttachedObject <- box;
			::HyperCorpse.Grab(box);
			Tick();
			gun.props.m_hAttachedObject = null;
			box.origin = Vector(150, 200, 40);
		};
		carry();
		Tick(0.3);
		Check("waits for the game to tell", box.origin.y == 200.0);
		::HyperCorpse.Drop(box);
		Check("stays limp", box.kv.drawn && entry.slipped);
		Tick();
		Check("back before the gun", box.origin.y == 0.0);
		carry();
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		::HyperCorpse.Drop(box);
		Check("laid down when let go", !box.kv.drawn);
		Tick();
		Check("and left there", box.origin.y == 200.0);
	},

	grav_leaves_matter_alone = function() {
		local p = MakePlayer(1);
		local st = Strip(p, 3);
		local ent = st.blocks[2].ent;
		Check("marked for the engine", (ent.eflags & 1073741824) != 0);
		Hold(p, "weapon_physcannon");
		AimAt(Vector(100, 0, 0), ent);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("stays put", ent.inputs.len() == 0 && !st.blocks[2].loose);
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

	prize_is_picked_up_and_dropped = function() {
		local P = ::HyperPrize;
		local a = MakePlayer(1, 500, 0, 2);
		local b = MakePlayer(2, 900, 0, 3);
		::T.cvars.mp_teamplay <- true;
		a.model = b.model = "models/police.mdl";
		P.Home = Vector(0, 0, 0);
		P.Place(P.Home);
		Tick();
		Check("waits", P.Holder == null && P.Item != null);
		a.SetAbsOrigin(Vector(20, 0, 0));
		Tick();
		Check("taken", P.Holder == a && P.Item == null && Count("prop_dynamic_override") == 0);
		Give(a, P.Weapon);
		Tick();
		Check("eyes glow", P.Eyes.len() == 2);
		Check("armed", P.Is(P.Gun));
		Check("outline for both teams", ::HyperClarity.Skin(a) == ::HyperClarity.GoldSkin && ::HyperClarity.Skin(b) != ::HyperClarity.GoldSkin);
		AimAt(Vector(20, 0, 0));
		a.alive = false;
		Fire("player_death", { userid = 1, attacker = 2 });
		Check("left where they died", P.Holder == null && P.Item.floor.x == 20.0 && ::HyperClarity.Wanted == null);
		Tick();
		Check("the killer has to fetch it", P.Holder == null);
		b.SetAbsOrigin(Vector(0, 20, 0));
		Tick();
		Check("next one takes it", P.Holder == b);
	},

	prize_fills_health_and_shield = function() {
		local P = ::HyperPrize, p = MakePlayer(1, 0, 0, 2), strong = MakePlayer(2, 900, 0, 3);
		p.SetHealth(15);
		NetProps.SetPropInt(p, "m_ArmorValue", 30);
		P.Kind = "tau";
		P.Take(p);
		Check("filled", p.GetHealth() == 100 && NetProps.GetPropInt(p, "m_ArmorValue") == 100);
		strong.SetHealth(130);
		P.Take(strong);
		Check("never less", strong.GetHealth() == 130);
	},

	prize_goes_back_when_ignored = function() {
		local P = ::HyperPrize;
		MakePlayer(1, 5000, 0, 2);
		P.Home = Vector(300, 0, 0);
		P.Place(Vector(0, 0, 0));
		Wait(P.Stay + 0.5);
		Check("home", P.Item != null && P.Item.floor.x == 300.0);
		Check("only one", Count("prop_dynamic_override") == P.Item.ents.len() - 1);
	},

	prize_comes_once = function() {
		local P = ::HyperPrize;
		P.Arrive(Vector(0, 0, 0), 0.0);
		local gun = P.Item.gun;
		P.Arrive(Vector(900, 0, 0), 0.0);
		Check("first canister only", P.Item.gun == gun);
	},

	builders_are_not_for_bots = function() {
		local P = ::HyperPrize;
		local bot = MakePlayer(1, 0, 0, 2);
		bot.bot = true;
		P.Kind = "portal";
		P.Place(Vector(0, 0, 0));
		Tick();
		Check("left for a person", P.Holder == null && P.Item != null);
	},

	every_kind_is_drawn = function() {
		local P = ::HyperPrize;
		local seen = {};
		local draw = getroottable().RandomInt;
		for (local i = 0; i < P.Kinds.len(); i++) {
			getroottable().RandomInt <- @(a, b) i;
			P.Start();
			seen[P.Kind] <- true;
		}
		getroottable().RandomInt <- draw;
		Check("four guns", seen.len() == 4 && "tau" in seen && "gluon" in seen && "matter" in seen && "portal" in seen);
	},

	portals_open_and_close = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 0, 0, 2);
		Wall(400.0);
		Carry(p, "portal");
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("blue on the wall", O.Portals[0] != null && O.Portals[1] == null && fabs(O.Portals[0].pos.x - 400.0) < 0.1);
		Check("shut until there are two", O.Portals[0].ent.kv.skin == 2);
		p.props.m_nButtons = 0;
		Tick(0.3);
		p.angles = QAngle(0, 30, 0);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("orange as well", O.Portals[1] != null && O.Portals[0].ent.kv.skin == 0 && O.Portals[1].ent.kv.skin == 1);
		p.props.m_nButtons = K.RELOAD;
		Tick();
		Check("reload closes both", O.Portals[0] == null && O.Portals[1] == null);
	},

	portal_shot_sends_players = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 0, 0, 2);
		local foe = MakePlayer(2, 200, 0, 3);
		Carry(p, "portal");
		local shoot = function(key) {
			foe.origin = Vector(200, 0, 0);
			::T.trace <- function(t) {
				if (t.start.x == 0.0 && t.start.y == 0.0 && t.mask != M.BRUSH) {
					t.hit = true;
					t.pos = Vector(184, 0, 60);
					t.enthit <- foe;
				}
			};
			p.props.m_nButtons = key;
			Tick();
			p.props.m_nButtons = 0;
			Tick(0.3);
		};
		local point = SpawnEntityFromTable("info_player_rebel", { origin = Vector(0, -700, 0) });
		shoot(K.ATTACK);
		Check("to a spawn without portals", foe.origin.y == -700.0 && O.Portals[0] == null);
		O.Open(0, Vector(400, 0, 56), Vector(-1, 0, 0), Vector(0, 0, 1));
		shoot(K.ATTACK);
		Check("out of the only one", foe.origin.x > 370.0 && foe.origin.x < 390.0);
		O.Open(1, Vector(0, 900, 56), Vector(0, -1, 0), Vector(0, 0, 1));
		shoot(K.ATTACK);
		Check("blue leads to orange", foe.origin.y > 870.0 && foe.origin.y < 890.0 && fabs(foe.angles.y + 90.0) < 1.0);
		shoot(K.ATTACK2);
		Check("orange leads to blue", foe.origin.x > 370.0 && foe.origin.x < 390.0);
		Check("portals stay", O.Portals[0].pos.x == 400.0 && O.Portals[1].pos.y == 900.0);
	},

	fallen_things_come_back = function() {
		local spawn = Ent("info_player_deathmatch");
		spawn.SetAbsOrigin(Vector(0, 0, 0));
		local gun = Ent("weapon_357");
		gun.SetAbsOrigin(Vector(100, 0, 10));
		::HyperLoot.Rescue();
		gun.SetAbsOrigin(Vector(100, 0, -9000));
		::HyperLoot.Rescue();
		Check("back where it lay", (gun.GetOrigin() - Vector(100, 0, 26)).Length() < 1.0);
	},

	unnamed_fog_returns = function() {
		local fog = Ent("env_fog_controller");
		fog.kv.targetname <- "";
		Check("fog gets a name", ::HyperDeath.MapFog() != "" || fog.kv.targetname != "");
	},

	dead_wait_to_respawn = function() {
		local W = ::HyperSpawn.Wait;
		local p = MakePlayer(1, 0, 0, 2);
		local bot = MakePlayer(2, 200, 0, 3, true);
		foreach (one in [ p, bot ]) {
			one.alive = false;
			one.props.m_lifeState <- 3;
			Fire("player_death", { userid = one.userid });
		}
		Tick();
		Check("held", p.props.m_lifeState == 2 && !bot.alive);
		Check("bot kept from its own respawn", bot.props.m_lifeState == 1 && bot.props.m_flDeathTime == Time());
		Wait(W - 0.5);
		p.props.m_lifeState = 3;
		Tick();
		Check("still held", p.props.m_lifeState == 2 && !bot.alive);
		Wait(0.6);
		Tick();
		Check("then free", p.props.m_lifeState == 3 && p.props.m_flDeathTime < Time() - 5.0 && bot.alive);
	},

	fresh_portal_is_bigger = function() {
		local O = ::HyperPortal;
		Wall(400.0);
		O.Open(0, Vector(400, 0, 200), Vector(-1, 0, 0), Vector(0, 0, 1));
		local portal = O.Portals[0];
		local beside = Vector(0, O.Wide * 1.5, 0);
		Check("wide at first", O.Within(portal, beside) && Near(portal.ent.kv.scale, O.Swells[0]));
		Wait(O.SwellFor + O.Settle + 0.1);
		Check("settles", !O.Within(portal, beside) && Near(portal.ent.kv.scale, 1.0));
		Check("still open", O.Within(portal, Vector(0, O.Wide * 0.9, 0)));
	},

	fresh_portal_stays_off_edges = function() {
		local O = ::HyperPortal;
		Wall(400.0);
		local wall = ::T.trace;
		// The wall ends 40 to one side.
		::T.trace <- function(t) {
			if (t.start.y <= 40.0)
				wall(t);
		};
		O.Open(0, Vector(400, 0, 200), Vector(-1, 0, 0), Vector(0, 0, 1));
		Check("normal size", Near(O.Portals[0].swell, 1.0));
	},

	fresh_floor_portal_is_always_big = function() {
		local O = ::HyperPortal;
		O.Open(0, Vector(0, 0, 0), Vector(0, 0, 1), Vector(0, 1, 0));
		Check("full size", Near(O.Portals[0].swell, O.Swells[0]));
	},

	dash_on_double_tap = function() {
		local D = ::HyperDash;
		local p = MakePlayer(1, 0, 0, 2);
		p.props.m_hGroundEntity <- p;
		Tap(p, [ K.MOVELEFT, K.MOVELEFT ], 0.01);
		Check("to the left", Near(p.vel.y, D.Speed) && Near(p.props.m_flLaggedMovementValue, D.Boost));
		Check("untouchable", p.props.m_takedamage == 0);
		for (local i = 0; i < 20; i++)
			Tick(0.01);
		Check("afterimages", Count("prop_dynamic_override") == D.GhostMax);
		Check("then slow", p.props.m_takedamage == 2 && Near(p.props.m_flLaggedMovementValue, D.Slow));
		Wait(D.SlowFor + 0.1);
		Check("then normal", Near(p.props.m_flLaggedMovementValue, 1.0));
	},

	strafing_never_dashes = function() {
		local p = MakePlayer(1, 0, 0, 2);
		p.props.m_hGroundEntity <- p;
		Tap(p, [ K.MOVELEFT, K.MOVERIGHT, K.MOVELEFT, K.MOVERIGHT ], 0.01);
		Check("no dash", ::HyperDash.State[p.entindex()].phase == "");
		Tick(0.5);
		Tap(p, [ K.MOVELEFT, K.MOVELEFT ], 0.25);
		Check("too slow", ::HyperDash.State[p.entindex()].phase == "");
		p.props.m_hGroundEntity = null;
		Tick(0.5);
		Tap(p, [ K.MOVELEFT, K.MOVELEFT ], 0.01);
		Check("not in the air", ::HyperDash.State[p.entindex()].phase == "");
	},

	dash_ends_with_death = function() {
		local p = MakePlayer(1, 0, 0, 2);
		p.props.m_hGroundEntity <- p;
		Tap(p, [ K.MOVERIGHT, K.MOVERIGHT ], 0.01);
		Check("to the right", p.vel.y < 0.0);
		p.alive = false;
		Tick();
		Check("over", p.props.m_takedamage == 2 && Near(p.props.m_flLaggedMovementValue, 1.0));
	},

	dash_keeps_spawn_protection = function() {
		local p = MakePlayer(1, 0, 0, 2);
		p.props.m_hGroundEntity <- p;
		::HyperSpawn.Protect(p, ::T.now);
		Tap(p, [ K.MOVERIGHT, K.MOVERIGHT ], 0.01);
		Wait(::HyperDash.Lasts + 0.1);
		Check("still protected", p.props.m_takedamage == 0);
	},

	portals_outlive_their_owner = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 0, 0, 2);
		Carry(p, "portal");
		Pair(Vector(400, 0, 60), Vector(-1, 0, 0), Vector(0, 400, 60), Vector(0, -1, 0));
		p.alive = false;
		Fire("player_death", { userid = 1 });
		Tick();
		Check("still open", O.Portals[0] != null && O.Portals[1] != null);
		local heir = MakePlayer(2, 0, 0, 3);
		Carry(heir, "portal");
		Check("also with the next one", O.Portals[0] != null && O.Portals[1] != null);
	},

	seen_portal_stays_on = function() {
		local O = ::HyperPortal;
		MakePlayer(1, 0, 0, 2);
		local far = Vector(0, 900, 56), out = Vector(0, -1, 0);
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), far, out);
		Tick();
		local seen = O.Portals[0].ent;
		O.Open(1, far, out, O.Up(out, Vector(1, 0, 0)));
		Tick();
		Check("new camera is turned on", O.Seen.live == seen && O.Portals[0].camera.inputs.top().input == "SetOn");
	},

	portal_carries_a_runner = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 383, 0, 2);
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), Vector(0, 900, 56), Vector(0, -1, 0));
		p.vel = Vector(370, 0, 0);
		Tick();
		Check("on the other side", p.origin.y < 890.0 && p.origin.y > 870.0 && fabs(p.origin.x) < 1.0);
		Check("keeps the speed", fabs(p.vel.y + 370.0) < 1.0 && fabs(p.vel.x) < 1.0);
		Check("looks out of it", fabs(p.angles.y + 90.0) < 1.0);
		local at = p.origin.y;
		Tick();
		Check("does not go straight back", p.origin.y == at);
	},

	portal_flings = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 0, 0, 2);
		p.SetAbsOrigin(Vector(0, 0, 10));
		p.angles = QAngle(80, 0, 0);
		Pair(Vector(0, 0, 0), Vector(0, 0, 1), Vector(900, 0, 200), Vector(-1, 0, 0));
		p.vel = Vector(0, 0, -800);
		Tick();
		Check("falls in, flies out", p.vel.x < -799.0 && fabs(p.vel.z) < 1.0 && p.origin.x < 900.0 && p.origin.x > 850.0);
		Check("looks where it did through the hole", p.angles.Forward().Dot(Vector(-1, 0, 0)) > 0.98 && p.angles.z == 0.0);
	},

	portal_waits_for_no_wall_with_ping = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 356, 0, 2);
		O.Lags[p.entindex()] <- 0.08;
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), Vector(0, 900, 56), Vector(0, -1, 0));
		p.vel = Vector(200, 0, 0);
		Tick();
		Check("too far", p.origin.x == 356.0);
		p.vel = Vector(370, 0, 0);
		Tick();
		Check("gone before the wall", p.origin.y > 870.0);
		Check("old keys do nothing", p.move == 5 && (p.GetFlags() & 128) != 0);
		p.angles = QAngle(0, 0, 0);
		Wait(0.15);
		Check("while the old view comes in", p.move == 5);
		p.angles = QAngle(0, -90, 0);
		Tick();
		Check("free with the new one", p.move == 2 && (p.GetFlags() & 128) == 0);
	},

	portal_steering_ends_with_a_life = function() {
		local p = MakePlayer(1, 383, 0, 2);
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), Vector(0, 900, 56), Vector(0, -1, 0));
		p.vel = Vector(370, 0, 0);
		Tick();
		p.alive = false;
		Tick();
		Check("let go", (p.GetFlags() & 128) == 0 && ::HyperPortal.Steered.len() == 0);
	},

	portal_exit_is_cleared = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 383, 0, 2);
		local other = MakePlayer(2, 0, 0, 3);
		other.SetAbsOrigin(Vector(0, 883, 0));
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), Vector(0, 900, 56), Vector(0, -1, 0));
		local inway = other;
		::T.trace <- function(t) {
			if (!("hullmin" in t) || inway == null || t.start.y < 700.0)
				return;
			t.hit = t.startsolid <- true;
			t.enthit <- inway;
		};
		p.vel = Vector(370, 0, 0);
		Tick();
		Check("waits", p.origin.x == 383.0);
		Check("pushes who stands there", other.vel.y < -200.0);
		inway = null;
		Tick();
		Check("then goes", p.origin.y > 870.0);
	},

	portal_exit_with_ammo_on_the_floor = function() {
		local p = MakePlayer(1, 383, 0, 2);
		local box = Ent("item_ammo_smg1");
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), Vector(0, 900, 56), Vector(0, -1, 0));
		::T.trace <- function(t) {
			if (!("hullmin" in t) || t.start.y < 700.0 || t.mask == M.BRUSH)
				return;
			t.hit = t.startsolid <- true;
			t.enthit <- box;
		};
		p.vel = Vector(370, 0, 0);
		Tick();
		Check("goes through it", p.origin.y > 870.0);
	},

	portals_close_when_their_owner_leaves = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 0, 0, 2);
		local q = MakePlayer(2, 0, 0, 3);
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), Vector(0, 900, 56), Vector(0, -1, 0));
		O.By = p.entindex();
		Fire("player_disconnect", { userid = 2 });
		Check("not for somebody else", O.Portals[0] != null);
		p.alive = false;
		Tick();
		Check("not for a death", O.Portals[0] != null);
		Fire("player_disconnect", { userid = 1 });
		Check("closed", O.Portals[0] == null && O.Portals[1] == null);
	},

	portal_pairs_are_apart = function() {
		local O = ::HyperPortal;
		local other = clone O;
		other.Links = [];
		other.Portals = [ null, null ];
		other.Passed = {};
		other.Speeds = {};
		O.Every.append(other);
		Wall(400.0);
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), Vector(400, 300, 56), Vector(-1, 0, 0));
		local list = other.Others(0);
		Check("knows the other pair", list.len() == 2);
		local spot = other.Fit(Vector(400, 20, 56), Vector(-1, 0, 0), Vector(0, 0, 1), list);
		Check("never on top of it", spot == null || fabs(spot.y) >= 63.0);
		other.Open(0, Vector(400, 600, 56), Vector(-1, 0, 0), Vector(0, 0, 1));
		O.Shut(0);
		Check("closes only its own", other.Portals[0] != null && O.Portals[1] != null);
		other.Close();
		O.Every.pop();
	},

	portal_ignores_passers = function() {
		local p = MakePlayer(1, 383, 0, 2);
		Pair(Vector(400, 0, 56), Vector(-1, 0, 0), Vector(0, 900, 56), Vector(0, -1, 0));
		p.vel = Vector(0, 300, 0);
		Tick();
		Check("walks past", p.origin.x == 383.0);
		p.SetAbsOrigin(Vector(383, 60, 0));
		p.vel = Vector(300, 0, 0);
		Tick();
		Check("misses beside it", p.origin.x == 383.0);
	},

	portal_lifts_off_a_floor = function() {
		local O = ::HyperPortal;
		Pair(Vector(0, 0, 0), Vector(0, 0, 1), Vector(900, 0, 0), Vector(0, 0, 1));
		local out = O.Speed(Vector(0, 0, -20), O.Portals[0], O.Portals[1], O.LeastUp);
		Check("at least 300 up", out.z == O.LeastUp);
		out = O.Speed(Vector(0, 0, -4000), O.Portals[0], O.Portals[1], O.LeastUp);
		Check("at most 1000", fabs(out.Length() - O.Most) < 0.1);
	},

	prize_does_not_drop = function() {
		local P = ::HyperPrize;
		local p = MakePlayer(1, 0, 0, 2);
		local gun = Give(p, P.Weapon);
		P.Take(p);
		P.Handed = true;
		Tick();
		Check("held", P.Is(gun));
		local before = Count(P.Weapon);
		Fire("player_death", { userid = 1 });
		Check("not dropped", Count(P.Weapon) == before);
	},

	prize_marks_only_killers = function() {
		local P = ::HyperPrize, C = ::HyperClarity;
		local p = MakePlayer(1, 0, 0, 2);
		p.model = "models/police.mdl";
		foreach (kind, marked in { tau = true, gluon = true, matter = true, portal = false }) {
			P.Kind = kind;
			P.Take(p);
			P.Carry(p, Time());
			Check(kind + " outline", (C.Wanted == p) == marked);
			Check(kind + " eyes", (P.Eyes.len() > 0) == marked);
			P.Dark();
			P.Eyes.clear();
		}
		Check("gluon is teal", C[P.Kinds.gluon.skin] == C.TealSkin);
		P.Kind = "matter";
		P.Take(p);
		C.Mark(p);
		Check("materializer is green", C.Marked[p.entindex()].outline.inputs.top().param == P.Kinds.matter.tint);
	},

	bots_use_only_the_ray = function() {
		local P = ::HyperPrize;
		local bot = MakePlayer(1, 20, 0, 2);
		bot.bot = true;
		P.Kind = "matter";
		P.Place(Vector(0, 0, 0));
		Tick();
		Check("walks into it and has it", P.Holder == bot);
		Check("never builds", ::HyperMatter.Carry(bot, ::T.now, true, K.ATTACK2) == ::HyperStatue.Ray.Left && Blocks() == 0);
	},

	nobody_uses_up_an_ak = function() {
		local A = ::HyperAk;
		local p = MakePlayer(1, 0, 0, 2);
		local other = MakePlayer(2, 900, 0, 3);
		local near = ::HyperLoot.Drop(A.Weapon, p.GetCenter() + Vector(100, 0, 0), Vector(0, 0, 0));
		local open = @() near.kv.solidflags != 0;
		A.Spare();
		Check("free to take", open());
		Give(p, A.Weapon);
		A.Spare();
		Check("not by one who has one", !open());
		local fresh = ::HyperLoot.Drop(A.Weapon, p.GetCenter(), Vector(0, 0, 0));
		Check("not in its first frame", fresh.kv.solidflags == 0);
		fresh.Kill();
		other.SetAbsOrigin(p.GetOrigin() + Vector(120, 0, 0));
		A.Spare();
		Check("by one who has none and is closer", open());
		p.SetAbsOrigin(p.GetOrigin() + Vector(60, 0, 0));
		A.Spare();
		Check("not with an owner on top of it", !open());
		p.SetAbsOrigin(Vector(-900, 0, 0));
		other.SetAbsOrigin(Vector(900, 0, 0));
		::HyperPrize.Holder = other;
		near.SetAbsOrigin(other.GetCenter());
		A.Spare();
		Check("not by the great gun", !open());
		::HyperPrize.Given = [ near ];
		near.kv.solidflags = 8;
		A.Spare();
		Check("the great gun itself can be touched", open());
		::HyperPrize.Given = [];
	},

	gun_in_hand_is_never_lost = function() {
		local L = ::HyperLoot;
		foreach (i, kind in [ "taken away by the game", "never let go" ]) {
			local p = MakePlayer(i + 1, 0, 0, 2);
			local gun = Hold(p, ::HyperAk.Weapon);
			p.alive = false;
			gun.owner = p;
			local before = ::HyperAk.Lying().len();
			Fire("player_death", { userid = i + 1 });
			if (kind == "taken away by the game")
				gun.Kill();
			L.Swap(::T.now + 2.0);
			Check(kind, ::HyperAk.Lying().len() == before + 1 && !gun.valid);
		}
	},

	ray_makes_a_statue = function() {
		local S = ::HyperStatue;
		local p = MakePlayer(1, 0, 0, 2);
		local victim = MakePlayer(2, 300, 0, 3);
		::T.cvars.mp_teamplay <- true;
		victim.model = "models/humans/group03/male_02.mdl";
		Carry(p, "matter");
		AimAt(Vector(300, 0, 40), victim);
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Tick(0.2);
		Check("burnt", victim.damage.len() == 1 && victim.damage[0].amount == S.Ray.Damage);
		Check("weaker than the gluon gun", S.Ray.Damage < ::HyperGluon.Damage && S.Ray.Splash < ::HyperGluon.Splash);
		Check("the gluon gun is left alone", !::HyperGluon.Firing && ::HyperGluon.Burnt.len() == 0);
		Check("no matter from the first trigger", Blocks() == 0);
		victim.alive = false;
		Fire("player_death", { userid = 2, attacker = 1, weapon = "combine_ball" });
		Check("statue", S.Standing.len() == 1 && S.Standing[0].ent.kv.model == S.Path + "male_07.mdl");
		local ent = S.Standing[0].ent;
		Check("no body", ::HyperCorpse.Bodies.len() == 0);
		Check("the ray leaves a new one whole", S.New(ent));
		S.Shatter(ent);
		Check("broken", S.Standing.len() == 0);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("second trigger stops the ray", !S.Ray.Firing);
	},

	prize_survives_a_leaver = function() {
		local P = ::HyperPrize;
		local p = MakePlayer(1, 0, 0, 2);
		P.Kind = "gluon";
		P.Take(p);
		Fire("player_disconnect", { userid = 1 });
		Check("still in the match", P.Holder == null && P.Item != null);
	},

	ak_fires_reloads_and_drops = function() {
		local A = ::HyperAk;
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 900, 0, 3);
		::T.cvars.mp_teamplay <- true;
		local gun = Give(p, A.Weapon);
		gun.clip = 30;
		p.props.m_hActiveWeapon <- gun;
		AimAt(Vector(900, 0, 40), enemy);
		p.angles = QAngle(2, 0, 0);
		Tick();
		Check("quiet until the trigger", enemy.damage.len() == 0 && gun.clip == 30);
		p.props.m_nButtons = K.ATTACK;
		Wait(1.0);
		Check("one a tick at this pace", gun.clip <= 21 && gun.clip >= 19);
		Check("each one hits", enemy.damage.len() == 30 - gun.clip && enemy.damage[0].amount == A.Damage);
		Check("the game never fires it", gun.props.m_flNextPrimaryAttack > ::T.now);
		Check("opens up", A.Hands[p.entindex()].cone > A.Tight);
		gun.clip = 0;
		gun.props.m_flNextPrimaryAttack = 0.0;
		Tick();
		Check("empty, the game may reload", gun.props.m_flNextPrimaryAttack == 0.0);
		gun.clip = 30;
		gun.props.m_bInReload <- 1;
		Tick(0.2);
		Check("silent while reloading", gun.clip == 30 && (p.props.m_afButtonDisabled & K.ATTACK) != 0);
		gun.props.m_flNextPrimaryAttack = ::T.now + 0.05;
		Tick(0.1);
		Check("the game may end the reload", gun.props.m_flNextPrimaryAttack <= ::T.now);
		gun.props.m_bInReload = 0;
		Tick();
		Check("and gives the trigger back", (p.props.m_afButtonDisabled & K.ATTACK) == 0 && gun.props.m_flNextPrimaryAttack > ::T.now);
		gun.clip = 12;
		p.props.m_nButtons = K.RELOAD;
		Tick();
		Check("the game may reload a half full one", gun.props.m_flNextPrimaryAttack <= ::T.now && (p.props.m_afButtonDisabled & K.ATTACK) != 0);
		p.props.m_nButtons = 0;
		Tick();
		Check("only while asked", gun.props.m_flNextPrimaryAttack > ::T.now && (p.props.m_afButtonDisabled & K.ATTACK) == 0);
		p.props.m_hActiveWeapon = null;
		local before = Count(A.Weapon);
		Fire("player_death", { userid = 1 });
		Check("dropped", Count(A.Weapon) == before + 1);
	},

	ak_is_drawn_by_bots = function() {
		local bot = MakePlayer(1, 0, 0, 2, true);
		local enemy = MakePlayer(2, 900, 0, 3);
		::T.cvars.mp_teamplay <- true;
		local old = Give(bot, "weapon_smg1");
		local gun = Give(bot, ::HyperAk.Weapon);
		gun.clip = 30;
		bot.props.m_hActiveWeapon <- old;
		AimAt(Vector(900, 0, 40), enemy);
		::HyperAk.DrawAt = 0.0;
		Wait(0.5);
		Check("in hand, the old one hidden", bot.props.m_hActiveWeapon == gun && (old.props.m_fEffects & 32) != 0);
		Check("holds its fire at first", gun.clip == 30);
		Wait(::HyperPrize.BotReact);
		Check("fires at whom it sees", gun.clip < 30);
	},

	ak_counts_heads = function() {
		local A = ::HyperAk;
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 200, 0, 3);
		::T.cvars.mp_teamplay <- true;
		local gun = Give(p, A.Weapon);
		gun.clip = 30;
		p.props.m_hActiveWeapon <- gun;
		p.angles = QAngle(0, 0, 0);
		AimAt(enemy.EyePosition(), enemy);
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("level with the eyes", enemy.damage[0].amount == A.Damage * A.Head);
		enemy.damage.clear();
		p.angles = QAngle(12, 0, 0);
		Tick(0.2);
		Check("the chest is no head", enemy.damage[0].amount == A.Damage);
	},

	ak_spares_team_mates = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local mate = MakePlayer(2, 900, 0, 2);
		::T.cvars.mp_teamplay <- true;
		local gun = Give(p, ::HyperAk.Weapon);
		gun.clip = 30;
		p.props.m_hActiveWeapon <- gun;
		AimAt(Vector(900, 0, 40), mate);
		p.props.m_nButtons = K.ATTACK;
		Wait(0.3);
		Check("fired, no harm", gun.clip < 30 && mate.damage.len() == 0);
	},

	portal_passes_shots = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 0, 200, 3);
		::T.cvars.mp_teamplay <- true;
		Pair(Vector(400, 0, 60), Vector(-1, 0, 0), Vector(0, 900, 60), Vector(0, -1, 0));
		Beyond(enemy);
		local gun = Give(p, "weapon_smg1");
		gun.clip = 45;
		p.props.m_hActiveWeapon <- gun;
		Tick();
		Check("nothing without a shot", enemy.damage.len() == 0);
		gun.clip = 43;
		Tick();
		Check("both rounds come out", enemy.damage.len() == 2 && enemy.damage[0].amount >= 11.0);
		gun.clip = 45;
		Tick();
		Check("a reload is no shot", enemy.damage.len() == 2);
		p.angles = QAngle(0, 180, 0);
		gun.clip = 44;
		Tick();
		Check("aimed elsewhere", enemy.damage.len() == 2);
	},

	portal_passes_great_guns = function() {
		foreach (kind in [ "tau", "gluon" ]) {
			local p = MakePlayer(1, 0, 0, 2);
			local enemy = MakePlayer(2, 0, 200, 3);
			::T.cvars.mp_teamplay <- true;
			Pair(Vector(400, 0, 60), Vector(-1, 0, 0), Vector(0, 900, 60), Vector(0, -1, 0));
			Beyond(enemy);
			Carry(p, kind);
			p.props.m_nButtons = K.ATTACK;
			Wait(0.3);
			Check(kind + " hits beyond", enemy.damage.len() > 0);
			p.props.m_nButtons = 0;
			Tick();
			Check(kind + " leaves no beam", ::HyperGluon.Beyond == null);
			::HyperPortal.Close();
			p.valid = enemy.valid = false;
		}
	},

	portal_shots_end = function() {
		local p = MakePlayer(1, 200, 0, 2);
		Pair(Vector(400, 0, 60), Vector(-1, 0, 0), Vector(0, 0, 60), Vector(1, 0, 0));
		Wall(400);
		local shot = ::HyperPortal.Follow(Vector(200, 0, 60), Vector(1, 0, 0), 100000.0, p);
		Check("face to face", shot.doors.len() == ::HyperPortal.Doors);
		::T.trace <- null;
		::HyperPortal.Shut(1);
		Check("a single portal stops them", ::HyperPortal.Follow(Vector(200, 0, 60), Vector(1, 0, 0), 1000.0, p).doors.len() == 0);
	},

	animations_repeat = function() {
		local p = MakePlayer(1, 0, 0, 2);
		local view = Ent("viewmodel");
		p.props.m_hViewModel0 <- view;
		::HyperTau.Animate(p, "fire");
		Check("first", view.kv.sequence == "fire");
		::HyperTau.Animate(p, "fire");
		Check("its twin", view.kv.sequence == "fire_again");
		::HyperTau.Animate(p, "fire");
		Check("and back", view.kv.sequence == "fire");
	},

	scope_hides_the_gun = function() {
		local p = MakePlayer(1, 0, 0, 2);
		p.props.m_iFOV <- 20;
		Tick();
		Check("hidden", p.props["m_Local.m_bDrawViewmodel"] == false);
		p.props.m_iFOV = 0;
		Tick();
		Check("until the view is wide", p.props["m_Local.m_bDrawViewmodel"] == false);
		Tick(0.3);
		Check("shown", p.props["m_Local.m_bDrawViewmodel"] == true);
	},

	portal_is_seen_through_by_one = function() {
		local O = ::HyperPortal;
		local p = MakePlayer(1, 0, 0, 2);
		Pair(Vector(400, 0, 60), Vector(-1, 0, 0), Vector(0, 400, 60), Vector(0, -1, 0));
		O.Paint();
		O.Join();
		Tick(0.2);
		Check("the one ahead", O.Seen.live == O.Portals[0].ent && O.Portals[0].ent.kv.skin == 4 && O.Portals[1].ent.kv.skin == 1);
		Check("sees no wider than needed", O.Portals[0].fov < O.Fovs[0]);
		p.angles = QAngle(0, 90, 0);
		Tick(0.2);
		Check("then the other", O.Seen.live == O.Portals[1].ent && O.Portals[0].ent.kv.skin == 0);
	},

	hooks_fit = function() {
		foreach (feature in ::HyperDM.Features)
			if ("Start" in feature)
				Check(feature.Id + " start takes nothing", feature.Start.getinfos().parameters.len() == 1);
	},

	stick_charges = function() {
		local C = ::HyperStick;
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 60, 0, 3);
		local near = MakePlayer(3, 160, 0, 3);
		local mate = MakePlayer(4, 60, 60, 2);
		::T.cvars.mp_teamplay <- true;
		p.props.m_hViewModel0 <- Ent("viewmodel");
		Give(p, C.Weapon);
		Hold(p, C.Weapon);
		AimAt(Vector(60, 0, 40), enemy);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("holds", C.Held.len() == 1 && enemy.damage.len() == 0);
		p.props.m_nButtons = 0;
		Tick();
		Check("a tap does nothing", C.Held.len() == 0 && enemy.damage.len() == 0);
		p.props.m_nButtons = K.ATTACK2;
		Wait(C.ChargeTime + 0.2);
		local held = C.Held[p.entindex()];
		Check("glows", held.halos.len() == 2);
		p.props.m_nButtons = 0;
		Tick();
		Check("goes dark", held.parts.filter(@(i, e) e.valid).len() == 0);
		Check("full hit", enemy.damage.len() > 0 && enemy.damage[0].amount == C.Damage[1]);
		Check("thrown", enemy.vel.x > 300.0 && enemy.vel.z > 100.0);
		Check("spares the team", mate.damage.len() == 0);
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("rests", C.Held.len() == 0);
	},

	junk_gives_way = function() {
		local P = ::HyperProps;
		local can = Ent("prop_physics"), crate = Ent("prop_physics_respawnable"), gone = Ent("prop_physics_respawnable");
		foreach (prop in [ can, crate, gone ])
			prop.move = 6;
		gone.props.m_fEffects <- 32;
		Tick();
		Check("small junk lets players through", can.kv.group == 11);
		Check("and never fades", can.props.m_flFadeScale == 0.0);
		Check("a broken crate is gone", !gone.valid);
		can.vel = Vector(900, 0, 0);
		Tick(P.SoftEvery);
		Check("thrown junk hits", can.kv.group == 0);
	},

	switches_teams = function() {
		::T.cvars.mp_teamplay <- true;
		local C = ::HyperChat;
		local p = MakePlayer(1, 0, 0, 2);
		MakePlayer(2, 90, 0, 3);
		C.Command(p, "!team");
		local client = C.Client;
		Check("asks the game", client.inputs.top().param == "jointeam 3");
		C.Command(p, "!team combine");
		Check("one at a time", client.inputs.len() == 1);
		::T.now += C.TeamWait;
		MakePlayer(3, 90, 0, 3);
		C.Command(p, "!team resistance");
		Check("not three to none", client.inputs.len() == 1);
		C.Command(p, "!team nowhere");
		C.Command(p, "!team combine");
		Check("nor to nowhere or the same", client.inputs.len() == 1);
	},

	last_stretch_has_music = function() {
		::T.cvars.mp_teamplay <- true;
		::T.cvars.mp_timelimit <- 8;
		local S = ::HyperSound;
		local p = MakePlayer(1, 0, 0, 2);
		::T.now = 100.0;
		Tick();
		Check("quiet", !S.Themed && S.Said == 0);
		::T.now = 420.0 - 60.0;
		Tick();
		Check("a minute", S.Said == 2 && Sounds(p, S.Lines[1].sound) == 1 && Sounds(p, S.Lines[0].sound) == 0);
		::T.now = 420.0 - 30.0;
		Tick();
		Tick(1.0);
		Check("the theme once", Sounds(p, S.Theme) == 1);
		p.health = 10;
		Tick(1.0);
		Check("a heartbeat", Sounds(p, S.Heart) >= 1);
	},

	tau_shoots_and_charges = function() {
		local U = ::HyperTau;
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 900, 0, 3);
		::T.cvars.mp_teamplay <- true;
		local gun = Carry(p, "tau");
		AimAt(Vector(900, 0, 40), enemy);
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("shot", enemy.damage.len() > 0 && enemy.damage[0].amount == U.ShotDamage);
		Check("cells spent and shown", U.Left == U.Cells - U.ShotCost && gun.clip == U.Left.tointeger());
		Check("never fires by itself", gun.props.m_flNextPrimaryAttack > ::T.now);
		p.props.m_nButtons = 0;
		Tick(1.0);
		enemy.damage.clear();
		p.props.m_nButtons = K.ATTACK2;
		Wait(U.ChargeTime + 0.2);
		Check("holds the charge", enemy.damage.len() == 0 && U.ChargedAt >= 0.0);
		p.props.m_nButtons = 0;
		Tick();
		Check("full blast", enemy.damage.len() > 0 && enemy.damage[0].amount == U.ChargeDamage);
		Check("kicks back", p.vel.x < -500.0);
	},

	gluon_burns = function() {
		local G = ::HyperGluon;
		local p = MakePlayer(1, 0, 0, 2);
		local enemy = MakePlayer(2, 900, 0, 3);
		local near = MakePlayer(3, 900, 60, 3);
		local mate = MakePlayer(4, 900, -60, 2);
		::T.cvars.mp_teamplay <- true;
		local gun = Carry(p, "gluon");
		AimAt(Vector(900, 0, 40), enemy);
		p.props.m_nButtons = K.ATTACK;
		for (local i = 0; i < 3; i++)
			Tick(0.11);
		Check("burns along the beam", enemy.damage.len() == 2 && enemy.damage[0].amount == G.Damage);
		local start = G.Parts.start;
		Check("starts on the gun", (start.GetOrigin() - ::HyperGrav.Muzzle(p)).Length() < 0.1);
		Check("carried by the player", start.inputs.top().input == "SetParent");
		Check("splashes enemies only", near.damage.len() == 2 && near.damage[0].amount == G.Splash && mate.damage.len() == 0);
		Check("kills burst", G.Burst(enemy) && !G.Burst(mate));
		Wait(G.Full / G.Drain);
		Check("runs dry", !G.Firing && Sounds(p, G.Sounds.Off) == 1);
		Check("beam gone", Count("env_beam") == 0);
		Check("empty on the counter", gun.clip < 5);
		Wait(2.0);
		Check("stays off until the next press", !G.Firing);
	},

	bots_fire_the_prize = function() {
		local bot = MakePlayer(1, 0, 0, 2, true);
		local enemy = MakePlayer(2, 900, 0, 3);
		::T.cvars.mp_teamplay <- true;
		Carry(bot, "gluon");
		Tick();
		Check("nobody in sight", !::HyperGluon.Firing);
		AimAt(Vector(900, 0, 40), enemy);
		Tick(::HyperPrize.BotLook);
		Check("takes a moment", !::HyperGluon.Firing);
		Wait(::HyperPrize.BotReact + ::HyperPrize.BotLook);
		Check("fires at an enemy", ::HyperGluon.Firing);
	},

	prize_has_a_stance = function() {
		local p = MakePlayer(1, 0, 0, 2);
		Carry(p, "gluon");
		p.props.m_hGroundEntity <- p;
		::HyperPrize.Pose();
		Check("stands", p.kv.sequence == "idle_gravgun");
		p.vel = Vector(300, 0, 0);
		::HyperPrize.Pose();
		Check("runs", p.kv.sequence == "run_gravgun");
		p.props.m_fFlags <- 2;
		::HyperPrize.Pose();
		Check("sneaks", p.kv.sequence == "cwalk_gravgun");
		p.props.m_hGroundEntity = null;
		::HyperPrize.Pose();
		::T.now += 3.0;
		::HyperPrize.Pose();
		Check("holds the end of a jump", p.kv.sequence == "jump_gravgun" && p.kv.cycle == 1.0);
	},

	bots_never_stand_empty_handed = function() {
		local P = ::HyperPrize;
		local bot = MakePlayer(1, 0, 0, 2, true);
		local crowbar = Give(bot, "weapon_crowbar");
		local gun = Carry(bot, "tau");
		bot.props.m_hActiveWeapon = crowbar;
		P.ArmAt = ::T.now + 0.3;
		Tick();
		Check("keeps what is in hand", crowbar.IsValid() && gun.IsValid());
		bot.props.m_hActiveWeapon = gun;
		Tick();
		Check("the rest goes once it is out", !crowbar.IsValid() && gun.IsValid());
	},

	gluon_stops_when_put_away = function() {
		local p = MakePlayer(1, 0, 0, 2);
		Carry(p, "gluon");
		p.props.m_nButtons = K.ATTACK;
		Tick();
		Check("lit", ::HyperGluon.Firing);
		Hold(p, "weapon_physcannon");
		Tick();
		Check("out", !::HyperGluon.Firing && Count("env_beam") == 0);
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
		local sprint = ::HyperMotion.Cvars.hl2_sprintspeed.tointeger();
		Check("shift is faster", ::HyperMotion.Cvars.hl2_normspeed.tointeger() < sprint);
		Check("speed cap lets everyone sprint", ::HyperMotion.Cvars.sv_maxspeed.tointeger() >= sprint);
	},

	hud_score_line = function() {
		Scores(7, 12);
		MakePlayer(1);
		Tick();
		local said = {};
		foreach (e in ::T.ents)
			if (e.cls == "game_text")
				said[e.kv.channel] <- e.kv.message;
		Check("both scores", said[4] == "7" && said[5] == "12");
	},

	hud_marks_and_arcs = function() {
		local p = MakePlayer(1);
		local enemy = MakePlayer(2, 100, 0, 3);
		local see = ::HyperHud.Material;
		Fire("player_hurt", { userid = 2, attacker = 1, health = 50 });
		Check("hit", p.overlay == see + "hit_b");
		Fire("player_hurt", { userid = 2, attacker = 1, health = 40 });
		Check("the next hit plays again", p.overlay == see + "hit_a");
		enemy.props.m_LastHitGroup <- 1;
		Fire("player_hurt", { userid = 2, attacker = 1, health = 20 });
		Check("headshot", p.overlay == see + "hit_head_b");
		Fire("player_hurt", { userid = 1, attacker = 2, health = 60 });
		Check("arc joins the mark", p.overlay == see + "hit_head_b_front");
		p.angles = QAngle(0, 90, 0);
		Fire("player_hurt", { userid = 1, attacker = 2, health = 50 });
		Check("enemy on the right", p.overlay == see + "hit_head_b_right");
		p.angles = QAngle(0, -90, 0);
		Fire("player_hurt", { userid = 1, attacker = 2, health = 40 });
		Check("enemy on the left", p.overlay == see + "hit_head_b_left");
		Fire("player_hurt", { userid = 2, attacker = 1, health = 0 });
		Check("a kill wins", p.overlay == see + "kill_a_left");
		Fire("player_hurt", { userid = 2, attacker = 1, health = 10 });
		Check("a hit does not hide it", p.overlay == see + "kill_a_left");
		Tick(::HyperHud.Hold.kill + 0.05);
		Check("the mark goes first", p.overlay == see + "left_still");
		Tick(::HyperHud.ArcHold - ::HyperHud.Hold.kill);
		Check("the arc fades", p.overlay == see + "left_out");
		Tick(::HyperHud.ArcFade);
		Check("all clear", p.overlay == "");
	},

	hud_arc_pops_again = function() {
		local p = MakePlayer(1);
		MakePlayer(2, 100, 0, 3);
		Fire("player_hurt", { userid = 1, attacker = 2, health = 60 });
		local first = p.overlay;
		Fire("player_hurt", { userid = 1, attacker = 2, health = 50 });
		Check("other twin", first != p.overlay && p.overlay == ::HyperHud.Material + "front_a");
	},

	hud_clears_on_death = function() {
		local p = MakePlayer(1);
		MakePlayer(2, -100, 0, 3);
		Fire("player_hurt", { userid = 1, attacker = 2, health = 60 });
		Check("from behind", p.overlay == ::HyperHud.Material + "back_b");
		Fire("player_death", { userid = 1, attacker = 2 });
		Check("cleared", p.overlay == "");
	},

	rocket_jump_refund = function() {
		local p = MakePlayer(1);
		Spawn(p);
		local rocket = Ent("rpg_missile");
		rocket.origin = Vector(0, 0, 10);
		Tick();
		p.health = 40;
		Fire("player_hurt", { userid = 1, attacker = 1, health = 40 });
		Check("healed back", p.health == 40 + (60 * ::HyperMotion.SelfHeal).tointeger());
		Check("launched", p.vel.z > 100);
	},

	spectators_see_again = function() {
		local p = MakePlayer(1, 0, 0, 2);
		Fire("player_death", { userid = 1 });
		Check("dark", 1 in ::HyperDeath.Dead || ::HyperDeath.Dead.len() == 1);
		p.alive = false;
		p.team = 1;
		Tick();
		Check("clear", ::HyperDeath.Dead.len() == 0 && ::HyperSpawn.Died.len() == 0);
	},

	held_gun_stays = function() {
		local p = MakePlayer(1);
		local gun = Hold(p, "weapon_crossbow");
		Fire("player_death", { userid = 1 });
		gun.owner = null;
		Tick();
		Check("swapped for one that stays", !gun.valid && Count("weapon_crossbow") == 1);
	},

	leaver_leaves_guns = function() {
		local p = MakePlayer(1);
		p.team = 2;
		local gun = Hold(p, "weapon_rpg");
		p.kids.append(gun);
		p.props["m_hMyWeapons0"] <- gun;
		Fire("player_disconnect", { userid = 1 });
		Check("dropped", Count("weapon_rpg") == 2);
	},

	portal_needs_its_wall = function() {
		local P = ::HyperPortal;
		local shut = P.Shut;
		local got = [];
		P.Shut = function(i, loud = true) { got.append(i); Portals[i] = null; };
		P.Portals[0] = { pos = Vector(0, 0, 0), n = Vector(1, 0, 0), ent = Ent("prop_dynamic"), big = false, settled = 0.0 };
		P.CheckAt = 0.0;
		Tick();
		P.Shut = shut;
		Check("closed", got.len() == 1 && got[0] == 0);
	},

	switching_does_not_skip_the_wait = function() {
		local p = MakePlayer(1);
		local gun = Hold(p, "weapon_357");
		Tick();
		local due = Time() + 1.0;
		gun.props.m_flNextPrimaryAttack <- due;
		Tick();
		Hold(p, "weapon_crowbar");
		Tick();
		p.props.m_hActiveWeapon = gun;
		gun.props.m_flNextPrimaryAttack = Time() + 2.0;
		Tick();
		Check("still waits", fabs(gun.props.m_flNextPrimaryAttack - due) < 0.01);
	},

	no_refund_from_enemies = function() {
		local p = MakePlayer(1);
		Spawn(p);
		::HyperMotion.Blasts.append({ pos = Vector(0, 0, 10), at = ::T.now });
		p.health = 40;
		Fire("player_hurt", { userid = 1, attacker = 2, health = 40 });
		Check("enemy rockets hurt", p.health == 40);
	},

	draw_by_chat = function() {
		local p = MakePlayer(1);
		local rifle = Hold(p, ::HyperAk.Weapon);
		Fire("player_say", { userid = 1, text = "!ak" });
		Check("already in hand", rifle.valid && ::HyperDraw.Wanted.len() == 0);
		Hold(p, "weapon_crowbar");
		Fire("player_say", { userid = 1, text = "!tau" });
		Check("only what you have", ::HyperDraw.Wanted.len() == 0);
	},

	launcher_does_not_wait = function() {
		local p = MakePlayer(1);
		local gun = Hold(p, "weapon_rpg");
		local rocket = Ent("rpg_missile");
		rocket.owner = p;
		rocket.origin = Vector(0, 0, 64);
		gun.props.m_hMissile <- rocket;
		rocket.props.m_hOwner <- gun;
		Tick();
		Check("free for the next", gun.props.m_hMissile == null && rocket.props.m_hOwner == null);
		local next = gun.props.m_flNextPrimaryAttack;
		Tick();
		Check("only once a rocket", gun.props.m_flNextPrimaryAttack == next);
	},

	guns_draw_fast = function() {
		local p = MakePlayer(1);
		local gun = Hold(p, "weapon_shotgun");
		gun.props.m_flNextPrimaryAttack <- Time() + 2.0;
		p.props.m_flNextAttack <- Time() + 2.0;
		Tick();
		local soon = Time() + ::HyperBalance.DrawTime + 0.01;
		Check("ready soon", gun.props.m_flNextPrimaryAttack <= soon && p.props.m_flNextAttack <= soon);
		gun.props.m_flNextPrimaryAttack <- Time() + 2.0;
		Tick();
		Check("later waits stand", gun.props.m_flNextPrimaryAttack > soon);
	},

	rockets_fly_straight = function() {
		local p = MakePlayer(1);
		local rocket = Ent("rpg_missile");
		rocket.owner = p;
		rocket.origin = Vector(0, 0, 64);
		Tick();
		Check("slower", fabs(rocket.vel.Length() - ::HyperBalance.RocketSpeed) < 1.0 && rocket.vel.x > 0);
		p.angles = QAngle(0, 90, 0);
		rocket.vel = Vector(0, 1500, 0);
		Tick();
		Check("ignores the aim after launch", rocket.vel.x > 800 && fabs(rocket.vel.y) < 1.0);
	},

	far_props_come_closer = function() {
		local p = MakePlayer(1);
		Hold(p, "weapon_physcannon");
		local prop = SpawnEntityFromTable("prop_physics", { origin = Vector(500, 0, 44), model = "crate" });
		p.props.m_nButtons = K.ATTACK2;
		Tick();
		Check("drawn in", prop.vel.x < -400);
		prop.vel = Vector();
		prop.origin = Vector(0, 500, 44);
		Tick();
		Check("only ahead", prop.vel.Length() == 0);
	},

	bots_throw_props = function() {
		local bot = MakePlayer(1, 0, 0, 2, true);
		local enemy = MakePlayer(2, 600, 0, 3);
		local prop = SpawnEntityFromTable("prop_physics", { origin = Vector(100, 0, 0), model = "crate" });
		Tick(0.3);
		Check("thrown at the enemy", prop.vel.x > 1000);
		Check("credited", prop.props.m_hPhysicsAttacker == bot);
	},

	death_drops_every_gun = function() {
		local p = MakePlayer(1);
		local guns = [];
		foreach (cls in [ "weapon_ar2", "weapon_shotgun", "weapon_pistol", "weapon_crowbar", "weapon_physcannon" ])
			guns.append(Give(p, cls));
		p.props.m_hActiveWeapon <- guns[0];
		Fire("player_death", { userid = 1, attacker = 1 });
		Check("the gun in hand is left to the game", Count("weapon_ar2") == 1);
		Check("the rest drop", Count("weapon_shotgun") == 2 && Count("weapon_pistol") == 2);
		Check("tools stay", Count("weapon_crowbar") == 1 && Count("weapon_physcannon") == 1);
		local fading = [];
		foreach (f in ::T.fired)
			if (f.input == "Kill")
				fading.append(f.ent.cls);
		Check("only starting guns fade", fading.len() == 1 && fading[0] == "weapon_pistol");
	},

	map_items_never_return = function() {
		local gun = Ent("weapon_shotgun");
		local charger = Ent("item_healthcharger");
		local barrel = Ent("prop_physics_respawnable");
		barrel.props.m_flRespawnTime <- 60.0;
		Tick();
		Check("weapon stays gone", (gun.props.m_spawnflags >> 30 & 1) == 1);
		Check("station untouched", !("m_spawnflags" in charger.props));
		Check("prop stays gone", barrel.props.m_flRespawnTime > 100000);
	},

	stations_refill = function() {
		local station = Ent("item_suitcharger");
		station.props.m_iJuice <- 30;
		Tick();
		station.props.m_iJuice = 10;
		Tick(1.1);
		Check("waits after use", station.props.m_iJuice == 10);
		Tick(::HyperLoot.ChargeWait + 1.0);
		Check("then fills", station.props.m_iJuice == 11);
		for (local i = 0; i < 40; i++)
			Tick(1.1);
		Check("up to its own limit", station.props.m_iJuice == 30);
	},

	ammo_and_health_trickle = function() {
		local p = MakePlayer(1);
		Give(p, "weapon_pistol");
		p.health = 50;
		Tick();
		Check("health", p.health == 51);
		Check("no ammo yet", Count("item_ammo_pistol") == 0);
		Tick(::HyperLoot.Refills.weapon_pistol.every + 1.0);
		Check("a pack at the feet", Count("item_ammo_pistol") == 1);
		Tick(::HyperLoot.RefillLinger + 0.1);
		Check("left packs vanish", Count("item_ammo_pistol") == 0);
		p.health = 100;
		Tick(3.0);
		Check("health stops at full", p.health == 100);
	},

	supply_drops_return = function() {
		MakePlayer(1);
		local gun = Ent("weapon_smg1");
		gun.origin = Vector(500, 0, 0);
		::T.trace = function(t) {
			if (t.end.z < t.start.z - 100) {
				t.hit = true;
				t.pos = Vector(t.start.x, t.start.y, 0);
			}
		};
		local S = ::HyperSupply;
		S.Phase = "wait";
		Tick();
		Check("not at once", S.Phase == "wait" && S.At > ::T.now + 60);
		::T.now = S.At;
		Tick();
		Tick(S.Warn + 0.1);
		Check("canister fired", Count("env_headcrabcanister") == 1);
		S.Can.scope.Landed();
		Check("guns inside", Count("weapon_rpg") == 1 && Count("weapon_crossbow") == 1 && Count("item_healthkit") == 1);
		Check("two AKs", Count("weapon_cubemap") == 2);
		local outlined = Count("prop_dynamic_ornament");
		Check("canister outlined", outlined == 1);
		S.Can.scope.Landed();
		Check("only once each", Count("weapon_rpg") == 1);
		Check("the next one is due", S.Phase == "wait" && S.At > ::T.now + 60);
		::T.now = S.At;
		Tick();
		Tick(S.Warn + 0.1);
		Tick(S.Flight + S.Late + 0.1);
		Check("lands without a report", Count("weapon_rpg") == 2 && S.Phase == "wait");
	},

	supply_drop_indoors = function() {
		foreach (i, x in [ 500, 900 ]) {
			local gun = Ent("weapon_smg1");
			gun.origin = Vector(x, 0, 0);
		}
		::T.trace = function(t) {
			if (t.end.z < t.start.z - 100) {
				t.hit = true;
				t.pos = Vector(t.start.x, t.start.y, 0);
			} else if (t.end.z > t.start.z + 1000) {
				t.hit = true;
				t.fraction = t.start.x > 700 ? 0.1 : 0.01;
			}
		};
		local spot = ::HyperSupply.Landing();
		Check("takes the high roof", spot != null && spot.pos.x == 900 && !spot.sky);
	},

	death_goes_dark = function() {
		local p = MakePlayer(1);
		local bot = MakePlayer(2, 0, 0, 0, true);
		p.props["m_Local.m_iHideHUD"] <- 2048;
		foreach (id in [ 1, 2 ])
			Fire("player_death", { userid = id, attacker = id });
		Check("red screen hidden", p.props["m_Local.m_iHideHUD"] == 2056);
		Check("blackout", p.inputs.top().input == "SetFogController" && p.inputs.top().param == "hyperdm_blackout");
		Check("bots skipped", !(bot.entindex() in ::HyperDeath.Dead));
		Spawn(p);
		Check("back on spawn", p.props["m_Local.m_iHideHUD"] == 2048 && p.inputs.top().param != "hyperdm_blackout");
	},

	win_at_the_goal = function() {
		local W = ::HyperWin;
		local p = MakePlayer(1);
		local bot = MakePlayer(2, 300, 0, 3, true);
		Scores(3, W.Goal);
		Tick();
		Check("resistance", W.Winner == "resistance" && p.overlay == ::HyperHud.Material + "win_resistance");
		::HyperHud.Arc(p, Vector(100, 0, 0));
		Check("no hit hides the title", p.overlay == ::HyperHud.Material + "win_resistance");
		Check("music for the human alone", ::T.sounds.filter(@(i, s) s.sound == W.Music.resistance && s.ent == p).len() == 1 && ::T.sounds.filter(@(i, s) s.ent == bot).len() == 0);
		Check("one camera, for the human", Count("point_viewcontrol") == 1);
		Check("nobody moves or dies", (p.GetFlags() & 64) && (bot.GetFlags() & 64) && bot.props.m_takedamage == 0);
		Check("not over yet", Count("game_end") == 0);
		Wait(W.Lasts + 0.5);
		Check("the game ends once", Count("game_end") == 1);
		Wait(1.0);
		Check("and only once", Count("game_end") == 1);
	},

	win_on_time = function() {
		local W = ::HyperWin;
		MakePlayer(1);
		Scores(5, 5);
		::T.cvars.mp_timelimit <- 8;
		::T.now = 419.0;
		Tick();
		Check("plays on", W.Winner == null);
		::T.now = 420.0;
		Tick();
		Check("draw", W.Winner == "draw");
	},

	win_never_without_limit = function() {
		MakePlayer(1);
		Scores(5, 0);
		::T.cvars.mp_timelimit <- 0;
		::T.now = 9000.0;
		Tick();
		Check("plays on", ::HyperWin.Winner == null);
	},

	win_films_late_joiners = function() {
		MakePlayer(1);
		Scores(::HyperWin.Goal, 0);
		Tick();
		local late = MakePlayer(3, 100);
		Wait(0.5);
		Check("combine", late.overlay == ::HyperHud.Material + "win_combine" && Count("point_viewcontrol") == 2);
	},

	win_view_holds_every_spot = function() {
		local W = ::HyperWin;
		local spots = [ Vector(0, 0, 0), Vector(4000, 100, 0), Vector(2000, -900, 600), Vector(-300, 1500, 50) ];
		foreach (turn in W.Turns) {
			local frame = W.Frame(spots, turn);
			local angles = QAngle(W.Pitch, turn, 0);
			local eye = frame.mid - angles.Forward() * frame.away;
			local wide = tan(W.Fov * 0.00872665) * 0.75 / W.Shape;
			foreach (spot in spots) {
				local rel = spot - eye;
				local deep = rel.Dot(angles.Forward());
				Check("in view", deep > 0 && fabs(rel.Dot(angles.Left())) / deep < wide && fabs(rel.Dot(angles.Up())) / deep < wide * W.Shape);
			}
		}
	},

	win_shows_the_worst_spot_first = function() {
		local W = ::HyperWin;
		Check("the pile", W.Worst([ Vector(5000, 0, 0), Vector(100, 0, 0), Vector(0, 0, 0) ]).x < 200);
		Check("nobody died", W.Worst([]) == null);
	}
});
