::HyperSpawn <- {
	Id = "spawn",
	// Seconds from death to the next life.
	Wait = 7.0,
	// So long after a death the game no longer waits for a button.
	Overdue = 10.0,
	Guard = 2.0,
	GuardAlpha = 120,
	Safe = true,
	SafeBots = false,
	SeenPenalty = 0.35,
	Margin = 1.25,
	Occupied = 48.0,

	Died = {},
	Pending = {},
	Guarded = {}
}

function HyperSpawn::Points(p) {
	local classes = [ "info_player_deathmatch", "info_player_combine", "info_player_rebel" ];
	if (::HyperDM.Teamplay())
		classes = p.GetTeam() == HyperTeam.COMBINE ? [ "info_player_combine" ] : [ "info_player_rebel" ];
	local list = [];
	foreach (cls in classes) {
		local e = null;
		while ((e = Entities.FindByClassname(e, cls)) != null)
			list.append(e);
	}
	if (list.len() == 0) {
		local e = null;
		while ((e = Entities.FindByClassname(e, "info_player_deathmatch")) != null)
			list.append(e);
	}
	return list;
}

function HyperSpawn::Score(p, spot) {
	local nearest = 100000.0;
	local seen = false;
	foreach (other in ::HyperDM.Players()) {
		if (!::HyperDM.Enemy(p, other))
			continue;
		local dist = (other.GetOrigin() - spot).Length();
		if (dist < nearest)
			nearest = dist;
		if (!seen) {
			local trace = { start = other.EyePosition(), end = spot + Vector(0, 0, 64), mask = HyperMask.BRUSH, ignore = other };
			TraceLineEx(trace);
			seen = !trace.hit;
		}
	}
	return seen ? nearest * SeenPenalty : nearest;
}

function HyperSpawn::Free(p, spot) {
	foreach (other in ::HyperDM.Players())
		if (other != p && other.IsAlive() && (other.GetOrigin() - spot).Length() < Occupied)
			return false;
	return true;
}

function HyperSpawn::Relocate(p) {
	local here = Score(p, p.GetOrigin());
	local best = null;
	local bestScore = here * Margin;
	foreach (point in Points(p)) {
		local spot = point.GetOrigin();
		if (!Free(p, spot))
			continue;
		local score = Score(p, spot);
		if (score > bestScore) {
			best = point;
			bestScore = score;
		}
	}
	if (best == null)
		return false;
	p.SetAbsOrigin(best.GetOrigin());
	p.SetAbsVelocity(Vector(0, 0, 0));
	p.SnapEyeAngles(best.GetAbsAngles());
	return true;
}

function HyperSpawn::Protect(p, now) {
	Guarded[p.entindex()] <- now + Guard;
	NetProps.SetPropInt(p, "m_takedamage", 0);
	NetProps.SetPropInt(p, "m_nRenderMode", 1);
	p.KeyValueFromInt("renderamt", GuardAlpha);
}

function HyperSpawn::Release(p) {
	local id = p.entindex();
	if (id in Guarded)
		delete Guarded[id];
	if (!p.IsValid())
		return;
	NetProps.SetPropInt(p, "m_takedamage", 2);
	p.KeyValueFromInt("renderamt", 255);
	NetProps.SetPropInt(p, "m_nRenderMode", 0);
}

function HyperSpawn::Waits(p, now) {
	local id = p.entindex();
	return id in Died && now < Died[id] + Wait;
}

function HyperSpawn::Ready(p, now) {
	return p.entindex() in Died ? !Waits(p, now) : NetProps.GetPropInt(p, "m_lifeState") >= 2;
}

// A dead player goes from dying, 1, to dead, 2, to respawnable, 3, and then comes back on the next button, or by itself some seconds after its death time.
// A bot's own AI brings it back from 2, which can crash the server.
function HyperSpawn::Hold(now) {
	foreach (id, _ in clone Died) {
		local p = EntIndexToHScript(id);
		if (p == null || !p.IsValid() || p.GetTeam() == HyperTeam.SPECTATOR || (p.IsAlive() && now > Died[id])) {
			delete Died[id];
			continue;
		}
		if (!Waits(p, now)) {
			if (!IsPlayerABot(p)) {
				NetProps.SetPropInt(p, "m_lifeState", 3);
				NetProps.SetPropFloat(p, "m_flDeathTime", now - Overdue);
			}
			continue;
		}
		local stop = IsPlayerABot(p) ? 1 : 2;
		if (NetProps.GetPropInt(p, "m_lifeState") > stop)
			NetProps.SetPropInt(p, "m_lifeState", stop);
		NetProps.SetPropFloat(p, "m_flDeathTime", now);
	}
}

function HyperSpawn::Tick(now) {
	Hold(now);
	foreach (id, _ in Pending) {
		local p = EntIndexToHScript(id);
		if (p != null && p.IsValid() && p.IsAlive() && p.GetTeam() != HyperTeam.SPECTATOR) {
			if (Safe && (SafeBots || !IsPlayerABot(p)))
				Relocate(p);
			if (Guard > 0.0)
				Protect(p, now);
		}
	}
	Pending.clear();
	foreach (id, until in clone Guarded) {
		local p = EntIndexToHScript(id);
		if (p == null || !p.IsValid() || !p.IsAlive()) {
			delete Guarded[id];
			continue;
		}
		local firing = (NetProps.GetPropInt(p, "m_nButtons") & (HyperKey.ATTACK | HyperKey.ATTACK2)) != 0;
		if (now >= until || firing)
			Release(p);
	}
}

function HyperSpawn::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Pending[p.entindex()] <- true;
}

function HyperSpawn::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	Died[p.entindex()] <- Time();
	if (p.entindex() in Guarded)
		Release(p);
}

::HyperDM.Register(HyperSpawn);
