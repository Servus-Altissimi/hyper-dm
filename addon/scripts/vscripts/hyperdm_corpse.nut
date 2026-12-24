const CORPSE_GROUP = 11;
const CORPSE_DEBRIS = 256;
const CORPSE_HOLLOW = 4;

// A body is the client's own ragdoll. The server keeps one unseen box beside it for the gravity gun; while someone carries or throws it, the
// box shows itself as a limp body that the client animates, and on impact the client makes the pieces.
::HyperCorpse <- {
	Id = "corpse",
	MaxBodies = 150,
	// From tools/corpse.py.
	Path = "models/hyperdm/corpse_",
	Models = [ "male_01", "male_02", "male_03", "male_04", "male_05", "male_06", "male_07", "male_08", "male_09", "female_01", "female_02",
	           "female_03", "female_04", "female_06", "female_07", "combine_soldier", "combine_soldier_prisonguard", "combine_super_soldier", "police" ],
	// How high the chest hangs over the feet, and how high it lies.
	Chest = 49.0,
	Lying = 8.0,
	RagdollMass = 170.0,
	// By now every client has made its ragdoll, so it no longer needs the player it came from.
	SettleAfter = 1.0,

	ThrownSpeed = 350.0,
	// Letting go while turning is no throw.
	FlungSpeed = 650.0,
	ImpactChange = 250.0,
	ThrownFor = 6.0,
	TowedFor = 0.4,
	RestSpeed = 40.0,
	StillSpeed = 5.0,
	PieceKeep = 0.25,
	PieceLift = 120.0,
	Sounds = [ "physics/flesh/flesh_bloody_break.wav", "physics/body/body_medium_break2.wav" ],

	SweepEvery = 0.5,
	SweepAt = 0.0,
	Bodies = []
}

function HyperCorpse::Precache() {
	foreach (name in Models)
		PrecacheModel(Path + name + ".mdl");
	foreach (path in Sounds)
		PrecacheSound(path);
}

function HyperCorpse::Limp(model) {
	local parts = split(model, "/");
	local name = parts[parts.len() - 1];
	name = name.slice(0, name.len() - 4);
	return Models.find(name) == null ? null : Path + name + ".mdl";
}

function HyperCorpse::Make(p) {
	local ragdoll = NetProps.GetPropEntity(p, "m_hRagdoll");
	local limp = ragdoll == null ? null : Limp(p.GetModelName());
	if (limp == null)
		return null;
	local yaw = p.EyeAngles().y;
	// It starts out on its back, the way it will most likely land.
	local handle = SpawnEntityFromTable("prop_physics_override", { origin = p.GetOrigin() + Vector(0, 0, Chest), angles = QAngle(-90, yaw, 0), model = limp,
	                                                               skin = p.GetSkin(), health = 0, spawnflags = CORPSE_DEBRIS });
	Hide(handle);
	// The same shove as the ragdoll gets, so both end up in the same place.
	handle.SetPhysVelocity(p.GetAbsVelocity() + NetProps.GetPropVector(ragdoll, "m_vecForce") * (1.0 / RagdollMass));
	Hook(handle);
	local entry = { handle = handle, ragdoll = ragdoll, owner = p, model = p.GetModelName(), born = Time(), settled = false, held = false, hollow = false, slipped = false,
	                thrownAt = -1.0, towedAt = -1.0, velocity = Vector(0, 0, 0) };
	Bodies.append(entry);
	Trim();
	return entry;
}

function HyperCorpse::Hook(handle) {
	handle.ValidateScriptScope();
	local scope = handle.GetScriptScope();
	scope.Grabbed <- function() { ::HyperCorpse.Grab(self); };
	scope.Released <- function() { ::HyperCorpse.Release(self); };
	handle.ConnectOutput("OnPhysGunPickup", "Grabbed");
	scope.Dropped <- function() { ::HyperCorpse.Drop(self); };
	handle.ConnectOutput("OnPhysGunDrop", "Dropped");
	handle.ConnectOutput("OnPhysGunPunt", "Released");
}

function HyperCorpse::Entry(handle) {
	foreach (entry in Bodies)
		if (entry.handle == handle)
			return entry;
	return null;
}

function HyperCorpse::Bury(entry) {
	if (entry.ragdoll != null && entry.ragdoll.IsValid())
		entry.ragdoll.Kill();
	entry.ragdoll = null;
}

// Swaps the ragdoll on the floor for the limp body, which passes players and junk until it is thrown.
function HyperCorpse::Lift(entry) {
	Bury(entry);
	entry.handle.SetDrawEnabled(true);
	if (entry.hollow) {
		entry.hollow = false;
		entry.handle.RemoveSolidFlags(CORPSE_HOLLOW);
		entry.handle.AcceptInput("EnableMotion", "", null, null);
	}
}

function HyperCorpse::Hide(handle) {
	handle.SetDrawEnabled(false);
	handle.SetCollisionGroup(CORPSE_GROUP);
}

// The ragdoll seldom comes to rest right on the box, and an unseen box must not stop bullets. It is held still, or it would sink into the floor.
function HyperCorpse::Hollow(entry) {
	entry.hollow = true;
	entry.handle.AcceptInput("DisableMotion", "", null, null);
	entry.handle.AddSolidFlags(CORPSE_HOLLOW);
}

// The game makes a new body for a player only if the last one is no longer theirs.
function HyperCorpse::Disown(entry) {
	entry.settled = true;
	if (entry.owner != null && entry.owner.IsValid() && NetProps.GetPropEntity(entry.owner, "m_hRagdoll") == entry.ragdoll)
		NetProps.SetPropEntity(entry.owner, "m_hRagdoll", null);
	entry.owner = null;
	if (entry.ragdoll == null || !entry.ragdoll.IsValid())
		return;
	// Someone who joins later gets the body where it lies, not where its player is by then.
	NetProps.SetPropEntity(entry.ragdoll, "m_hPlayer", null);
	NetProps.SetPropVector(entry.ragdoll, "m_vecRagdollOrigin", entry.handle.GetOrigin() - Vector(0, 0, Lying));
	NetProps.SetPropVector(entry.ragdoll, "m_vecForce", Vector(0, 0, 0));
}

// Swaps the limp body for a ragdoll, which falls from where it hung.
function HyperCorpse::Lay(entry) {
	Bury(entry);
	local ragdoll = SpawnEntityFromTable("hl2mp_ragdoll", { origin = entry.handle.GetOrigin() });
	if (ragdoll == null)
		return;
	ragdoll.SetModel(entry.model);
	NetProps.SetPropVector(ragdoll, "m_vecRagdollOrigin", entry.handle.GetOrigin() - Vector(0, 0, Chest));
	NetProps.SetPropVector(ragdoll, "m_vecRagdollVelocity", entry.handle.GetPhysVelocity());
	entry.ragdoll = ragdoll;
	entry.born = Time();
	entry.settled = false;
	Hide(entry.handle);
}

function HyperCorpse::Grab(handle) {
	local entry = Entry(handle);
	if (entry == null)
		return;
	entry.held = true;
	entry.slipped = false;
	entry.thrownAt = entry.towedAt = -1.0;
	Lift(entry);
}

// The gun is drawing it in from afar.
function HyperCorpse::Tow(entry) {
	if (entry.towedAt < 0.0)
		Lift(entry);
	entry.thrownAt = -1.0;
	entry.towedAt = Time();
}

function HyperCorpse::Drop(handle) {
	local entry = Entry(handle);
	if (entry != null && ::HyperGrav.Slipped(entry)) {
		entry.held = false;
		entry.slipped = true;
		Tow(entry);
		return;
	}
	Release(handle, FlungSpeed);
}

function HyperCorpse::Release(handle, limit = null) {
	local entry = Entry(handle);
	if (entry == null)
		return;
	entry.held = false;
	entry.velocity = handle.GetPhysVelocity();
	if (entry.velocity.Length() < (limit == null ? ThrownSpeed : limit)) {
		Lay(entry);
		return;
	}
	Lift(entry);
	handle.SetCollisionGroup(0);
	entry.thrownAt = Time();
}

function HyperCorpse::Remove(entry) {
	Bury(entry);
	if (entry.handle.IsValid())
		entry.handle.Kill();
}

function HyperCorpse::Trim() {
	for (local i = 0; i < Bodies.len() && Bodies.len() > MaxBodies;)
		if (Bodies[i].held)
			i++;
		else
			Remove(Bodies.remove(i));
}

function HyperCorpse::Break(entry) {
	local handle = entry.handle;
	local spot = handle.GetOrigin();
	Bury(entry);
	EmitSoundOn(Sounds[RandomInt(0, Sounds.len() - 1)], handle);
	local way = Vector(entry.velocity.x, entry.velocity.y, entry.velocity.z);
	way.Norm();
	for (local i = 0; i < 4; i++) {
		local side = way + Vector(RandomFloat(-1, 1), RandomFloat(-1, 1), RandomFloat(-1, 1));
		side.Norm();
		::HyperGore.Burst(spot, side);
		::HyperGore.Splat(spot, side, 220.0, i == 0 ? "l" : "m");
	}
	// The client's pieces start with the speed the box has now.
	handle.SetPhysVelocity(handle.GetPhysVelocity() * PieceKeep + Vector(0, 0, PieceLift));
	handle.AcceptInput("Break", "", null, null);
	handle.Kill();
}

function HyperCorpse::Tick(now) {
	local all = now >= SweepAt;
	if (all)
		SweepAt = now + SweepEvery;
	for (local i = Bodies.len() - 1; i >= 0; i--) {
		local entry = Bodies[i];
		// Most lie still, and there can be a lot of them.
		if (!all && entry.settled && !entry.held && entry.thrownAt < 0.0 && entry.towedAt < 0.0)
			continue;
		if (!entry.handle.IsValid()) {
			Bury(Bodies.remove(i));
			continue;
		}
		// Someone who is kicked dies on the way out and takes the ragdoll along.
		if (entry.ragdoll != null && !entry.ragdoll.IsValid()) {
			Remove(Bodies.remove(i));
			continue;
		}
		if (!entry.settled && now - entry.born > SettleAfter && (entry.owner == null || !entry.owner.IsValid() || entry.owner.IsAlive()))
			Disown(entry);
		if (entry.towedAt >= 0.0 && now - entry.towedAt > TowedFor) {
			entry.towedAt = -1.0;
			Lay(entry);
		}
		if (entry.ragdoll != null && !entry.hollow && now - entry.born > SettleAfter && entry.handle.GetPhysVelocity().Length() < StillSpeed)
			Hollow(entry);
		if (entry.held || entry.thrownAt < 0.0)
			continue;
		local velocity = entry.handle.GetPhysVelocity();
		if (entry.velocity.Length() >= ThrownSpeed && (velocity - entry.velocity).Length() >= ImpactChange) {
			Bodies.remove(i);
			Break(entry);
			continue;
		}
		entry.velocity = velocity;
		if (now - entry.thrownAt > ThrownFor || velocity.Length() < RestSpeed && now - entry.thrownAt > 0.5) {
			entry.thrownAt = -1.0;
			Lay(entry);
		}
	}
}

function HyperCorpse::OnGameEvent_player_spawn(params) {
	Part(::HyperDM.FromUserid(params.userid));
}

function HyperCorpse::OnGameEvent_player_disconnect(params) {
	Part(::HyperDM.FromUserid(params.userid));
}

function HyperCorpse::Part(p) {
	foreach (entry in Bodies)
		if (p != null && entry.owner == p)
			Disown(entry);
}

::HyperDM.Register(HyperCorpse);
