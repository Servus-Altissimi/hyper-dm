enum HyperKey { ATTACK = 1, JUMP = 2, DUCK = 4, FORWARD = 8, BACK = 16, MOVELEFT = 512, MOVERIGHT = 1024, ALT2 = 32768 }
enum HyperDmg { BLAST = 64, CLUB = 128, ALWAYSGIB = 8192 }
enum HyperMove { NOCLIP = 8, LADDER = 9, OBSERVER = 10 }

::HyperDM <- {
	Files = [ "hyperdm_moves", "hyperdm_wall", "hyperdm_fx" ],

	TickDelay = -1,
	TapWindow = 0.3,
	Key = HyperKey.ALT2,

	StaminaMax = 100.0,
	StaminaRegen = 30.0,
	StaminaDelay = 0.6,
	Cost = { dash = 20.0, slide = 15.0, heavy = 35.0, kick = 25.0, jump = 15.0, dive = 30.0 },

	DashSpeed = 600.0,
	DashBoost = 2.0,
	DashTime = 0.25,
	DashCooldown = 0.6,
	DashDamage = 10,
	DashPush = 350.0,
	DashLift = 160.0,

	SlideSpeed = 520.0,
	SlideBoost = 1.6,
	SlideTime = 0.8,
	SlideFriction = 0.15,

	HeavyStillSpeed = 60.0,
	HeavySpeed = 850.0,
	HeavyBoost = 3.0,
	HeavyTime = 0.45,
	HeavyDamage = 40,
	HeavyPush = 700.0,
	HeavyLift = 300.0,

	HitRange = 72.0,
	HitDot = 0.3,
	BodyLow = 12.0,
	BodyHigh = 64.0,

	ExtraJumps = 1,
	JumpSpeed = 300.0,
	JumpAirDelay = 0.12,

	AirKicks = 1,
	KickSpeed = 560.0,
	KickLift = 90.0,
	KickGravity = 0.45,
	KickTime = 0.4,
	KickDamage = 55,
	KickPush = 600.0,
	KickLaunchUp = 250.0,
	KickDot = 0.2,
	BounceBack = 180.0,
	BounceUp = 240.0,
	WallKickReach = 48.0,
	RefundOnHit = true,

	DiveKeys = [ HyperKey.MOVELEFT, HyperKey.MOVERIGHT ],
	DiveSpeed = 450.0,
	DiveBoost = 1.8,
	DiveTime = 0.2,
	DiveGod = 0.25,
	DiveSlow = 0.6,
	DiveSlowTime = 0.5,
	DiveCooldown = 0.8,

	WallRunReach = 40.0,
	WallRunMinSpeed = 150.0,
	WallRunGravity = 0.12,
	WallRunHop = 70.0,
	WallRunDrain = 25.0,
	WallRunRoll = 12.0,
	WallJumpForward = 360.0,
	WallJumpAway = 220.0,
	WallJumpUp = 300.0,
	WallKickSpeed = 1.5,
	WallKickDamage = 2.0,
	WallKickGrace = 0.35,

	BaseSpeed = 1.1,
	RunBuild = 0.2,
	RunRamp = 4.0,
	RunMinSpeed = 150.0,

	StackBonus = 0.05,
	StackMax = 6,
	StackSeconds = 10.0,
	KillRefund = 20.0,

	HyperKills = 3,
	HyperWindow = 6.0,
	HyperSeconds = 5.0,
	HyperBoost = 1.3,
	HyperTrail = "sprites/bluelaser1.vmt",
	HyperTrailColor = "255 176 60",

	ParryRange = 110.0,
	ParryScale = 1.5,
	ParryMin = 900.0,
	Projectiles = [ "rpg_missile", "grenade_ar2", "npc_grenade_frag", "crossbow_bolt", "prop_combine_ball" ],

	GloryHealth = 25,
	GlorySeconds = 3.0,
	GloryPulse = 0.35,
	GloryHeal = 25,
	GloryMaxHealth = 150,
	GloryRadius = 250.0,
	GloryDamage = 30,
	GloryPush = 600.0,
	GloryLift = 250.0,

	ShockRings = 3,
	ShockRadius = 450.0,
	ShockGap = 0.15,
	ShockDamage = 25,
	ShockPush = 650.0,
	ShockLift = 250.0,

	BlastSprite = "sprites/zerogxplode.vmt",
	BlastScale = 2.5,
	BlastLife = 0.9,

	HudChannel = 3,
	HudColor = "255 176 60",
	HudHyperColor = "225 215 195",
	HudEvery = 0.2,
	HudX = -1.0,
	HudY = 0.92,
	HudCells = 10,

	Sounds = {
		Dash = "player/suit_sprint.wav",
		Kick = "weapons/stunstick/stunstick_swing1.wav",
		Hit = "physics/body/body_medium_impact_hard1.wav",
		Jump = "weapons/physcannon/energy_bounce1.wav",
		Deny = "buttons/button10.wav",
		Stamina = "buttons/blip1.wav",
		Parry = "weapons/physcannon/superphys_launch1.wav",
		Hyper = "ambient/energy/zap1.wav",
		Glory = "ambient/explosions/explode_4.wav",
		Reel = "ambient/energy/spark1.wav",
		Shock = "ambient/explosions/explode_8.wav"
	},

	State = {},
	Shocks = [],
	LastTick = 0.0,
	HudAt = 0.0,
	Hud = null
}

function HyperDM::Log(msg) {
	printl("[HyperDM] " + msg);
}

function HyperDM::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
	PrecacheModel(HyperTrail);
	PrecacheModel(BlastSprite);
}

function HyperDM::EnsureTick() {
	local ent = Entities.FindByName(null, "hyperdm_tick");
	if (ent == null) {
		ent = SpawnEntityFromTable("info_target", { targetname = "hyperdm_tick" });
		ent.ValidateScriptScope();
		ent.GetScriptScope().HyperThink <- function() { return ::HyperDM.Tick(); };
		AddThinkToEnt(ent, "HyperThink");
		Log("tick armed");
	}
	if (Hud == null || !Hud.IsValid())
		Hud = SpawnEntityFromTable("game_text", { targetname = "hyperdm_hud", channel = HudChannel, x = HudX, y = HudY,
		                                          effect = 0, color = HudColor, holdtime = HudEvery + 0.15,
		                                          fadein = 0.0, fadeout = 0.05, spawnflags = 0, message = " " });
}

function HyperDM::Tick() {
	local now = Time();
	local dt = now - LastTick;
	if (dt <= 0.0 || dt > 0.25)
		dt = 0.015;
	LastTick = now;
	local hud = now >= HudAt;
	if (hud)
		HudAt = now + HudEvery;
	local p = null;
	while ((p = Entities.FindByClassname(p, "player")) != null) {
		if (!Playing(p))
			continue;
		local s = StateOf(p);
		try { Update(p, s, now, dt); } catch (e) { Log("update failed for " + p.entindex() + ": " + e); }
		try { Reel(p, s, now); } catch (e) { Log("reel failed: " + e); }
		if (hud)
			try { ShowHud(p, s, now); } catch (e) { Log("hud failed: " + e); }
	}
	if (Shocks.len() > 0)
		try { ShockTick(now); } catch (e) { Log("shock failed: " + e); }
	return TickDelay;
}

function HyperDM::Playing(p) {
	if (p == null || !p.IsValid() || !p.IsAlive())
		return false;
	return p.GetTeam() != 1 && p.GetMoveType() != HyperMove.OBSERVER;
}

function HyperDM::StateOf(p) {
	local id = p.entindex();
	if (!(id in State))
		State[id] <- { prev = 0, ground = true, airSince = 0.0, tapAt = -1.0, tapKey = 0,
		               stamina = StaminaMax, spentAt = -10.0,
		               move = "", moveUntil = 0.0, moveDir = null, hits = {}, dashCooldownUntil = 0.0,
		               jumps = ExtraJumps, kicks = AirKicks, kick = false, kickUntil = 0.0, kickDir = null, kickLaunch = false,
		               wallRun = false, wallSide = 0, wallRunAt = -10.0,
		               tapAtSide = -1.0, tapKeySide = 0, dive = "", diveUntil = 0.0, diveCooldownUntil = 0.0, godUntil = 0.0,
		               engineLag = 1.0, appliedLag = 1.0, runSince = -1.0,
		               stacks = 0, stackUntil = 0.0, kills = [], hyperUntil = 0.0, trail = null,
		               reelUntil = 0.0, reelAt = 0.0, parried = {}, dt = 0.015 };
	return State[id];
}

function HyperDM::Forget(p) {
	local id = p.entindex();
	if (id in State) {
		local s = State[id];
		if (s.trail != null && s.trail.IsValid())
			s.trail.Kill();
		delete State[id];
	}
}

function HyperDM::Hyper(s, now) {
	return now < s.hyperUntil;
}

function HyperDM::Regen(p, s, now, dt) {
	if (s.stamina >= StaminaMax)
		return;
	local hyper = Hyper(s, now);
	if (!hyper && now - s.spentAt < StaminaDelay)
		return;
	s.stamina += (hyper ? StaminaRegen * 3.0 : StaminaRegen) * dt;
	if (s.stamina >= StaminaMax) {
		s.stamina = StaminaMax;
		EmitSoundOn(Sounds.Stamina, p);
	}
}

function HyperDM::Spend(p, s, move) {
	local cost = Cost[move];
	if (s.stamina < cost) {
		EmitSoundOn(Sounds.Deny, p);
		return false;
	}
	s.stamina -= cost;
	s.spentAt = Time();
	return true;
}

function HyperDM::Refund(s, amount) {
	s.stamina += amount;
	if (s.stamina > StaminaMax)
		s.stamina = StaminaMax;
}

function HyperDM::Buttons(p) {
	try { return NetProps.GetPropInt(p, "m_nButtons"); } catch (e) { return 0; }
}

function HyperDM::Update(p, s, now, dt) {
	local buttons = Buttons(p);
	local pressed = buttons & ~s.prev;
	s.prev = buttons;
	s.dt = dt;

	Regen(p, s, now, dt);
	if (s.hyperUntil > 0.0 && now >= s.hyperUntil)
		EndHyper(p, s);
	if (s.stacks > 0 && now >= s.stackUntil)
		s.stacks = 0;
	if (s.godUntil > 0.0 && now >= s.godUntil)
		Mortal(p, s);
	TrackRun(p, s, now);
	ApplyLag(p, s, now);

	if (p.GetMoveType() == HyperMove.LADDER || p.GetMoveType() == HyperMove.NOCLIP) {
		EndKick(p, s, false);
		EndMove(p, s);
		EndWallRun(p, s);
		return;
	}

	local onGround = (p.GetFlags() & 1) != 0;
	if (onGround && !s.ground)
		Land(p, s);
	if (!onGround && s.ground)
		s.airSince = now;
	s.ground = onGround;

	local side = DiveTriggered(s, pressed, now);
	if (s.dive != "")
		DiveUpdate(p, s, now);
	if (s.dive == "dash")
		return;
	if (side != 0 && s.dive == "" && onGround && s.move == "" && !s.kick && now >= s.diveCooldownUntil) {
		StartDive(p, s, side, now);
		return;
	}

	if (s.move != "") {
		local over = now >= s.moveUntil;
		if (s.move == "slide" && (!(buttons & HyperKey.DUCK) || !onGround))
			over = true;
		if (over)
			EndMove(p, s);
		else
			MoveCheck(p, s);
	}
	if (s.kick) {
		if (onGround || now > s.kickUntil)
			EndKick(p, s, false);
		else
			KickCheck(p, s);
	}

	local jumped = false;
	if (!onGround && !s.kick)
		jumped = WallRunUpdate(p, s, buttons, pressed, now);
	else if (s.wallRun)
		EndWallRun(p, s);

	if (!jumped && !onGround && !s.wallRun && (pressed & HyperKey.JUMP) && s.jumps > 0 && now - s.airSince >= JumpAirDelay)
		DoubleJump(p, s);

	if (Triggered(s, pressed, now) && s.dive == "") {
		if (onGround) {
			local vel = p.GetAbsVelocity();
			local speed = Vector(vel.x, vel.y, 0).Length();
			if (buttons & HyperKey.DUCK)
				StartMove(p, s, buttons, now, "slide");
			else if (speed < HeavyStillSpeed)
				StartMove(p, s, buttons, now, "heavy");
			else if (now >= s.dashCooldownUntil || Hyper(s, now))
				StartMove(p, s, buttons, now, "dash");
		} else if (s.kicks > 0)
			StartKick(p, s, now);
		else
			EmitSoundOn(Sounds.Deny, p);
	}
}

function HyperDM::Triggered(s, pressed, now) {
	if (Key != 0 && (pressed & Key))
		return true;
	if (!(pressed & HyperKey.FORWARD))
		return false;
	if (s.tapKey == HyperKey.FORWARD && now - s.tapAt <= TapWindow) {
		s.tapAt = -1.0;
		return true;
	}
	s.tapKey = HyperKey.FORWARD;
	s.tapAt = now;
	return false;
}

function HyperDM::DiveTriggered(s, pressed, now) {
	foreach (key in DiveKeys) {
		if (!(pressed & key))
			continue;
		if (s.tapKeySide == key && now - s.tapAtSide <= TapWindow) {
			s.tapAtSide = -1.0;
			return key == HyperKey.MOVERIGHT ? 1 : -1;
		}
		s.tapKeySide = key;
		s.tapAtSide = now;
	}
	return 0;
}

function HyperDM::Land(p, s) {
	s.jumps = ExtraJumps;
	s.kicks = AirKicks;
	EndKick(p, s, false);
	EndWallRun(p, s);
}

function HyperDM::TrackRun(p, s, now) {
	local vel = p.GetAbsVelocity();
	if (Vector(vel.x, vel.y, 0).Length() >= RunMinSpeed) {
		if (s.runSince < 0.0)
			s.runSince = now;
	} else
		s.runSince = -1.0;
}

function HyperDM::ApplyLag(p, s, now) {
	local cur = GetLag(p);
	if (fabs(cur - s.appliedLag) > 0.001)
		s.engineLag = cur;
	local mult = BaseSpeed;
	if (s.move == "dash") mult *= DashBoost;
	else if (s.move == "slide") mult *= SlideBoost;
	else if (s.move == "heavy") mult *= HeavyBoost;
	if (s.dive == "dash") mult *= DiveBoost;
	else if (s.dive == "slow") mult *= DiveSlow;
	if (Hyper(s, now))
		mult *= HyperBoost;
	if (s.stacks > 0)
		mult *= 1.0 + StackBonus * s.stacks;
	if (s.runSince >= 0.0) {
		local build = (now - s.runSince) / RunRamp;
		if (build > 1.0) build = 1.0;
		mult *= 1.0 + RunBuild * build;
	}
	local want = s.engineLag * mult;
	if (fabs(want - cur) > 0.001) {
		SetLag(p, want);
		s.appliedLag = want;
	}
}

function HyperDM::GetLag(p) {
	local lag = 1.0;
	try { lag = NetProps.GetPropFloat(p, "m_flLaggedMovementValue"); } catch (e) {}
	return lag <= 0.0 ? 1.0 : lag;
}

function HyperDM::SetLag(p, value) {
	try { NetProps.SetPropFloat(p, "m_flLaggedMovementValue", value); } catch (e) {}
}

function HyperDM::ResetLag(p) {
	local id = p.entindex();
	if (!(id in State))
		return;
	local s = State[id];
	if (fabs(GetLag(p) - s.appliedLag) <= 0.001)
		SetLag(p, s.engineLag);
}

function HyperDM::ResetFall(p) {
	try { NetProps.SetPropFloat(p, "m_Local.m_flFallVelocity", 0.0); } catch (e) {}
}

function HyperDM::Gravity(p, g) {
	try { p.SetGravity(g); } catch (e) {}
}

function HyperDM::MoveDir(p, buttons) {
	local yaw = p.EyeAngles().y * 0.0174533;
	local forward = Vector(cos(yaw), sin(yaw), 0);
	local right = Vector(sin(yaw), -cos(yaw), 0);
	local dir = Vector(0, 0, 0);
	if (buttons & HyperKey.FORWARD) dir = dir + forward;
	if (buttons & HyperKey.BACK) dir = dir - forward;
	if (buttons & HyperKey.MOVERIGHT) dir = dir + right;
	if (buttons & HyperKey.MOVELEFT) dir = dir - right;
	if (dir.Length() < 0.1)
		return null;
	dir.Norm();
	return dir;
}

function HyperDM::Flat(v) {
	local f = Vector(v.x, v.y, 0);
	if (f.Length() < 0.001)
		return Vector(1, 0, 0);
	f.Norm();
	return f;
}

function HyperDM::Push(target, impulse) {
	target.SetAbsVelocity(target.GetAbsVelocity() + impulse);
}

function HyperDM::Enemy(p, other) {
	if (other == p || !Playing(other))
		return false;
	local teamplay = false;
	try { teamplay = Convars.GetBool("mp_teamplay"); } catch (e) {}
	return !teamplay || other.GetTeam() != p.GetTeam();
}

function HyperDM::Mark(set, ent) {
	local index = ent.entindex();
	if (index in set)
		return false;
	set[index] <- true;
	return true;
}

function HyperDM::Reach(from, dir, ent, range, dot) {
	local foot = ent.GetOrigin();
	local z = from.z;
	if (z < foot.z + BodyLow)
		z = foot.z + BodyLow;
	else if (z > foot.z + BodyHigh)
		z = foot.z + BodyHigh;
	local to = Vector(foot.x, foot.y, z) - from;
	local dist = to.Length();
	if (dist > range)
		return false;
	if (dist < 1.0)
		return true;
	to.Norm();
	return dir.Dot(to) >= dot;
}

function HyperDM::Targets(p, centre, dir, hits, dot) {
	local list = [];
	local ent = null;
	while ((ent = Entities.FindByClassnameWithin(ent, "player", centre, HitRange + BodyHigh)) != null) {
		if (Enemy(p, ent) && Reach(centre, dir, ent, HitRange, dot) && Mark(hits, ent))
			list.append(ent);
	}
	return list;
}

function HyperDM::OnGameEvent_player_spawn(params) {
	EnsureTick();
	local p = GetPlayerFromUserID(params.userid);
	if (p == null || !p.IsValid())
		return;
	Forget(p);
	Gravity(p, 1.0);
	try { p.SetFriction(1.0); } catch (e) {}
}

function HyperDM::OnGameEvent_player_death(params) {
	local victim = GetPlayerFromUserID(params.userid);
	local attacker = ("attacker" in params) ? GetPlayerFromUserID(params.attacker) : null;
	if (victim != null && victim.IsValid()) {
		try { Shockwave(victim); } catch (e) { Log("shockwave failed: " + e); }
		ResetLag(victim);
		Forget(victim);
	}
	if (attacker != null && attacker.IsValid() && attacker != victim && attacker.IsAlive())
		try { Scored(attacker); } catch (e) { Log("score failed: " + e); }
}

function HyperDM::OnGameEvent_player_hurt(params) {
	if (!("health" in params) || params.health <= 0 || params.health > GloryHealth)
		return;
	local p = GetPlayerFromUserID(params.userid);
	if (p != null && p.IsValid() && p.IsAlive())
		StartReel(p, StateOf(p));
}

function HyperDM::OnGameEvent_player_disconnect(params) {
	local p = GetPlayerFromUserID(params.userid);
	if (p != null && p.IsValid())
		Forget(p);
}

function HyperDM::Hook() {
	__CollectGameEventCallbacks(this);
}

foreach (file in HyperDM.Files)
	try { IncludeScript(file, getroottable()); } catch (e) { HyperDM.Log("could not include " + file + ": " + e); }

HyperDM.Precache();
HyperDM.Hook();
try { HyperDM.EnsureTick(); } catch (e) { HyperDM.Log("tick waits for a spawn: " + e); }
HyperDM.Log("loaded on " + GetMapName());
