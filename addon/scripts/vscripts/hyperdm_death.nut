const HIDE_HEALTH = 8;
const DEATH_FOG = "hyperdm_blackout";
const MAP_FOG = "hyperdm_map_fog";

::HyperDeath <- {
	Id = "death",
	FogColor = "8 10 18",
	FogEnd = 650.0,
	Dark = 110,
	FadeTime = 0.8,

	Dead = {}
}

// Only the player who died gets the blackout.
function HyperDeath::Fog(p, name) {
	p.AcceptInput("SetFogController", name, null, null);
}

// A map without fog gets a clear one, which also keeps the game from giving the dark one to everybody.
function HyperDeath::MapFog() {
	local fog = null;
	while ((fog = Entities.FindByClassname(fog, "env_fog_controller")) != null)
		if (fog.GetName() != DEATH_FOG) {
			// A player can only be given a fog that has a name.
			if (fog.GetName() == "")
				fog.KeyValueFromString("targetname", MAP_FOG);
			return fog.GetName();
		}
	SpawnEntityFromTable("env_fog_controller", { targetname = MAP_FOG, fogenable = 0, farz = 60000.0 });
	return MAP_FOG;
}

// The game's red death screen belongs to the health part of the HUD.
function HyperDeath::Hide(p, on) {
	local hidden = NetProps.GetPropInt(p, "m_Local.m_iHideHUD");
	NetProps.SetPropInt(p, "m_Local.m_iHideHUD", on ? hidden | HIDE_HEALTH : hidden & ~HIDE_HEALTH);
}

function HyperDeath::Darken(p) {
	MapFog();
	if (Entities.FindByName(null, DEATH_FOG) == null)
		SpawnEntityFromTable("env_fog_controller", { targetname = DEATH_FOG, fogenable = 1, fogblend = 0, fogcolor = FogColor, fogcolor2 = FogColor,
		                                             fogstart = 64.0, fogend = FogEnd, fogmaxdensity = 0.97 });
	Dead[p.entindex()] <- true;
	Hide(p, true);
	Fog(p, DEATH_FOG);
	ScreenFade(p, 0, 0, 0, Dark, FadeTime, 0.0, 2 | 8 | 16);
}

function HyperDeath::Clear(p) {
	local id = p.entindex();
	if (!(id in Dead))
		return;
	delete Dead[id];
	Hide(p, false);
	Fog(p, MapFog());
	ScreenFade(p, 0, 0, 0, Dark, FadeTime * 0.5, 0.0, 1 | 16);
}

function HyperDeath::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && !IsPlayerABot(p))
		Darken(p);
}

function HyperDeath::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Clear(p);
}

// Spectators do not spawn, so they would stay in the dark.
function HyperDeath::Tick(now) {
	foreach (id, _ in clone Dead) {
		local p = EntIndexToHScript(id);
		if (p != null && p.IsValid() && p.GetTeam() == HyperTeam.SPECTATOR)
			Clear(p);
	}
}

function HyperDeath::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p.entindex() in Dead)
		delete Dead[p.entindex()];
}

::HyperDM.Register(HyperDeath);
