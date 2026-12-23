const WIN_FOG = "hyperdm_win";
const FROZEN = 64;

// The end of a match: the winner's name over a view from above and outside of the whole map with its dead, then the game's own scoreboard.
::HyperWin <- {
	Id = "win",
	// The match ends this many seconds before mp_timelimit, which leaves room for the view.
	Spare = 60,
	// Points that win at once.
	Goal = 100,
	CheckEvery = 0.25,
	// The most bodies compared for the worst spot.
	Sample = 40,
	Lasts = 8.0,
	Music = { combine = "#music/hl2_song20_submix0.mp3", resistance = "#music/hl2_song23_suitsong3.mp3", draw = "#music/hl2_song23_suitsong3.mp3" },
	Hit = "ambient/atmosphere/cave_hit4.wav",
	FadeIn = 0.9,
	Every = 0.25,

	Pitch = 38.0,
	Fov = 30,
	// Half the picture's height over half its width.
	Shape = 0.5625,
	Margin = 1.12,
	Turns = [ 45.0, 135.0, 225.0, 315.0 ],
	// The camera swings this far while the view lasts.
	Swing = 14.0,
	// It first shows the worst spot this many units wide, then pulls back to the whole map.
	Close = 800.0,
	Reach = 400.0,
	Stay = 2.6,
	Pull = 2.2,
	// The title takes the top of the picture.
	Lower = 0.08,
	Eyes = 24,

	Winner = null,
	Began = 0.0,
	NextAt = 0.0,
	CheckAt = 0.0,
	Done = false,
	View = null,
	Cameras = {}
}

function HyperWin::Precache() {
	PrecacheSound(Hit);
	foreach (song in Music)
		PrecacheSound(song);
}

// To this player alone, equally loud wherever the camera is.
function HyperWin::Play(p, sound, channel, volume) {
	EmitSoundEx({ sound_name = sound, entity = p, channel = channel, volume = volume, sound_level = 0, filter_type = 4 });
}

function HyperWin::Length() {
	local limit = Convars.GetInt("mp_timelimit") * 60;
	return limit > Spare ? limit - Spare : 0;
}

function HyperWin::Leader() {
	local combine = ::HyperHud.Score(HyperTeam.COMBINE), rebels = ::HyperHud.Score(HyperTeam.REBELS);
	return combine == rebels ? "draw" : (combine > rebels ? "combine" : "resistance");
}

function HyperWin::Over(now) {
	foreach (team in [ HyperTeam.COMBINE, HyperTeam.REBELS ])
		if (::HyperHud.Score(team) >= Goal)
			return true;
	return Length() > 0 && ::HyperHud.Left(now) <= 0.0;
}

function HyperWin::Dead() {
	local list = [];
	foreach (body in ::HyperCorpse.Bodies)
		if (body.handle != null && body.handle.IsValid())
			list.append(body.handle.GetOrigin());
	return list;
}

function HyperWin::Spawns() {
	local list = [];
	foreach (name in [ "info_player_deathmatch", "info_player_combine", "info_player_rebel" ]) {
		local e = null;
		while ((e = Entities.FindByClassname(e, name)) != null)
			list.append(e.GetOrigin());
	}
	return list;
}

// The spots that nothing hides from a camera on that side.
function HyperWin::Open(spots, turn) {
	local back = QAngle(Pitch, turn, 0).Forward() * -4000.0;
	return spots.filter(function(i, spot) {
		local t = { start = spot + Vector(0, 0, 24), end = spot + back, mask = HyperMask.BRUSH };
		TraceLineEx(t);
		// Sky, 4, hides nothing.
		return !t.hit || (("surface_flags" in t) && (t.surface_flags & 4));
	});
}

// The body with the most others around it.
function HyperWin::Worst(dead) {
	local worst = null, most = 0;
	local step = dead.len() / Sample + 1;
	dead = dead.filter(@(i, _) i % step == 0);
	foreach (spot in dead) {
		local n = 0;
		foreach (other in dead)
			if ((other - spot).Length() < Reach)
				n++;
		if (n > most) {
			most = n;
			worst = spot;
		}
	}
	return worst;
}

// The centre of all spots as seen from that side, and the distance that gets them all in.
function HyperWin::Frame(spots, turn) {
	local angles = QAngle(Pitch, turn, 0);
	local axes = [ angles.Forward(), angles.Left(), angles.Up() ];
	local low = [ 1e9, 1e9, 1e9 ], high = [ -1e9, -1e9, -1e9 ];
	foreach (spot in spots)
		foreach (i, axis in axes) {
			local at = spot.Dot(axis);
			if (at < low[i])
				low[i] = at;
			if (at > high[i])
				high[i] = at;
		}
	local mid = Vector(0, 0, 0);
	foreach (i, axis in axes)
		mid += axis * ((low[i] + high[i]) * 0.5);
	// The game widens a field of view given for a 4 by 3 screen.
	local wide = tan(Fov * 0.00872665) * 0.75 / Shape;
	local across = (high[1] - low[1]) * 0.5 / wide, down = (high[2] - low[2]) * 0.5 / (wide * Shape * (1.0 - Lower));
	return { mid = mid, away = ((across > down ? across : down) + (high[0] - low[0]) * 0.5) * Margin };
}

function HyperWin::Pulled(now) {
	local share = View.worst == null ? 1.0 : (now - Began - Stay) / Pull;
	share = share < 0.0 ? 0.0 : (share > 1.0 ? 1.0 : share);
	// The curve the game widens a view with.
	return share * share * (3.0 - 2.0 * share);
}

function HyperWin::Place(now) {
	local share = (now - Began) / Lasts;
	local angles = QAngle(Pitch, View.turn + Swing * ((share > 1.0 ? 1.0 : share) - 0.5), 0);
	local raise = View.away * tan(Fov * 0.00872665) * 0.75 * Lower;
	local eye = View.mid - angles.Forward() * View.away + angles.Up() * raise;
	local pulled = Pulled(now);
	if (pulled < 1.0) {
		local way = View.worst - eye;
		local pitch = atan2(-way.z, way.Length2D()) * 57.29578, yaw = atan2(way.y, way.x) * 57.29578;
		local aside = yaw - angles.y;
		while (aside > 180.0)
			aside -= 360.0;
		while (aside < -180.0)
			aside += 360.0;
		angles = QAngle(pitch + (angles.x - pitch) * pulled, angles.y + aside * (1.0 - pulled), 0);
	}
	return { angles = angles, eye = eye };
}

// Players only hear of things near their eyes, so the map gets eyes all over.
function HyperWin::Watch(spots) {
	local step = spots.len() / Eyes + 1;
	local anchor = SpawnEntityFromTable("info_target", { targetname = "hyperdm_win_anchor", origin = View.seat });
	anchor.AddEFlags(128);
	for (local i = 0; i < spots.len(); i += step) {
		local name = "hyperdm_win_eye" + i;
		local eye = SpawnEntityFromTable("point_camera", { targetname = name, origin = spots[i] + Vector(0, 0, 64) });
		SpawnEntityFromTable("info_camera_link", { target = "hyperdm_win_anchor", PointCamera = name });
		EntFireByHandle(eye, "SetOff", "", 0.05, null, null);
	}
}

function HyperWin::Film(p, spot) {
	local id = p.entindex();
	if (id in Cameras && Cameras[id].IsValid())
		return;
	local camera = SpawnEntityFromTable("point_viewcontrol", { origin = spot.eye, angles = spot.angles, spawnflags = 4 | 8, wait = 100 });
	Cameras[id] <- camera;
	::HyperDeath.Clear(p);
	::HyperDeath.Fog(p, WIN_FOG);
	camera.AcceptInput("Enable", "", p, p);
	ScreenFade(p, 0, 0, 0, 255, FadeIn, 0.1, 1 | 16);
	p.SetScriptOverlayMaterial(::HyperHud.Material + "win_" + Winner);
	Play(p, Hit, 6, 0.5);
	Play(p, Music[Winner], 0, 0.9);
}

function HyperWin::Zoom(p, now) {
	local pulling = now >= Began + Stay;
	NetProps.SetPropInt(p, "m_iFOVStart", View.near);
	NetProps.SetPropFloat(p, "m_flFOVTime", Began + Stay);
	NetProps.SetPropFloat(p, "m_Local.m_flFOVRate", pulling ? Pull : 0.0);
	NetProps.SetPropInt(p, "m_iFOV", pulling ? Fov : View.near);
}

function HyperWin::Hold(p) {
	p.AddFlag(FROZEN);
	NetProps.SetPropInt(p, "m_takedamage", 0);
}

function HyperWin::Finish(now) {
	Winner = Leader();
	Began = now;
	local dead = Dead();
	local spots = Spawns();
	spots.extend(dead);
	foreach (p in ::HyperDM.Players())
		if (::HyperDM.Playing(p))
			spots.append(p.GetOrigin());
	local best = -1, turn = Turns[0];
	foreach (side in Turns) {
		local open = Open(dead.len() > 0 ? dead : spots, side).len();
		if (open > best) {
			best = open;
			turn = side;
		}
	}
	View = Frame(spots, turn);
	View.turn <- turn;
	local seen = Open(dead, turn);
	View.worst <- Worst(seen.len() > 0 ? seen : dead);
	View.near <- View.worst == null ? Fov : (atan(Close * 0.5 / View.away * Shape / 0.75) * 114.59156 + 0.5).tointeger();
	View.seat <- spots[0] + Vector(0, 0, 64);
	SpawnEntityFromTable("env_fog_controller", { targetname = WIN_FOG, fogenable = 0, farz = 60000.0 });
	Watch(spots);
	::HyperClarity.ScanAt = now + 1000.0;
	foreach (id, entry in clone ::HyperClarity.Marked)
		::HyperClarity.Unmark(id);
	::HyperChat.VoteNext(Lasts - 0.5);
	::HyperDM.Log("match over: " + Winner);
}

function HyperWin::Tick(now) {
	if (Winner == null) {
		if (now < CheckAt)
			return;
		CheckAt = now + CheckEvery;
		if (!::HyperDM.Teamplay() || !Over(now))
			return;
		Finish(now);
	}
	local spot = Place(now);
	foreach (id, camera in Cameras)
		if (camera.IsValid()) {
			camera.SetAbsOrigin(spot.eye);
			camera.SetAbsAngles(spot.angles);
			NetProps.SetPropVector(camera, "m_vecViewOffset", View.seat - spot.eye);
		}
	if (now < NextAt)
		return;
	NextAt = now + Every;
	foreach (p in ::HyperDM.Players()) {
		Hold(p);
		if (IsPlayerABot(p))
			continue;
		Film(p, spot);
		Zoom(p, now);
	}
	if (Done || now < Began + Lasts)
		return;
	Done = true;
	SpawnEntityFromTable("game_end", {}).AcceptInput("EndGame", "", null, null);
}

::HyperDM.Register(HyperWin);
