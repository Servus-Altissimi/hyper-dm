// Double tap left or right for a side dash: untouchable while it lasts, then a short slow. All but the tap and the sound is as in Hyper Dead 4 Lyfe.
::HyperDash <- {
	Id = "dash",
	// Seconds from one press to the next. The 0.3 of the original goes off by itself in a fight here.
	Tap = 0.18,
	Speed = 450.0,
	Boost = 2.16,
	Lasts = 0.2,
	Slow = 0.6,
	SlowFor = 0.5,
	Rest = 0.8,
	Sound = "weapons/iceaxe/iceaxe_swing1.wav",

	GhostEvery = 0.06,
	GhostMax = 4,
	GhostLife = 0.35,
	GhostColor = "225 215 195",
	GhostAlpha = 150,
	GhostBack = 56.0,
	Poses = 6,

	State = {}
}

function HyperDash::Precache() {
	PrecacheSound(Sound);
}

function HyperDash::StateOf(p) {
	local id = p.entindex();
	if (!(id in State) || State[id].p != p)
		State[id] <- { p = p, keys = 0, tapped = 0, tapAt = -1.0, phase = "", till = 0.0, readyAt = 0.0, safe = false, way = null, ghosts = 0, ghostAt = 0.0 };
	return State[id];
}

// The side key tapped twice, or 0. The other side in between starts over, so strafing never dashes.
function HyperDash::Tapped(s, pressed, now) {
	foreach (key in [ HyperKey.MOVELEFT, HyperKey.MOVERIGHT ]) {
		if (!(pressed & key))
			continue;
		local twice = s.tapped == key && now - s.tapAt <= Tap;
		s.tapped = twice ? 0 : key;
		s.tapAt = now;
		if (twice)
			return key;
	}
	return 0;
}

function HyperDash::Begin(p, s, key, now) {
	// The game's Left() points right.
	s.way = QAngle(0, p.EyeAngles().y, 0).Left() * (key == HyperKey.MOVELEFT ? -1.0 : 1.0);
	p.SetAbsVelocity(s.way * Speed + Vector(0, 0, p.GetAbsVelocity().z));
	NetProps.SetPropFloat(p, "m_flLaggedMovementValue", Boost);
	s.safe = NetProps.GetPropInt(p, "m_takedamage") == 2;
	if (s.safe)
		NetProps.SetPropInt(p, "m_takedamage", 0);
	s.phase = "dash";
	s.till = now + Lasts;
	s.readyAt = now + Rest;
	s.ghosts = 0;
	s.ghostAt = now;
	EmitSoundEx({ sound_name = Sound, entity = p, channel = 0, volume = 0.8, sound_level = 75, pitch = 85 });
}

function HyperDash::Expose(p, s) {
	// Someone who just spawned stays protected for as long as that lasts.
	if (s.safe && !(p.entindex() in ::HyperSpawn.Guarded))
		NetProps.SetPropInt(p, "m_takedamage", 2);
	s.safe = false;
}

function HyperDash::End(p, s) {
	if (s.phase == "")
		return;
	Expose(p, s);
	s.phase = "";
	NetProps.SetPropFloat(p, "m_flLaggedMovementValue", 1.0);
}

function HyperDash::Ghost(p, s, now) {
	s.ghostAt = now + GhostEvery;
	s.ghosts++;
	local ghost = SpawnEntityFromTable("prop_dynamic_override", { model = p.GetModelName(), origin = p.GetOrigin() - s.way * GhostBack, angles = QAngle(0, p.EyeAngles().y, 0),
	                                                               skin = p.GetSkin(), solid = 0, disableshadows = 1, rendermode = 5, renderamt = GhostAlpha, rendercolor = GhostColor });
	NetProps.SetPropInt(ghost, "m_nSequence", NetProps.GetPropInt(p, "m_nSequence"));
	NetProps.SetPropFloat(ghost, "m_flCycle", NetProps.GetPropFloat(p, "m_flCycle"));
	NetProps.SetPropFloat(ghost, "m_flPlaybackRate", 0.0);
	for (local i = 0; i < Poses; i++)
		NetProps.SetPropFloatArray(ghost, "m_flPoseParameter", NetProps.GetPropFloatArray(p, "m_flPoseParameter", i), i);
	EntFireByHandle(ghost, "DisableCollision", "", 0.0, null, null);
	for (local i = 1; i <= 3; i++)
		EntFireByHandle(ghost, "Alpha", (GhostAlpha * (3 - i) / 3).tostring(), GhostLife * i / 4.0, null, null);
	EntFireByHandle(ghost, "Kill", "", GhostLife, null, null);
}

function HyperDash::Tick(now) {
	foreach (p in ::HyperDM.Players()) {
		if (IsPlayerABot(p))
			continue;
		local s = StateOf(p);
		local keys = NetProps.GetPropInt(p, "m_nButtons");
		local pressed = keys & ~s.keys;
		s.keys = keys;
		if (!::HyperDM.Playing(p)) {
			End(p, s);
			continue;
		}
		local key = Tapped(s, pressed, now);
		if (s.phase == "dash" && now >= s.till) {
			Expose(p, s);
			s.phase = "slow";
			s.till = now + SlowFor;
			NetProps.SetPropFloat(p, "m_flLaggedMovementValue", Slow);
		}
		else if (s.phase == "slow" && now >= s.till)
			End(p, s);
		if (key != 0 && s.phase == "" && now >= s.readyAt && NetProps.GetPropEntity(p, "m_hGroundEntity") != null)
			Begin(p, s, key, now);
		if (s.phase == "dash" && s.ghosts < GhostMax && now >= s.ghostAt)
			Ghost(p, s, now);
	}
}

function HyperDash::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p.entindex() in State) {
		End(p, StateOf(p));
		NetProps.SetPropFloat(p, "m_flLaggedMovementValue", 1.0);
	}
}

function HyperDash::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p.entindex() in State)
		delete State[p.entindex()];
}

::HyperDM.Register(HyperDash);
