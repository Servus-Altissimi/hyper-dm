// Drives a real client and loose things through pairs of portals and counts what goes wrong.
// 1. Copy this file into a lab server's custom/<folder>/scripts/vscripts. Never use a server people play on.
// 2. Join with one client on a hidden display, with F9 bound to "exec pgtest", and run tests/game/portal_keys.py next to it: the server cannot press its keys. Type "sv_cheats 1" on the server.
// 3. On the server: script_execute portal_check, then
//      script PortalCheck.Go(`people`)     the client walks, sprints, jumps, crouches, strafes, falls through every kind of pair
//      script PortalCheck.Go(`things`)     props, grenades, rockets, bolts, energy balls, bodies
//      script PortalCheck.Go(`crowd`)      bots from both sides at once (hl2mp_bot_add a few first)
//    PortalCheck.Lag = 60 before it adds that ping in milliseconds; PortalCheck.Rounds is how many spots each pair is tried on.
// 4. Read the lines that start with [check]: one per failure, and the counts at the end.
::PortalCheck <- {
	Lag = 0,
	// What the lag turned out to be, from the time a new view takes to come back.
	Real = 0.05,
	Rounds = 2,
	Only = null,
	Things = [ "prop", "crate", "frag", "ar2", "rocket", "bolt", "ball", "body" ],
	Gaits = {
		walk = { keys = [ "+walk", "+forward" ], speed = 150.0 }, run = { keys = [ "+forward" ], speed = 250.0 }, sprint = { keys = [ "+speed", "+forward" ], speed = 370.0 },
		jump = { keys = [ "+forward" ], speed = 250.0, jump = true }, crouch = { keys = [ "+duck", "+forward" ], speed = 80.0 },
		diagonal = { keys = [ "+forward" ], speed = 250.0, slant = 35.0 }, strafe = { keys = [ "+moveleft" ], speed = 250.0, turn = -90.0 },
		back = { keys = [ "+back" ], speed = 250.0, turn = 180.0 }, again = { keys = [ "+speed", "+forward" ], speed = 370.0, again = true }
	},
	Order = [ "walk", "run", "sprint", "jump", "crouch", "diagonal", "strafe", "back", "again" ],
	Held = [],
	Spots = null,
	Cases = [],
	Case = null,
	Fails = {},
	Count = 0,
	Late = [],
	Passes = [],
	In = "",
	Seed = 7
}

function PortalCheck::Say(text) {
	printl("[check] " + text);
}

function PortalCheck::Hull(from, to, tall = 72.0, ignore = null) {
	local t = { start = from, end = to, hullmin = Vector(-16, -16, 0), hullmax = Vector(16, 16, tall), mask = 33636363, ignore = ignore };
	TraceHull(t);
	t.clear <- !("startsolid" in t && t.startsolid) && t.fraction >= 1.0;
	return t;
}

function PortalCheck::Human() {
	foreach (p in ::HyperDM.Players())
		if (!IsPlayerABot(p))
			return p;
	return null;
}

function PortalCheck::Key(command) {
	printl("[keys] " + command);
}

function PortalCheck::Press(keys) {
	foreach (key in keys)
		Key(key);
	Held = keys;
}

function PortalCheck::Release() {
	foreach (key in Held)
		Key("-" + key.slice(1));
	Held = [];
}

// Walls that can be walked into, floors and ceilings with room, from the places where players and items stand.
function PortalCheck::Search() {
	local O = ::HyperPortal;
	Spots = { wall = [], floor = [], ceiling = [] };
	local add = function(kind, at, stand, up) {
		foreach (other in Spots[kind])
			if ((other.pos - at.pos).Length() < 150.0)
				return;
		Spots[kind].append({ kind = kind, pos = at.pos, n = ::HyperMatter.Unit(at.n), up = up, left = ::HyperMatter.Cross(up, ::HyperMatter.Unit(at.n)), stand = stand });
	}.bindenv(this);
	foreach (cls in [ "info_player_*", "item_*", "weapon_*" ]) {
		local e = null;
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			if (e.GetMoveParent() != null || "GetOwner" in e && e.GetOwner() != null)
				continue;
			local down = Hull(e.GetOrigin() + Vector(0, 0, 24), e.GetOrigin() - Vector(0, 0, 100));
			if ("startsolid" in down && down.startsolid || !down.hit)
				continue;
			local feet = down.pos + Vector(0, 0, 0.1);
			for (local yaw = 0.0; yaw < 360.0; yaw += 30.0) {
				local way = QAngle(0, yaw, 0).Forward();
				local t = O.Trace(feet + Vector(0, 0, 64), feet + Vector(0, 0, 64) + way * 500.0);
				if (!O.Holds(t) || fabs(t.plane_normal.z) > 0.01)
					continue;
				local up = Vector(0, 0, 1);
				local pos = O.Fit(t.pos, t.plane_normal, up, []);
				if (pos == null)
					continue;
				local stand = Vector(pos.x, pos.y, feet.z) + t.plane_normal * 150.0;
				local near = Vector(pos.x, pos.y, feet.z) + t.plane_normal * 16.5;
				if (Hull(stand, near).clear && Hull(stand, stand - Vector(0, 0, 8)).hit && Hull(near, near - Vector(0, 0, 8)).hit && fabs(pos.z - feet.z - 60.0) < 20.0)
					add("wall", { pos = pos, n = t.plane_normal }, stand, up);
			}
			local ground = O.Trace(feet + Vector(0, 0, 10), feet - Vector(0, 0, 20));
			if (O.Holds(ground) && ground.plane_normal.z > 0.99)
				for (local yaw = 0.0; yaw < 360.0; yaw += 45.0) {
					local up = QAngle(0, yaw, 0).Forward();
					local pos = O.Fit(ground.pos, ground.plane_normal, up, []);
					local stand = pos == null ? null : pos - up * 130.0 + Vector(0, 0, 0.1);
					if (pos == null || !Hull(stand, pos + Vector(0, 0, 0.1)).clear || !Hull(stand, stand - Vector(0, 0, 8)).hit || !Hull(pos + Vector(0, 0, 1), pos + Vector(0, 0, 100)).clear)
						continue;
					add("floor", { pos = pos, n = ground.plane_normal }, stand, up);
					break;
				}
			local roof = O.Trace(feet + Vector(0, 0, 80), feet + Vector(0, 0, 300));
			if (O.Holds(roof) && roof.plane_normal.z < -0.99) {
				local up = Vector(1, 0, 0);
				local pos = O.Fit(roof.pos, roof.plane_normal, up, []);
				local stand = pos == null ? null : Vector(pos.x, pos.y, feet.z);
				if (pos != null && Hull(stand, pos - Vector(0, 0, 73)).clear)
					add("ceiling", { pos = pos, n = roof.plane_normal }, stand, up);
			}
		}
	}
	Say(format("%s: %d walls, %d floors, %d ceilings", GetMapName(), Spots.wall.len(), Spots.floor.len(), Spots.ceiling.len()));
}

function PortalCheck::Draw(kind, but) {
	local list = Spots[kind];
	for (local i = 0; i < 40; i++) {
		Seed = (Seed * 1103515245 + 12345) & 0x7fffffff;
		local spot = list[(Seed >> 8) % list.len()];
		if (but == null || (spot.pos - but.pos).Length() > 200.0)
			return spot;
	}
	return null;
}

function PortalCheck::Fail(kind, more) {
	Fails[kind] <- kind in Fails ? Fails[kind] + 1 : 1;
	Say("FAIL " + kind + " " + Case.name + ": " + more);
}

function PortalCheck::Add(name, how, a, b, more) {
	if (a == null || b == null || Only != null && name.find(Only) == null)
		return;
	local case_ = { name = name, how = how, a = a, b = b, state = "open", at = 0.0 };
	foreach (key, value in more)
		case_[key] <- value;
	Cases.append(case_);
}

function PortalCheck::Go(what) {
	local O = ::HyperPortal;
	::HyperBots.Fill = 0;
	SendToServerConsole("mp_timelimit 0");
	SendToServerConsole("nb_stop " + (what == "crowd" ? 1 : 0));
	Search();
	Cases = [];
	Fails = {};
	Late = [];
	Count = 0;
	if (!("land" in this)) {
		this.land <- O.Land;
		O.Land = function(p, feet, out, view, now) {
			::PortalCheck.Passes.append({ p = p, from = p.GetOrigin(), v = p.GetAbsVelocity(), eyes = p.EyeAngles(), feet = feet, out = out, view = view, at = now });
			::PortalCheck.land.call(this, p, feet, out, view, now);
		};
	}
	local kinds = [ "wall", "floor", "ceiling" ];
	for (local round = 0; round < Rounds; round++)
		foreach (from in kinds)
			foreach (to in kinds) {
				if (Spots[from].len() == 0 || Spots[to].len() == 0)
					continue;
				local pair = @() [ Draw(from, null), null ];
				if (what == "people") {
					if (from == "wall")
						foreach (gait in Order) {
							if (gait == "again" && to != "wall")
								continue;
							local a = Draw(from, null);
							Add("wall to " + to + " " + gait, "gait", a, Draw(to, a), { gait = gait });
						}
					else {
						foreach (gait in from == "floor" ? [ "run", "sprint", "fall" ] : [ "rise" ]) {
							local a = Draw(from, null);
							Add(from + " to " + to + " " + gait, "gait", a, Draw(to, a), { gait = gait });
						}
					}
				}
				else if (what == "things")
					foreach (thing in Things) {
						local a = Draw(from, null);
						Add(from + " to " + to + " " + thing, "thing", a, Draw(to, a), { thing = thing });
					}
				else if (from == "wall" && to == "wall")
					for (local k = 0; k < 4; k++) {
						local a = Draw(from, null);
						Add(k % 2 ? "two" : "four", "crowd", a, Draw(to, a), { most = k % 2 ? 2 : 4 });
					}
			}
	Case = null;
	if (Human() != null && what == "people")
		Key("net_fakelag " + Lag);
	local think = SpawnEntityFromTable("info_target", {});
	think.ValidateScriptScope();
	think.GetScriptScope().Think <- function() {
		try { if (::PortalCheck.Step(Time())) return -1; self.Kill(); } catch (e) { ::PortalCheck.Say("BROKE " + e); ::PortalCheck.Case = null; return -1; }
	};
	AddThinkToEnt(think, "Think");
	Say(Cases.len() + " cases, " + what + ", lag " + Lag);
}

function PortalCheck::Report() {
	local text = "";
	local all = 0;
	foreach (kind, n in Fails) {
		text += " " + kind + "=" + n;
		all += n;
	}
	Late.sort();
	Say(format("DONE %s: %d cases, %d failures:%s", GetMapName(), Count, all, text));
	if (Late.len() > 0)
		Say(format("lag %.0f ms, wall seen before the jump: median %.0f ms, worst %.0f ms", Real * 1000, Late[Late.len() / 2] * 1000, Late[Late.len() - 1] * 1000));
}

function PortalCheck::Step(now) {
	if (Case == null) {
		if (Cases.len() == 0) {
			Report();
			return false;
		}
		Case = Cases.remove(0);
		Count++;
		Case.at = now;
	}
	if (this["Do_" + Case.how](Case, now))
		Case = null;
	return true;
}

function PortalCheck::Pair(c) {
	local O = ::HyperPortal;
	O.Close();
	O.Passed.clear();
	O.Speeds.clear();
	O.Open(0, c.a.pos, c.a.n, c.a.up);
	O.Open(1, c.b.pos, c.b.n, c.b.up);
}

function PortalCheck::Solid(p) {
	local t = Hull(p.GetOrigin(), p.GetOrigin(), p.GetBoundingMaxs().z, p);
	if (!("startsolid" in t && t.startsolid))
		return false;
	// Things that are picked up stop nobody.
	if ("enthit" in t && t.enthit != null && (t.enthit.GetClassname().find("item_") == 0 || t.enthit.GetClassname().find("weapon_") == 0))
		return false;
	In = "enthit" in t && t.enthit != null ? t.enthit.GetClassname() + " " + t.enthit.entindex() + " off " + (t.enthit.GetOrigin() - p.GetOrigin()).ToKVString() : "nothing";
	return true;
}

function PortalCheck::Middle(p, a) {
	local rel = p.GetOrigin() + Vector(0, 0, p.GetBoundingMaxs().z * 0.5) - a.pos;
	local left = ::HyperMatter.Cross(a.up, a.n);
	return pow(rel.Dot(left) / ::HyperPortal.Wide, 2) + pow(rel.Dot(a.up) / ::HyperPortal.Tall, 2) < 1.0;
}

function PortalCheck::Outside(p, b) {
	local from = b.pos + b.n * 20;
	local t = ::HyperPortal.Trace(from, p.GetOrigin() + Vector(0, 0, 30), p);
	return t.hit;
}

function PortalCheck::Turned(a, b) {
	return acos(a.Forward().Dot(b.Forward()) * 0.99999) * 57.29578;
}

function PortalCheck::Do_gait(c, now) {
	local p = Human();
	local O = ::HyperPortal;
	if (c.state == "open") {
		p.SetHealth(5000);
		p.SetMoveType(2, 0);
		local start = c.a.stand;
		local way = c.a.kind == "wall" ? c.a.n * -1 : ::HyperMatter.Unit(Vector(c.a.pos.x - start.x, c.a.pos.y - start.y, 0) + c.a.up * 0.01);
		c.g <- c.gait in Gaits ? Gaits[c.gait] : { keys = [], speed = 0.0 };
		if ("slant" in c.g) {
			local along = ::HyperMatter.Cross(Vector(0, 0, 1), c.a.n);
			local side = tan(c.g.slant * 0.0174533) * 134.0;
			local from = start + along * side;
			if (!Hull(start, from).clear || !Hull(from, c.a.pos + c.a.n * 17 + Vector(0, 0, start.z - c.a.pos.z)).clear) {
				side = -side;
				from = start + along * side;
			}
			if (Hull(start, from).clear) {
				start = from;
				way = ::HyperMatter.Unit(way * 134.0 - along * side);
			}
		}
		local yaw = atan2(way.y, way.x) * 57.29578 + ("turn" in c.g ? c.g.turn : 0.0);
		c.view <- QAngle(c.gait == "fall" ? 40.0 : 5.0, yaw, 0);
		Pair(c);
		c.start <- start;
		p.Teleport(true, start + Vector(0, 0, 0.1), true, c.view, true, Vector(0, 0, 0));
		c.state = "settle";
		c.until <- now + 0.9;
	}
	else if (c.state == "settle") {
		if (now < c.until)
			return false;
		if ((p.GetOrigin() - c.start).Length() > 20.0) {
			Say("SKIP " + c.name + ": pushed off " + (p.GetOrigin() - c.start));
			Count--;
			return true;
		}
		Passes.clear();
		if (c.gait == "fall") {
			local high = Hull(c.a.pos + Vector(0, 0, 1), c.a.pos + Vector(0, 0, 220)).pos;
			p.Teleport(true, high - Vector(0, 0, 2), false, QAngle(), true, Vector(0, 0, -50));
		}
		else if (c.gait == "rise")
			p.Teleport(true, p.GetOrigin() + Vector(0, 0, 2), false, QAngle(), true, Vector(0, 0, 620));
		else
			Press(c.g.keys);
		c.state = "go";
		c.until = now + 3.5;
		c.touched <- null;
		c.top <- 0.0;
		c.last <- [];
		c.jumped <- false;
		c.solid <- 0;
	}
	else if (c.state == "go") {
		local v = p.GetAbsVelocity();
		if (Passes.len() == 0) {
			local gap = (p.GetOrigin() + Vector(0, 0, p.GetBoundingMaxs().z * 0.5) - c.a.pos).Dot(c.a.n) - O.Extent(c.a.n, p.GetBoundingMaxs().z);
			// What they came with, not the wall's say: the best of the last few ticks.
			c.last.append(v.Length());
			if (c.last.len() > 4)
				c.last.remove(0);
			c.top = 0.0;
			foreach (one in c.last)
				if (one > c.top)
					c.top = one;
			if (c.touched == null && gap < 0.6 && Middle(p, c.a))
				c.touched = now;
			if ("jump" in c.g && !c.jumped && gap < 75.0) {
				c.jumped = true;
				Key("+jump");
				EntFireByHandle(p, "RunScriptCode", "::PortalCheck.Key(`-jump`)", 0.15, null, null);
			}
			if (now > c.until) {
				Release();
				Fail("never", format("ends %s, gap %.1f, speed %.0f", p.GetOrigin().ToKVString(), gap, c.top));
				return true;
			}
			return false;
		}
		local pass = Passes[0];
		local into = -pass.v.Dot(c.a.n);
		local gap = (pass.from + Vector(0, 0, p.GetBoundingMaxs().z * 0.5) - c.a.pos).Dot(c.a.n) - O.Extent(c.a.n, p.GetBoundingMaxs().z);
		c.wait <- (c.touched != null ? pass.at - c.touched : 0.0) - (gap > 0.6 && c.top > 1.0 ? gap / (into > 60.0 ? into : c.top) : 0.0);
		c.state = "after";
		c.until = now + 0.45 + Lag / 1000.0;
		c.pass <- pass;
		c.checked <- false;
		c.worst <- 0.0;
		if ("again" in c.g) {
			Release();
			Press([ "+back", "+speed" ]);
			c.until += 1.2;
		}
	}
	else if (c.state == "after") {
		local again = "again" in c.g;
		if (Solid(p))
			c.solid++;
		if (!("old" in c))
			c.old <- false;
		local eyes = p.EyeAngles();
		if (Turned(eyes, c.pass.eyes) < Turned(eyes, c.pass.view) - 5.0)
			c.old = true;
		else if (c.old && !("real" in c)) {
			c.real <- now - c.pass.at;
			Real = c.real;
		}
		if (!c.checked && now >= c.pass.at + 0.2 + Lag / 1000.0) {
			c.checked = true;
			c.kept <- p.GetAbsVelocity();
			c.eyes <- p.EyeAngles();
			c.near <- (p.GetOrigin() - c.pass.feet).Length();
		}
		if (now < c.until)
			return false;
		Release();
		c.wait += "real" in c ? c.real : Real;
		Late.append(c.wait > 0.0 ? c.wait : 0.0);
		if (c.wait > 0.06)
			Fail("stall", format("%.0f ms against the wall", c.wait * 1000));
		if (c.solid > 0)
			Fail("stuck", c.solid + " ticks in " + In + " at " + p.GetOrigin().ToKVString());
		if (Passes.len() != (again ? 2 : 1))
			Fail(again && Passes.len() < 2 ? "noreturn" : "bounce", "passes " + Passes.len());
		else if (Outside(p, again ? c.a : c.b))
			Fail("outside", p.GetOrigin().ToKVString());
		if (!again && Passes.len() == 1) {
			local want = c.pass.out;
			local flat = c.b.kind == "wall" && c.a.kind == "wall" && c.gait != "jump";
			if (c.top > 60.0 && (want.Length() < c.top * 0.85 && want.Length() < O.Most * 0.95))
				Fail("slow", format("%.0f in, %.0f out", c.top, want.Length()));
			else if (flat && c.near < c.top * 0.2 * 0.7 && !Blocked(c))
				Fail("drag", format("%.0f units in 0.2 s at %.0f", c.near, c.top));
			local off = Turned(c.eyes, c.pass.view);
			if (off > 4.0 || fabs(c.eyes.z) > 0.5)
				Fail("view", format("%.0f degrees off, roll %.1f", off, c.eyes.z));
		}
		return true;
	}
	return false;
}

// A wall soon after the exit slows anybody down.
function PortalCheck::Blocked(c) {
	local from = c.pass.feet + Vector(0, 0, 19);
	return !Hull(from, from + ::HyperMatter.Unit(Vector(c.pass.out.x, c.pass.out.y, 0)) * c.top * 0.25, 40.0, Human()).clear;
}

function PortalCheck::Make(thing, at, v) {
	local face = ::HyperMatter.Unit(v);
	local angles = QAngle(asin(-face.z) * 57.29578, atan2(face.y, face.x) * 57.29578, 0);
	// Whoever is there owns the shot, but for a rocket, which would fly where its owner looks.
	local owner = Human();
	foreach (p in ::HyperDM.Players())
		if (owner == null && ::HyperDM.Playing(p))
			owner = p;
	local ent = null;
	if (thing == "prop" || thing == "crate")
		ent = SpawnEntityFromTable("prop_physics_override", { model = thing == "prop" ? "models/props_junk/watermelon01.mdl" : "models/props_junk/wood_crate001a.mdl", origin = at, angles = angles, health = 9999 });
	else if (thing == "body") {
		local C = ::HyperCorpse;
		ent = SpawnEntityFromTable("prop_physics_override", { model = C.Path + "male_07.mdl", origin = at, angles = angles });
		C.Bodies.append({ handle = ent, ragdoll = null, owner = null, model = "models/humans/group03/male_07.mdl", born = Time(), settled = false, held = false, thrownAt = -1.0, towedAt = -1.0, velocity = v });
		ent.SetPhysVelocity(v);
		C.Release(ent);
	}
	else
		ent = SpawnEntityFromTable({ frag = "npc_grenade_frag", ar2 = "grenade_ar2", rocket = "rpg_missile", bolt = "crossbow_bolt", ball = "prop_combine_ball" }[thing], { origin = at, angles = angles });
	if (ent == null)
		return null;
	if (owner != null && thing != "rocket" && thing != "prop" && thing != "crate" && thing != "body")
		ent.SetOwner(owner);
	if (ent.GetMoveType() == 6)
		ent.SetPhysVelocity(v);
	else
		ent.SetAbsVelocity(v);
	return ent;
}

function PortalCheck::Do_thing(c, now) {
	local O = ::HyperPortal;
	if (c.state == "open") {
		if (Human() != null)
			Human().Teleport(true, Draw("wall", c.b).stand, false, QAngle(), true, Vector(0, 0, 0));
		Pair(c);
		c.state = "settle";
		c.until <- now + 0.8;
	}
	else if (c.state == "settle") {
		if (now < c.until)
			return false;
		local speed = { prop = 400.0, crate = 300.0, frag = 700.0, ar2 = 1000.0, rocket = ::HyperBalance.RocketSpeed, bolt = 3000.0, ball = 1000.0, body = 400.0 }[c.thing];
		local side = ((Count * 7) % 5 - 2) * 0.12;
		local way = ::HyperMatter.Unit(c.a.n * -1.0 + ::HyperMatter.Cross(c.a.up, c.a.n) * side);
		local target = c.a.pos;
		local from = target - way * 90.0;
		if (O.Trace(target + c.a.n, from).hit) {
			Say("SKIP " + c.name);
			Count--;
			return true;
		}
		c.speed <- speed;
		c.ent <- Make(c.thing, from, way * speed);
		if (c.ent == null) {
			Fail("nospawn", c.thing);
			return true;
		}
		c.want <- O.Turn(way, c.a, c.b);
		c.state = "go";
		c.until = now + 1.2;
		c.seen <- 0;
		c.came <- 0.0;
	}
	else if (c.state == "go") {
		local live = c.ent.IsValid();
		local at = live ? c.ent.GetCenter() : null;
		if (live) {
			local rel = at - c.b.pos;
			// Gravity has its say on the way in.
			if ((at - c.a.pos).Length() < 90.0 && c.seen == 0) {
				local v = c.ent.GetMoveType() == 6 ? c.ent.GetPhysVelocity() : c.ent.GetAbsVelocity();
				c.came = v.Length();
				if (c.came > 1.0)
					c.want = O.Turn(::HyperMatter.Unit(v), c.a, c.b);
			}
			if (rel.Dot(c.b.n) > -2.0 && rel.Length() < 160.0 && (at - c.a.pos).Length() > 40.0) {
				c.seen++;
				if (c.seen == 2) {
					local v = c.ent.GetMoveType() == 6 ? c.ent.GetPhysVelocity() : c.ent.GetAbsVelocity();
					if (v.Length() < c.came * 0.7 - 30.0)
						Fail("thing slow", format("%.0f of %.0f", v.Length(), c.came));
					if (::HyperMatter.Unit(v).Dot(c.want) < 0.75)
						Fail("thing turned", format("dot %.2f", ::HyperMatter.Unit(v).Dot(c.want)));
					c.until = now + 0.3;
				}
			}
			if (c.seen > 4 && (at - c.a.pos).Length() < 60.0 && now < c.until) {
				Fail("thing bounce", "back at the entry");
				c.ent.Kill();
				return true;
			}
		}
		if (live && now < c.until)
			return false;
		if (c.seen == 0)
			Fail("thing never", live ? "at " + (at - c.a.pos).Length() + " from the entry" : "gone");
		if (live)
			c.ent.Kill();
		return true;
	}
	return false;
}

function PortalCheck::Do_crowd(c, now) {
	local O = ::HyperPortal;
	local bots = [];
	foreach (p in ::HyperDM.Players())
		if (IsPlayerABot(p) && ::HyperDM.Playing(p) && bots.len() < c.most)
			bots.append(p);
	if (c.state == "open") {
		if (Human() != null)
			Human().Teleport(true, Draw("wall", c.b).stand, false, QAngle(), true, Vector(0, 0, 0));
		Pair(c);
		c.state = "settle";
		c.until <- now + 0.8;
		c.lost <- {};
	}
	else if (c.state == "settle") {
		if (now < c.until)
			return false;
		Passes.clear();
		foreach (i, p in bots) {
			p.SetHealth(5000);
			local spot = i % 2 ? c.a : c.b;
			p.Teleport(true, spot.stand + spot.n * (i / 2 * -40.0) + Vector(0, 0, 0.1), true, QAngle(0, 0, 0), true, Vector(0, 0, 0));
		}
		c.state = "go";
		c.until = now + 1.6;
	}
	else {
		foreach (i, p in bots) {
			local spot = i % 2 ? c.a : c.b;
			local done = false;
			local from = i % 2 ? c.b : c.a;
			foreach (pass in Passes)
				if (pass.p == p)
					done = true;
			if ((p.GetOrigin() - from.pos).Length() < 300.0 || !done) {
				// Who came out steps aside, as people do.
				local way = done ? ::HyperMatter.Unit(from.n + ::HyperMatter.Cross(Vector(0, 0, 1), from.n)) : ::HyperMatter.Unit(Vector(spot.pos.x - p.GetOrigin().x, spot.pos.y - p.GetOrigin().y, 0) - spot.n * 20);
				// Walking, so that a push counts.
				local v = p.GetAbsVelocity() + way * 40.0;
				p.SetAbsVelocity(v.Length() > 250.0 ? v * (250.0 / v.Length()) : v);
			}
			if (Solid(p) && !(p.entindex() in c.lost))
				Say(format("bot %d in %s at %.0f from its door and %.0f from the other, passed %s", p.entindex(), In, (p.GetOrigin() - spot.pos).Length(), (p.GetOrigin() - (i % 2 ? c.b : c.a).pos).Length(), done.tostring()));
			if (Solid(p))
				c.lost[p.entindex()] <- p.entindex() in c.lost ? c.lost[p.entindex()] + 1 : 1;
		}
		if (now < c.until)
			return false;
		foreach (id, ticks in c.lost)
			if (ticks > 8)
				Fail("crowd stuck", ticks + " ticks");
		foreach (p in bots) {
			local n = 0;
			foreach (pass in Passes)
				if (pass.p == p)
					n++;
			if (n == 0)
				Fail("crowd never", format("bot %d at %.0f and %.0f, moves %d, speed %.0f", p.entindex(), (p.GetOrigin() - c.a.pos).Length(), (p.GetOrigin() - c.b.pos).Length(), p.GetMoveType(), p.GetAbsVelocity().Length()));
			else if (n > 1)
				Fail("crowd bounce", n + " passes");
		}
		return true;
	}
	return false;
}
