::T <- { now = 100.0, ents = [], nextIndex = 1, sounds = [], fired = [], logs = [], cvars = {}, console = [], prints = [], callbacks = {}, clientCvars = {}, pass = 0, fail = 0 };

function printl(s) { ::T.logs.append(s.tostring()); }
function Time() { return ::T.now; }
function GetMapName() { return "dm_test"; }
function PrecacheSound(s) {}
function PrecacheModel(s) {}
function ScreenFade(p, r, g, b, a, f, h, flags) { ::T.fired.append({ input = "fade", ent = p }); }
function ScreenShake(o, a, f, d, r, c, air) {}
function EmitSoundOn(s, e) { ::T.sounds.append({ sound = s, ent = e }); }
function EntFireByHandle(e, input, param, delay, activator, caller) { ::T.fired.append({ input = input, ent = e, delay = delay }); }
function AddThinkToEnt(e, f) { e.think = f; }
function IsPlayerABot(p) { return p.bot; }
function TraceLineEx(t) {
	t.hit <- false;
	t.fraction <- 1.0;
	t.pos <- t.end;
	if ("trace" in ::T && ::T.trace != null)
		::T.trace(t);
	return t;
}
function __CollectGameEventCallbacks(scope) {
	foreach (key, value in scope)
		if (typeof value == "function" && key.find("OnGameEvent_") == 0) {
			local name = key.slice(12);
			if (!(name in ::T.callbacks))
				::T.callbacks[name] <- [];
			if (::T.callbacks[name].find(scope) == null)
				::T.callbacks[name].append(scope);
		}
}
function Fire(name, params) {
	if (!(name in ::T.callbacks))
		return;
	foreach (scope in ::T.callbacks[name])
		scope["OnGameEvent_" + name](params);
}
function EmitSoundOnClient(s, p) { ::T.sounds.append({ sound = s, ent = p, client = true }); }
function SendToServerConsole(c) { ::T.console.append(c); }
function SetFakeClientConVarValue(p, name, value) { p.props["cvar_" + name] <- value; }
function ClientPrint(p, kind, text) { ::T.prints.append({ ent = p, text = text }); }
function RandomInt(a, b) { return a; }
function EntIndexToHScript(i) {
	foreach (e in ::T.ents)
		if (e.index == i && e.valid)
			return e;
	return null;
}
function IncludeScript(name, scope = null) { dofile("../addon/scripts/vscripts/" + name + ".nut"); }
function GetPlayerFromUserID(id) {
	foreach (e in ::T.ents)
		if (e.cls == "player" && e.userid == id && e.valid)
			return e;
	return null;
}

class Vector {
	x = 0.0; y = 0.0; z = 0.0;
	constructor(a = 0.0, b = 0.0, c = 0.0) { x = a.tofloat(); y = b.tofloat(); z = c.tofloat(); }
	function _add(o) { return Vector(x + o.x, y + o.y, z + o.z); }
	function _sub(o) { return Vector(x - o.x, y - o.y, z - o.z); }
	function _mul(k) { return Vector(x * k, y * k, z * k); }
	function Length() { return sqrt(x * x + y * y + z * z); }
	function Norm() { local l = Length(); if (l > 0.0) { x /= l; y /= l; z /= l; } return l; }
	function Dot(o) { return x * o.x + y * o.y + z * o.z; }
	function _tostring() { return format("(%.1f %.1f %.1f)", x, y, z); }
}

class QAngle {
	x = 0.0; y = 0.0; z = 0.0;
	constructor(a = 0.0, b = 0.0, c = 0.0) { x = a.tofloat(); y = b.tofloat(); z = c.tofloat(); }
	function Forward() {
		local p = x * 0.0174533, w = y * 0.0174533;
		return Vector(cos(p) * cos(w), cos(p) * sin(w), -sin(p));
	}
}

class Ent {
	cls = ""; index = 0; origin = null; vel = null; angles = null; props = null; kv = null; inputs = null; damage = null;
	health = 100; team = 0; alive = true; bot = false; userid = 0; valid = true; owner = null;
	gravity = 1.0; friction = 1.0; move = 2; scope = null; think = null; parent = null; model = "";

	constructor(c) {
		cls = c; index = ::T.nextIndex++; origin = Vector(); vel = Vector(); angles = QAngle();
		props = {}; kv = {}; inputs = []; damage = []; scope = {};
		::T.ents.append(this);
	}
	function IsValid() { return valid; }
	function IsAlive() { return alive; }
	function IsPlayer() { return cls == "player"; }
	function GetClassname() { return cls; }
	function GetName() { return ("targetname" in kv) ? kv.targetname : ""; }
	function entindex() { return index; }
	function GetTeam() { return team; }
	function GetMoveType() { return move; }
	function GetFlags() { return NetProps.GetPropInt(this, "m_fFlags"); }
	function GetOrigin() { return Vector(origin.x, origin.y, origin.z); }
	function GetAbsVelocity() { return Vector(vel.x, vel.y, vel.z); }
	function SetAbsVelocity(v) { vel = Vector(v.x, v.y, v.z); }
	function SetPhysVelocity(v) { vel = Vector(v.x, v.y, v.z); }
	function SetAbsAngles(a) { angles = QAngle(a.x, a.y, a.z); }
	function GetAbsAngles() { return QAngle(angles.x, angles.y, angles.z); }
	function SnapEyeAngles(a) { angles = QAngle(a.x, a.y, a.z); }
	function SetAbsOrigin(v) { origin = Vector(v.x, v.y, v.z); }
	function EyePosition() { return GetOrigin() + Vector(0, 0, 64); }
	function SetModel(m) { model = m; }
	function GetCenter() { return GetOrigin() + Vector(0, 0, 20); }
	function ConnectOutput(output, func) { kv["output_" + output] <- func; }
	function SetModelScale(s, d) { kv.scale <- s; }
	function GetModelScale() { return ("scale" in kv) ? kv.scale : 1.0; }
	function KeyValueFromInt(k, v) { kv[k] <- v; }
	function KeyValueFromFloat(k, v) { kv[k] <- v; }
	function EyeAngles() { return QAngle(angles.x, angles.y, angles.z); }
	function GetHealth() { return health; }
	function SetHealth(h) { health = h; }
	function TakeDamage(amount, type, attacker) {
		damage.append({ amount = amount, type = type, attacker = attacker });
		health -= amount.tointeger();
	}
	function SetGravity(g) { gravity = g; }
	function SetFriction(f) { friction = f; }
	function GetOwner() { return owner; }
	function SetOwner(o) { owner = o; }
	function ValidateScriptScope() {}
	function GetScriptScope() { return scope; }
	function AcceptInput(input, param, activator, caller) { inputs.append({ input = input, param = param, activator = activator }); return true; }
	function KeyValueFromString(k, v) { kv[k] <- v; }
	function Kill() { valid = false; }
	function _tostring() { return cls + "#" + index; }
}

function MakePlayer(userid, x = 0.0, y = 0.0, team = 0, bot = false) {
	local p = Ent("player");
	p.userid = userid;
	p.team = team;
	p.bot = bot;
	p.props.m_szNetname <- "player" + userid;
	p.origin = Vector(x, y, 0);
	p.props.m_fFlags <- 1;
	p.props.m_nButtons <- 0;
	p.props.m_flLaggedMovementValue <- 1.0;
	p.props.m_takedamage <- 2;
	return p;
}

class NetPropsClass {
	function Get(e, n, d) { return (n in e.props) ? e.props[n] : d; }
	function GetPropInt(e, n) { return Get(e, n, 0); }
	function GetPropFloat(e, n) { return Get(e, n, 0.0); }
	function SetPropInt(e, n, v) { e.props[n] <- v; }
	function SetPropFloat(e, n, v) { e.props[n] <- v; }
	function SetPropEntity(e, n, v) { e.props[n] <- v; }
	function SetPropVector(e, n, v) { e.props[n] <- v; }
	function GetPropString(e, n) { return Get(e, n, ""); }
	function GetPropEntity(e, n) { return Get(e, n, null); }
}
::NetProps <- NetPropsClass();

class ConvarsClass {
	function GetBool(n) { return (n in ::T.cvars) && ::T.cvars[n]; }
	function GetInt(n) { return (n in ::T.cvars) ? ::T.cvars[n].tointeger() : 0; }
	function GetStr(n) { return (n in ::T.cvars) ? ::T.cvars[n].tostring() : ""; }
	function GetClientConvarValue(n, i) { return (i + ":" + n) in ::T.clientCvars ? ::T.clientCvars[i + ":" + n] : ""; }
}
::Convars <- ConvarsClass();

class EntitiesClass {
	function Next(prev) { return prev == null ? 0 : ::T.ents.find(prev) + 1; }
	function Match(cls, pattern) {
		if (pattern.len() > 0 && pattern[pattern.len() - 1] == '*')
			return cls.find(pattern.slice(0, pattern.len() - 1)) == 0;
		return cls == pattern;
	}
	function FindByClassname(prev, cls) {
		for (local i = Next(prev); i < ::T.ents.len(); i++)
			if (::T.ents[i].valid && Match(::T.ents[i].cls, cls))
				return ::T.ents[i];
		return null;
	}
	function FindByName(prev, name) {
		for (local i = Next(prev); i < ::T.ents.len(); i++)
			if (::T.ents[i].valid && ::T.ents[i].GetName() == name)
				return ::T.ents[i];
		return null;
	}
	function FindByClassnameWithin(prev, cls, origin, radius) {
		for (local i = Next(prev); i < ::T.ents.len(); i++) {
			local e = ::T.ents[i];
			if (e.valid && e.cls == cls && (e.GetOrigin() - origin).Length() <= radius)
				return e;
		}
		return null;
	}
}
::Entities <- EntitiesClass();

function SpawnEntityFromTable(cls, keys) {
	local e = Ent(cls);
	foreach (k, v in keys) {
		if (k == "origin")
			e.origin = v;
		else
			e.kv[k] <- v;
	}
	return e;
}

function Reset() {
	::T.now = 100.0;
	::T.ents.clear();
	::T.sounds.clear();
	::T.fired.clear();
	::T.cvars.clear();
	::T.console.clear();
	::T.prints.clear();
	::T.clientCvars.clear();
	::T.trace <- null;
	if ("Resets" in getroottable())
		foreach (reset in ::Resets)
			reset();
}

function Check(name, ok) {
	if (ok)
		::T.pass++;
	else {
		::T.fail++;
		print("FAIL " + name + "\n");
	}
}

function Near(a, b) { return fabs(a - b) < 0.01; }

function Run(tests) {
	foreach (name, test in tests) {
		Reset();
		try { test(); } catch (e) { ::T.fail++; print("FAIL " + name + ": ERROR " + e + "\n"); }
	}
	print(::T.pass + " passed, " + ::T.fail + " failed\n");
}
