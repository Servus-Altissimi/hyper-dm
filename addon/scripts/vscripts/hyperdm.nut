enum HyperKey { ATTACK = 1, FORWARD = 8, BACK = 16, MOVELEFT = 512, MOVERIGHT = 1024, ATTACK2 = 2048, RELOAD = 8192 }
enum HyperTeam { SPECTATOR = 1, COMBINE = 2, REBELS = 3 }
enum HyperDmg { BULLET = 2, CLUB = 128, SHOCK = 256 }
enum HyperMask { BRUSH = 16395, SOLID = 33636363, SHOT = 1174421507 }

::HyperDM <- {
	Files = [ "hyperdm_bots", "hyperdm_spawn", "hyperdm_feedback", "hyperdm_chat", "hyperdm_clarity", "hyperdm_balance", "hyperdm_look", "hyperdm_windows", "hyperdm_shafts", "hyperdm_showers", "hyperdm_rain", "hyperdm_puddles", "hyperdm_wet", "hyperdm_steps", "hyperdm_fx", "hyperdm_gore", "hyperdm_corpse",
	          "hyperdm_matter", "hyperdm_grav", "hyperdm_gluon", "hyperdm_statue", "hyperdm_props", "hyperdm_motion", "hyperdm_dash", "hyperdm_loot", "hyperdm_tau", "hyperdm_portal", "hyperdm_prize", "hyperdm_ak", "hyperdm_draw", "hyperdm_stick", "hyperdm_through", "hyperdm_supply", "hyperdm_death", "hyperdm_hud", "hyperdm_dials", "hyperdm_win", "hyperdm_sound", "hyperdm_sign", "hyperdm_skins" ],

	TickDelay = -1,
	HudX = -1.0,
	HudY = 0.72,
	HudColor = "225 215 195",

	Features = [],
	Roster = null,
	Userids = {},
	Texts = {},
	Blamed = {},
	BlamedAt = -1.0,
	Health = {},
	LastHurt = null,
	LastTick = 0.0,
	LastDelta = 0.015
}

function HyperDM::Log(msg) {
	printl("[HyperDM] " + msg);
}

// The map without what stands before its first underscore.
function HyperDM::Place() {
	return PlaceOf(GetMapName());
}

// "overwatch" for hyper_overwatch12 and for dm_overwatch.
function HyperDM::PlaceOf(map) {
	local at = map.find("_"), end = map.len();
	while (end > 0 && map[end - 1] >= '0' && map[end - 1] <= '9')
		end--;
	return map.slice(at == null ? 0 : at + 1, end);
}

function HyperDM::Register(feature) {
	Features.append(feature);
	__CollectGameEventCallbacks(feature);
	if ("Precache" in feature)
		try { feature.Precache(); } catch (e) { Log("precache failed: " + e); }
}

// What to deal damage with, so that the game's kill feed shows its icon of this name. It stands where the attacker does, as the victim is told where from.
function HyperDM::Blame(p, name) {
	if (!(name in Blamed) || !Blamed[name].IsValid()) {
		Blamed[name] <- SpawnEntityFromTable("info_target", { origin = p.GetCenter() });
		Blamed[name].KeyValueFromString("classname", name);
	}
	Blamed[name].SetAbsOrigin(p.GetCenter());
	BlamedAt = Time();
	return Blamed[name];
}

function HyperDM::EnsureTick() {
	if (Entities.FindByName(null, "hyperdm_tick") != null)
		return;
	local ent = SpawnEntityFromTable("info_target", { targetname = "hyperdm_tick" });
	ent.ValidateScriptScope();
	ent.GetScriptScope().HyperThink <- function() { return ::HyperDM.Tick(); };
	AddThinkToEnt(ent, "HyperThink");
}

function HyperDM::Tick() {
	local now = Time();
	local dt = now - LastTick;
	LastDelta = (dt <= 0.0 || dt > 0.25) ? 0.015 : dt;
	LastTick = now;
	// Nobody comes or goes during a tick.
	Roster = List();
	// Kits and chargers heal without telling.
	foreach (p in Roster)
		Health[p.entindex()] <- p.GetHealth();
	foreach (feature in Features)
		if ("Tick" in feature)
			try { feature.Tick(now); } catch (e) { Log("tick failed in " + feature.Id + ": " + e); }
	Roster = null;
	return TickDelay;
}

function HyperDM::Players() {
	return Roster == null ? List() : Roster;
}

function HyperDM::List() {
	local list = [];
	// Players have the first entity numbers; searching the map for them costs a slow server its frame.
	for (local i = 1; i <= MaxClients(); i++) {
		local p = PlayerInstanceFromIndex(i);
		if (p != null && p.IsValid())
			list.append(p);
	}
	return list;
}

function HyperDM::Humans() {
	local n = 0;
	foreach (p in Players())
		if (!IsPlayerABot(p))
			n++;
	return n;
}

function HyperDM::Playing(p) {
	if (p == null || !p.IsValid() || !p.IsAlive())
		return false;
	return p.GetTeam() != HyperTeam.SPECTATOR && p.GetMoveType() != 10;
}

function HyperDM::Teamplay() {
	try { return Convars.GetBool("mp_teamplay"); } catch (e) { return false; }
}

function HyperDM::Mate(p, other) {
	return other != p && Teamplay() && other.GetTeam() == p.GetTeam();
}

function HyperDM::Enemy(p, other) {
	return other != null && other != p && Playing(other) && !Mate(p, other);
}

function HyperDM::Headshot(p) {
	return NetProps.GetPropInt(p, "m_LastHitGroup") == 1;
}

function HyperDM::Name(p) {
	try { return NetProps.GetPropString(p, "m_szNetname"); } catch (e) { return "player"; }
}

function HyperDM::Userid(p) {
	local id = p.entindex();
	return (id in Userids) ? Userids[id] : -1;
}

function HyperDM::FromUserid(userid) {
	local p = GetPlayerFromUserID(userid);
	return (p != null && p.IsValid()) ? p : null;
}

function HyperDM::Hurt(params) {
	local key = params.userid + ":" + params.health + ":" + Time();
	if (LastHurt != null && LastHurt.key == key)
		return LastHurt.damage;
	local p = FromUserid(params.userid);
	if (p == null)
		return 0;
	local id = p.entindex();
	local before = (id in Health) ? Health[id] : 100;
	Health[id] <- params.health;
	LastHurt = { key = key, damage = before - params.health };
	return LastHurt.damage;
}

function HyperDM::Heal(p, amount) {
	if (p == null || !p.IsValid() || !p.IsAlive() || amount <= 0)
		return;
	local health = p.GetHealth() + amount;
	p.SetHealth(health);
	Health[p.entindex()] <- health;
}

// More shield, up to what the suit holds.
function HyperDM::Shield(p, amount) {
	if (p == null || !p.IsValid() || !p.IsAlive())
		return;
	local shield = NetProps.GetPropInt(p, "m_ArmorValue");
	if (shield < 100)
		NetProps.SetPropInt(p, "m_ArmorValue", shield + amount > 100 ? 100 : shield + amount);
}

function HyperDM::Text(p, channel, message, hold, x = null, y = null, color = null) {
	if (p == null || !p.IsValid() || IsPlayerABot(p))
		return;
	if (!(channel in Texts) || !Texts[channel].IsValid())
		Texts[channel] <- SpawnEntityFromTable("game_text", { targetname = "hyperdm_text" + channel, channel = channel, x = HudX, y = HudY,
		                                                     effect = 0, color = HudColor, holdtime = 1.0, fadein = 0.0, fadeout = 0.2,
		                                                     spawnflags = 0, message = " " });
	local text = Texts[channel];
	text.KeyValueFromString("message", message);
	text.KeyValueFromFloat("holdtime", hold);
	text.KeyValueFromFloat("x", x == null ? HudX : x);
	text.KeyValueFromFloat("y", y == null ? HudY : y);
	text.KeyValueFromString("color", color == null ? HudColor : color);
	text.AcceptInput("Display", "", p, p);
}

function HyperDM::OnGameEvent_player_spawn(params) {
	EnsureTick();
	local p = FromUserid(params.userid);
	if (p == null)
		return;
	Userids[p.entindex()] <- params.userid;
	Health[p.entindex()] <- p.GetHealth();
}

function HyperDM::OnGameEvent_player_hurt(params) {
	Hurt(params);
}

function HyperDM::OnGameEvent_player_team(params) {
	local p = FromUserid(params.userid);
	if (p != null)
		Userids[p.entindex()] <- params.userid;
}

function HyperDM::OnGameEvent_player_disconnect(params) {
	local p = FromUserid(params.userid);
	if (p == null)
		return;
	foreach (table in [ Userids, Health ])
		if (p.entindex() in table)
			delete table[p.entindex()];
}

__CollectGameEventCallbacks(HyperDM);
foreach (file in HyperDM.Files)
	try { IncludeScript(file, getroottable()); } catch (e) { HyperDM.Log("could not include " + file + ": " + e); }
try { IncludeScript("hyperdm_local", getroottable()); } catch (e) {}
foreach (feature in HyperDM.Features)
	if ("Start" in feature)
		try { feature.Start(); } catch (e) { HyperDM.Log("start failed in " + feature.Id + ": " + e); }
try { HyperDM.EnsureTick(); } catch (e) { HyperDM.Log("tick waits for a spawn: " + e); }
HyperDM.Log("loaded on " + GetMapName() + " with " + HyperDM.Features.len() + " features");
