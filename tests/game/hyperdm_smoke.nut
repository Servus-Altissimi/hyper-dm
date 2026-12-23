local pass = 0;
local fail = 0;

function Smoke(name, ok) {
	if (ok)
		pass++;
	else {
		fail++;
		printl("[HyperDM smoke] FAIL " + name);
	}
}

local H = ::HyperDM;
local ids = [];
foreach (f in H.Features)
	ids.append(f.Id);
foreach (id in [ "bots", "spawn", "feedback", "chat", "clarity", "balance", "look", "fx" ])
	Smoke("feature " + id, ids.find(id) != null);
Smoke("grade active", ::HyperLook.Base != null && ::HyperLook.Base.IsValid());
Smoke("tick running", fabs(Time() - H.LastTick) < 0.5);
Smoke("teamplay on", H.Teamplay());
Smoke("quota fill", Convars.GetStr("hl2mp_bot_quota_mode") == "fill");

local bots = [];
foreach (p in H.Players())
	if (IsPlayerABot(p) && p.IsAlive())
		bots.append(p);
Smoke("bots present " + bots.len(), bots.len() >= 2);
local labelled = 0;
foreach (p in bots)
	if (H.Name(p).find(::HyperBots.Prefix) == 0)
		labelled++;
Smoke("bots labelled " + labelled + " of " + bots.len(), labelled == bots.len());

local marked = 0;
foreach (p in bots)
	if (p.entindex() in ::HyperClarity.Marked && ::HyperClarity.Marked[p.entindex()].outline.IsValid())
		marked++;
Smoke("team outlines " + marked + " of " + bots.len(), marked == bots.len());

local a = bots[0];
local before = NetProps.GetPropInt(a, "m_iDefaultFOV");
::HyperChat.Command(a, "!fov 105");
Smoke("fov command", NetProps.GetPropInt(a, "m_iDefaultFOV") == 90 && NetProps.GetPropInt(a, "m_iFOV") == 105);
::HyperChat.Command(a, "!fov " + (before > 0 ? before : 90));

local spot = a.GetOrigin() + Vector(0, 0, 300);
local bolt = SpawnEntityFromTable("crossbow_bolt", { origin = spot });
::HyperFx.Track();
Smoke("bolt trail", bolt.entindex() in ::HyperFx.Tracked && ::HyperFx.Tracked[bolt.entindex()].ent == bolt);
bolt.Kill();

::HyperSpawn.Protect(a, Time());
Smoke("guard on", NetProps.GetPropInt(a, "m_takedamage") == 0);
::HyperSpawn.Release(a);
Smoke("guard off", NetProps.GetPropInt(a, "m_takedamage") == 2);

local moved = ::HyperSpawn.Points(a).len();
Smoke("team spawn points " + moved, moved > 0);


printl("[HyperDM smoke] " + pass + " passed, " + fail + " failed");
