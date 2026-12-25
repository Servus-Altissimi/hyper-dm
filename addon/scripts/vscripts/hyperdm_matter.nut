// Keeps the gravity gun off it.
const NO_PHYSCANNON = 1073741824;

// The materializer, for whoever carries the match's great gun (hyperdm_prize.nut). Its ray turns players into statues (hyperdm_statue.nut); the second trigger lays ribbons of
// matter to block with and surf on.
::HyperMatter <- {
	Id = "matter",

	BuildRange = 512.0,
	Step = 32.0,
	RowsPerTick = 6,
	// How much of the last direction the next piece keeps, which rounds off the corners.
	Flow = 0.65,
	ExtrudeDist = 128.0,
	UpSlope = 30.0,
	DownSlope = -40.0,
	Headroom = 128.0,
	Pool = 44,
	Reserve = 3,
	MeltTime = 0.8,

	// Sizes from tools/matter.py. Chunks take turns so the ribbon does not repeat itself.
	Model = "models/hyperdm/matter",
	Looks = 4,
	Thick = 20.0,
	Width = 112.0,
	Depth = 44.0,
	Health = 15,
	Life = 7.0,
	LooseLife = 3.0,
	// It comes out bright, settles, and goes dark before it shatters. Skins are in pairs, Combine first.
	Grow = 0.3,
	GrowFrom = 0.15,
	Hot = 0.35,
	Burnt = 1.2,
	Look = { live = 0, hot = 2, spent = 4 },

	BeamTexture = "sprites/physbeam.vmt",
	Colors = { [HyperTeam.COMBINE] = "90 200 255", [HyperTeam.REBELS] = "255 150 50" },
	LightBright = 1,
	LightRadius = 260,
	BeamWidth = 3.0,
	Splinter = "models/hyperdm/matter_splinter",
	Splinters = 3,

	Sounds = {
		Build = "physics/glass/glass_impact_hard1.wav",
		Break = "physics/glass/glass_sheet_break1.wav",
		Empty = "buttons/button10.wav"
	},

	State = {},
	Blocks = {},
	Structures = {},
	NextStructure = 0
}

function HyperMatter::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
	for (local look = 0; look < Looks; look++)
		PrecacheModel(Model + look + ".mdl");
	PrecacheModel(BeamTexture);
	for (local i = 0; i < Splinters; i++)
		PrecacheModel(Splinter + i + ".mdl");
}

function HyperMatter::StateOf(p) {
	local id = p.entindex();
	if (!(id in State))
		State[id] <- { mode = "none", structure = null, prev = null, dist = 0.0, right = null, way = null, debounce = false, lastGround = null,
		               soundAt = 0.0, blocks = [], beam = null };
	return State[id];
}

function HyperMatter::Cross(a, b) {
	return Vector(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);
}

function HyperMatter::Unit(v) {
	local u = Vector(v.x, v.y, v.z);
	u.Norm();
	return u;
}

function HyperMatter::Color(p) {
	return p.GetTeam() in Colors ? Colors[p.GetTeam()] : Colors[HyperTeam.REBELS];
}

function HyperMatter::Skin(p, stage) {
	return Look[stage] + (p.GetTeam() == HyperTeam.COMBINE ? 0 : 1);
}

function HyperMatter::Right(p) {
	local yaw = p.EyeAngles().y * 0.0174533;
	return Vector(sin(yaw), -cos(yaw), 0);
}

function HyperMatter::Angles(f, l, u) {
	local xy = sqrt(f.x * f.x + f.y * f.y);
	local pitch = atan2(-f.z, xy) * 57.29578;
	if (xy > 0.001)
		return QAngle(pitch, atan2(f.y, f.x) * 57.29578, atan2(l.z, u.z) * 57.29578);
	return QAngle(pitch, atan2(-l.x, l.y) * 57.29578, 0.0);
}

function HyperMatter::BlockOf(ent) {
	if (ent == null || !ent.IsValid())
		return null;
	local id = ent.entindex();
	return (id in Blocks) ? Blocks[id] : null;
}

function HyperMatter::Solid(start, end, p) {
	local trace = { start = start, end = end, mask = HyperMask.BRUSH, ignore = p };
	TraceLineEx(trace);
	local ent = ("enthit" in trace) ? trace.enthit : null;
	trace.solid <- trace.hit && BlockOf(ent) == null && !(ent != null && ent.IsPlayer());
	return trace;
}

function HyperMatter::Blocked(center, n, l, d) {
	foreach (p in ::HyperDM.Players()) {
		if (!p.IsAlive())
			continue;
		local rel = p.GetOrigin() + Vector(0, 0, 36) - center;
		local inside = true;
		foreach (axis in [ [ n, Thick * 0.5 ], [ l, Width * 0.5 ], [ d, Depth * 0.5 ] ]) {
			local a = axis[0];
			local reach = 16.0 * fabs(a.x) + 16.0 * fabs(a.y) + 36.0 * fabs(a.z);
			if (fabs(rel.Dot(a)) >= axis[1] + reach) {
				inside = false;
				break;
			}
		}
		if (inside)
			return true;
	}
	return false;
}

function HyperMatter::Free(s) {
	local live = [];
	foreach (ent in s.blocks)
		if (ent.IsValid() && ent.entindex() in Blocks)
			live.append(ent);
	s.blocks = live;
	return Pool - live.len();
}

function HyperMatter::NewStructure(p, now) {
	local st = { id = NextStructure++, owner = p, blocks = [], born = now, melting = false };
	Structures[st.id] <- st;
	return st;
}

function HyperMatter::Place(p, s, st, center, n, d, rooted, now) {
	local l = Cross(d, n);
	if (Blocked(center, n, l, d))
		return null;
	local ent = SpawnEntityFromTable("prop_physics_override", { model = Model + st.blocks.len() % Looks + ".mdl", origin = center, angles = Angles(n, l, d),
	                                                          spawnflags = 8, health = 100000, skin = Skin(p, "hot"), disableshadows = 1 });
	if (ent == null || !ent.IsValid())
		return null;
	local block = { ent = ent, owner = p, structure = st.id, hp = Health, last = 100000, born = now, loose = false,
	                rooted = rooted, dieAt = 0.0, stage = "hot", live = Skin(p, "live"), spent = Skin(p, "spent") };
	// SetModelScale would shrink the solid part too, and never grow it back.
	NetProps.SetPropFloat(ent, "m_flModelScale", GrowFrom);
	ent.AddEFlags(NO_PHYSCANNON);
	ent.SetModelScale(1.0, Grow);
	Blocks[ent.entindex()] <- block;
	st.blocks.append(block);
	s.blocks.append(ent);
	ent.ValidateScriptScope();
	ent.GetScriptScope().MatterHit <- function() { ::HyperMatter.Hit(self); };
	ent.ConnectOutput("OnHealthChanged", "MatterHit");
	if (now >= s.soundAt) {
		EmitSoundOn(Sounds.Build, ent);
		s.soundAt = now + 0.1;
	}
	return ent;
}

function HyperMatter::Detach(block) {
	if (block.structure in Structures) {
		local st = Structures[block.structure];
		local i = st.blocks.find(block);
		if (i != null)
			st.blocks[i] = null;
	}
	local id = block.owner.IsValid() ? block.owner.entindex() : -1;
	if (id in State) {
		local i = State[id].blocks.find(block.ent);
		if (i != null)
			State[id].blocks.remove(i);
	}
}

function HyperMatter::Break(block, loud) {
	local ent = block.ent;
	Detach(block);
	if (ent.IsValid() && ent.entindex() in Blocks)
		delete Blocks[ent.entindex()];
	if (!ent.IsValid())
		return;
	if (loud)
		EmitSoundOn(Sounds.Break, ent);
	// The client makes the splinters from the list in the model. HL2DM keeps a broken prop around, so it has to go by hand.
	ent.AcceptInput("Break", "", null, null);
	ent.Kill();
}

function HyperMatter::Hit(ent) {
	local block = BlockOf(ent);
	if (block == null)
		return;
	local health = ent.GetHealth();
	block.hp -= block.last - health;
	block.last = health;
	if (block.hp > 0)
		return;
	local st = (block.structure in Structures) ? Structures[block.structure] : null;
	Break(block, true);
	if (st != null)
		Settle(st, Time());
}

function HyperMatter::Settle(st, now) {
	if (st.melting)
		return;
	local runs = [];
	local run = [];
	foreach (b in st.blocks) {
		if (b == null || !b.ent.IsValid()) {
			if (run.len() > 0)
				runs.append(run);
			run = [];
		}
		else
			run.append(b);
	}
	if (run.len() > 0)
		runs.append(run);
	foreach (r in runs) {
		local held = false;
		foreach (b in r)
			held = held || b.rooted;
		if (held)
			continue;
		foreach (b in r) {
			if (r.len() <= 1)
				Break(b, true);
			else
				Drop(b, now);
		}
	}
}

function HyperMatter::Drop(block, now) {
	Detach(block);
	block.loose = true;
	block.dieAt = now + LooseLife;
	block.ent.AcceptInput("EnableMotion", "", null, null);
}

function HyperMatter::Dissolve(st, now) {
	st.melting = true;
	local step = MeltTime / Pool;
	local i = 0;
	foreach (b in st.blocks) {
		if (b == null || b.dieAt > 0.0)
			continue;
		b.dieAt = now + i * step;
		Show(b, "spent");
		i++;
	}
}

function HyperMatter::Oldest(p, skip) {
	local best = null;
	foreach (id, st in Structures)
		if (st.owner == p && !st.melting && id != skip && (best == null || st.born < best.born))
			best = st;
	return best;
}

function HyperMatter::Room(p, s, now, surfing) {
	if (Free(s) >= Reserve)
		return true;
	if (surfing) {
		while (Free(s) < Reserve && s.blocks.len() > 0) {
			local block = BlockOf(s.blocks[0]);
			if (block == null)
				s.blocks.remove(0);
			else
				Break(block, false);
		}
		return true;
	}
	local st = Oldest(p, s.structure);
	if (st != null)
		Dissolve(st, now);
	return Free(s) > 0;
}

function HyperMatter::Stop(s) {
	s.mode = "none";
	s.structure = null;
	s.prev = null;
	s.way = null;
	s.lastGround = null;
}

function HyperMatter::Out(p, s) {
	EmitSoundOnClient(Sounds.Empty, p);
	s.debounce = true;
	Stop(s);
}

function HyperMatter::Surfing(s, ground) {
	if (s.mode != "build")
		return false;
	if (ground != null)
		s.lastGround = ground;
	local on = ground != null ? ground : s.lastGround;
	local block = BlockOf(on);
	return block != null && block.structure == s.structure;
}

function HyperMatter::Slope(p, prev, target) {
	local delta = target - prev;
	local flat = sqrt(delta.x * delta.x + delta.y * delta.y);
	local slope = atan2(delta.z, flat) * 57.29578;
	local up = UpSlope;
	if (slope > 0.0) {
		local ceiling = Solid(target, target + Vector(0, 0, Headroom), p);
		if (ceiling.solid)
			up = (1.0 - ceiling.fraction) * -UpSlope;
	}
	if (slope > up)
		return Vector(target.x, target.y, prev.z + tan(up * 0.0174533) * flat);
	if (slope < DownSlope)
		return Vector(target.x, target.y, prev.z + tan(DownSlope * 0.0174533) * flat);
	return target;
}

function HyperMatter::Begin(p, s, now) {
	local eye = p.EyePosition();
	local trace = { start = eye, end = eye + p.EyeAngles().Forward() * BuildRange, mask = HyperMask.BRUSH, ignore = p };
	TraceLineEx(trace);
	if (!trace.hit)
		return trace.end;
	local normal = ("plane_normal" in trace) ? Unit(trace.plane_normal) : Vector(0, 0, 1);
	local right = Right(p);
	local up = Cross(normal, right);
	if (up.Length() < 0.1)
		up = Cross(normal, p.EyeAngles().Forward());
	up = Unit(up);
	local across = Unit(Cross(up, normal));
	if (fabs(normal.z) < 0.7) {
		local swap = across;
		across = up;
		up = swap;
	}
	local st = NewStructure(p, now);
	s.mode = "build";
	s.structure = st.id;
	s.dist = (trace.pos - eye).Length();
	s.right = across;
	s.way = null;
	s.prev = trace.pos + normal * (Thick * 0.5 - 2.0);
	if (!Room(p, s, now, false)) {
		Out(p, s);
		return null;
	}
	Place(p, s, st, s.prev, normal, up, true, now);
	return trace.pos;
}

function HyperMatter::Extrude(p, s, now) {
	if (!(s.structure in Structures) || Structures[s.structure].melting) {
		s.debounce = s.structure in Structures;
		Stop(s);
		return null;
	}
	local st = Structures[s.structure];
	local ground = NetProps.GetPropEntity(p, "m_hGroundEntity");
	local surfing = Surfing(s, ground);
	if (surfing) {
		if ((s.prev - p.GetOrigin()).Length() > ExtrudeDist)
			return s.prev;
		s.dist = ExtrudeDist;
	}
	local target = p.EyePosition() + p.EyeAngles().Forward() * s.dist;
	if (surfing)
		target = Slope(p, s.prev, target);
	else if (ground == null)
		target = Vector(target.x, target.y, s.prev.z);
	for (local i = 0; i < RowsPerTick; i++) {
		local way = target - s.prev;
		if (way.Norm() < Step)
			break;
		if (s.way != null && way.Dot(s.way) > 0.0)
			way = Unit(s.way * Flow + way * (1.0 - Flow));
		local right = Right(p);
		local across = right - way * right.Dot(way);
		if (across.Length() > 0.1)
			s.right = Unit(s.right * Flow + Unit(across) * (1.0 - Flow));
		local n = Unit(Cross(s.right, way));
		local next = s.prev + way * Step;
		local center = (s.prev + next) * 0.5;
		local clip = Solid(s.prev, next, p);
		if (clip.solid && (clip.pos - s.prev).Length() < Step * 0.5) {
			s.way = null;
			break;
		}
		local rooted = clip.solid || st.blocks.len() == 0;
		foreach (side in [ n, n * -1.0 ])
			rooted = rooted || Solid(center, center + side * (Thick * 0.5 + 4.0), p).solid;
		if (!Room(p, s, now, surfing)) {
			Out(p, s);
			return null;
		}
		Place(p, s, st, center, n, way, rooted, now);
		s.prev = next;
		s.way = way;
		if (clip.solid)
			break;
	}
	return s.prev;
}

function HyperMatter::Dim(s) {
	if (s.beam == null)
		return;
	foreach (name, e in s.beam)
		if (e.IsValid())
			e.Kill();
	s.beam = null;
}

function HyperMatter::Beam(p, s, target) {
	if (target == null) {
		Dim(s);
		return;
	}
	if (s.beam == null || !s.beam.beam.IsValid()) {
		Dim(s);
		local name = "hyperdm_matter" + p.entindex();
		// Clients never hear of an info_target, and a beam that ends on one freezes in the air. They do hear of a sprite.
		local tip = @(tag, origin) SpawnEntityFromTable("env_sprite", { targetname = name + tag, origin = origin, model = ::HyperGluon.Flare, rendermode = 9, scale = 0.08,
		                                                                rendercolor = Color(p), renderamt = 120, spawnflags = 1 });
		local start = tip("start", ::HyperGrav.Muzzle(p));
		local end = tip("end", target);
		local beam = SpawnEntityFromTable("env_beam", { LightningStart = name + "start", LightningEnd = name + "end", texture = BeamTexture, rendercolor = Color(p),
		                                                renderamt = 150, BoltWidth = BeamWidth, life = 0, NoiseAmplitude = 1.5, spawnflags = 1 });
		local light = SpawnEntityFromTable("light_dynamic", { origin = target, _light = Color(p) + " 200", brightness = LightBright, distance = LightRadius,
		                                                      spotlight_radius = 0, pitch = -90 });
		foreach (ent in [ beam, light ])
			ent.AcceptInput("TurnOn", "", null, null);
		::HyperGrav.Carry(p, [ start ]);
		s.beam = { beam = beam, start = start, end = end, light = light };
	}
	::HyperGrav.Steady(p, s.beam.start);
	s.beam.end.SetAbsOrigin(target);
	s.beam.light.SetAbsOrigin(target);
}

function HyperMatter::Forget(p) {
	local id = p.entindex();
	if (!(id in State))
		return;
	local s = State[id];
	Dim(s);
	Stop(s);
}

function HyperMatter::Active(st) {
	local id = st.owner.IsValid() ? st.owner.entindex() : -1;
	return (id in State && State[id].structure == st.id) ? st.id : -1;
}

function HyperMatter::Take(p) {
	::HyperStatue.Ray.Take(p);
	StateOf(p).debounce = false;
}

function HyperMatter::Hush(p) {
	::HyperStatue.Ray.Hush(p);
	if (p.IsValid())
		Forget(p);
}

function HyperMatter::Carry(p, now, inhand, keys) {
	local s = StateOf(p);
	local target = null;
	// Bots only use the ray.
	local building = inhand && !IsPlayerABot(p) && (keys & HyperKey.ATTACK2) != 0;
	local left = ::HyperStatue.Ray.Carry(p, now, inhand && !building, keys);
	if (!building) {
		Stop(s);
		s.debounce = false;
	}
	else if (!s.debounce)
		target = s.mode == "build" ? Extrude(p, s, now) : Begin(p, s, now);
	Beam(p, s, target);
	return building ? Free(s) * 100.0 / Pool : left;
}

function HyperMatter::Show(b, stage) {
	if (b.stage == stage)
		return;
	b.stage = stage;
	b.ent.SetSkin(b[stage]);
}

function HyperMatter::Age(id, b, now) {
	if (!b.ent.IsValid()) {
		Detach(b);
		delete Blocks[id];
		return;
	}
	local age = now - b.born;
	if (b.dieAt > 0.0 ? now >= b.dieAt : age >= Life)
		Break(b, false);
	else if (b.dieAt > 0.0 ? b.loose && now >= b.dieAt - Burnt : age >= Life - Burnt)
		Show(b, "spent");
	else if (b.stage == "hot" && age >= Hot)
		Show(b, "live");
}

function HyperMatter::Tick(now) {
	foreach (id, b in clone Blocks)
		Age(id, b, now);
	foreach (id, st in clone Structures) {
		local left = false;
		foreach (b in st.blocks)
			left = left || (b != null && b.ent.IsValid());
		if (!left && id != Active(st))
			delete Structures[id];
	}
}

function HyperMatter::OnGameEvent_player_death(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null)
		Forget(p);
}

function HyperMatter::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p == null)
		return;
	Forget(p);
	if (p.entindex() in State)
		delete State[p.entindex()];
}

::HyperDM.Register(HyperMatter);
