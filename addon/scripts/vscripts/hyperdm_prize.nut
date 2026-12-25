const PRIZE_NODRAW = 32;
const PRIZE_CARRIED = 1;
const PRIZE_NAME = "hyperdm_great";
const PRIZE_DUCKING = 2;
const PRIZE_TRIGGER = 8;

// The one great gun of a match: the tau cannon, the gluon gun, the materializer or the portal gun. The first canister brings it, whoever carries one that kills is marked for everyone,
// and it stays where they die.
::HyperPrize <- {
	Id = "prize",
	// The one gun the game has left over that is in every player's weapon menu. It is the AK (hyperdm_ak.nut), and in the hands of the carrier the great gun.
	Weapon = "weapon_cubemap",
	// Bots leave the builders alone, and nothing marks who carries one.
	Kinds = {
		tau = { feature = "HyperTau", model = "models/hyperdm/w_tau2.mdl", view = "models/hyperdm/v_tau2.mdl", skin = "GoldSkin", scale = 1.6, pose = "_shotgun" },
		gluon = { feature = "HyperGluon", model = "models/hyperdm/w_gluon.mdl", view = "models/hyperdm/v_gluon.mdl", skin = "TealSkin", scale = 1.2, pose = "_gravgun" },
		matter = { feature = "HyperMatter", model = "models/weapons/w_physics.mdl", view = "models/weapons/v_superphyscannon.mdl", skin = "TealSkin", scale = 1.2, pose = "_gravgun", builder = true },
		portal = { feature = "HyperPortal", model = "models/hyperdm/w_portal.mdl", view = "models/hyperdm/v_portal.mdl", skin = "WhiteSkin", scale = 1.6, pose = "_gravgun", builder = true }
	},
	Height = 44.0,
	Reach = 60.0,
	Beside = 80.0,
	// An AK on the ground this close to the carrier cannot be touched.
	Apart = 130.0,
	Spin = 120.0,
	// Seconds it waits where it fell before it is back where the canister landed.
	Stay = 60.0,
	// Bots fire at enemies in sight this close to where they aim (a cosine), and look again this often.
	BotAim = 0.99,
	BotRange = 2000.0,
	BotLook = 0.2,
	// Seconds an enemy has to stay in a bot's sights before it fires.
	BotReact = 0.4,

	EyeSprite = "sprites/hyperdm_eye.vmt",
	EyeColor = "255 150 20",
	EyeScale = 0.09,
	EyeAhead = 1.5,
	EyeGap = 1.3,

	Kind = null,
	Home = null,
	Holder = null,
	Item = null,
	Ground = null,
	Gun = null,
	ArmAt = 0.0,
	Handed = false,
	Look = { at = 0.0, seen = false, since = null },
	Posed = { name = "", at = 0.0 },
	// What a bot had to give up for the great gun, to drop when it loses it.
	Taken = [],
	Eyes = []
}

function HyperPrize::Start() {
	local names = [];
	foreach (name, kind in Kinds)
		names.append(name);
	Kind = names[RandomInt(0, names.len() - 1)];
	::HyperDM.Log("this match has the " + Kind);
}

function HyperPrize::Precache() {
	PrecacheModel(EyeSprite);
	foreach (kind in Kinds) {
		PrecacheModel(kind.model);
		PrecacheModel(kind.view);
	}
}

function HyperPrize::Feature() {
	return getroottable()[Kinds[Kind].feature];
}

// The canister leans back the way it came, so the gun goes on the other side.
function HyperPrize::Arrive(spot, yaw) {
	if (Home != null)
		return;
	local up = Vector(0, 0, 40);
	local out = QAngle(0, yaw, 0).Forward() * -Beside;
	local side = ::HyperSupply.Trace(spot + up, spot + up + out);
	local floor = ::HyperSupply.Trace(spot + up + out * (side.fraction * 0.8), spot + out * (side.fraction * 0.8) - Vector(0, 0, 256));
	Home = floor.hit ? floor.pos : spot;
	Place(Home);
}

function HyperPrize::Clear() {
	if (Item == null)
		return;
	foreach (ent in Item.ents)
		if (ent.IsValid())
			ent.Kill();
	Item = null;
}

function HyperPrize::Place(floor) {
	Clear();
	local kind = Kinds[Kind];
	local at = floor + Vector(0, 0, Height);
	local gun = SpawnEntityFromTable("prop_dynamic_override", { origin = at, model = kind.model, solid = 0, disableshadows = 1 });
	gun.SetModelScale(kind.scale, 0.0);
	local drawn = ::HyperClarity.Frame(gun, Kind, ::HyperClarity[kind.skin]);
	drawn.outline.SetModelScale(kind.scale, 0.0);
	Item = { gun = gun, floor = floor, ents = [ gun, drawn.outline, drawn.beacon ], till = Time() + Stay };
}

function HyperPrize::Offer(now) {
	if (now >= Item.till && (Item.floor - Home).Length() > 1.0)
		Place(Home);
	if (!Item.gun.IsValid())
		Place(Item.floor);
	Item.gun.SetAbsAngles(QAngle(0, (now * Spin) % 360.0, 0));
	foreach (p in ::HyperDM.Players()) {
		local way = p.GetOrigin() - Item.floor;
		if (::HyperDM.Playing(p) && !("builder" in Kinds[Kind] && IsPlayerABot(p)) && fabs(way.z) < Reach * 1.5 && Vector(way.x, way.y, 0).Length() < Reach) {
			Take(p);
			if (Holder != null)
				return;
		}
	}
}

function HyperPrize::Take(p) {
	Clear();
	Holder = p;
	Ground = p.GetOrigin();
	Gun = null;
	ArmAt = 0.0;
	Handed = false;
	::HyperClarity.Wanted = "builder" in Kinds[Kind] ? null : p;
	::HyperClarity.WantedSkin = ::HyperClarity[Kinds[Kind].skin];
	::HyperDM.Heal(p, 100 - p.GetHealth());
	::HyperDM.Shield(p, 100);
	Feature().Take(p);
}

function HyperPrize::Leave(floor) {
	Dark();
	Feature().Hush(Holder);
	if (Gun != null && Gun.IsValid() && !(Holder.IsValid() && IsPlayerABot(Holder) && Holder.IsAlive()))
		EntFireByHandle(Gun, "Kill", "", 0.0, null, null);
	Holder = null;
	Gun = null;
	::HyperClarity.Wanted = null;
	foreach (cls in Taken)
		::HyperLoot.Drop(cls, floor + Vector(0, 0, 40), Vector(0, 0, 0));
	Taken.clear();
	Place(floor);
}

function HyperPrize::Is(weapon) {
	return weapon != null && (weapon == Gun || weapon.GetName() == PRIZE_NAME);
}

function HyperPrize::Claim(p, gun) {
	Gun = gun;
	gun.KeyValueFromString("targetname", PRIZE_NAME);
	// Its charge is all it has, so there is nothing to reload.
	NetProps.SetPropInt(gun, "m_iPrimaryAmmoType", -1);
	if (Handed)
		return;
	// It was their AK, which they lose together with the great gun.
	Taken.append(Weapon);
	local held = NetProps.GetPropEntity(p, "m_hActiveWeapon");
	if (held != null && held != gun && held.GetClassname() != ::HyperGrav.Weapon)
		::HyperAk.Swap(p, held, gun);
}

// The game draws a new gun at once for a player with empty hands. Clients refuse a "use" sent by the server.
function HyperPrize::Empty(p) {
	local held = NetProps.GetPropEntity(p, "m_hActiveWeapon");
	if (held == null || ::HyperGrav.Carrying(held))
		return null;
	NetProps.SetPropEntity(p, "m_hActiveWeapon", null);
	return held;
}

function HyperPrize::PutAway(p, held) {
	if (NetProps.GetPropEntity(p, "m_hActiveWeapon") == null) {
		NetProps.SetPropEntity(p, "m_hActiveWeapon", held);
		return;
	}
	NetProps.SetPropInt(held, "m_fEffects", NetProps.GetPropInt(held, "m_fEffects") | PRIZE_NODRAW);
	NetProps.SetPropInt(held, "m_iState", PRIZE_CARRIED);
}

function HyperPrize::Arm(p, now) {
	local cls = Weapon;
	foreach (w in ::HyperLoot.Weapons(p))
		if (w.GetClassname() == cls) {
			Claim(p, w);
			return;
		}
	if (now < ArmAt)
		return;
	ArmAt = now + 0.5;
	// One the game refused to hand over last time lies at their feet.
	local loose = null;
	while ((loose = Entities.FindByClassname(loose, cls)) != null)
		if (Handed && loose.GetOwner() == null && (loose.GetOrigin() - p.GetOrigin()).Length() < Beside)
			loose.Kill();
	Handed = true;
	Hand(p, cls);
}

// The game puts the leftover gun's own model in hand at every draw.
function HyperPrize::Wear(p) {
	local kind = Kinds[Kind], view = NetProps.GetPropEntityArray(p, "m_hViewModel", 0);
	if (view == null || view.GetModelName() == kind.view)
		return;
	view.SetModel(kind.view);
	NetProps.SetPropInt(Gun, "m_iWorldModelIndex", PrecacheModel(kind.model));
	::HyperTau.Animate(p, "draw");
}

// Gives a gun and puts it in their hands.
function HyperPrize::Hand(p, cls) {
	local equip = SpawnEntityFromTable("game_player_equip", { spawnflags = 1, [cls] = 1 });
	local held = Empty(p);
	equip.AcceptInput("Use", "", p, p);
	if (held != null)
		PutAway(p, held);
	equip.Kill();
}

// Bots never fire a gun they do not know, so the trigger is pulled for them.
function HyperPrize::Aims(p, now, look) {
	if (now < look.at)
		return look.seen;
	look.at = now + BotLook;
	look.seen = false;
	local eye = p.EyePosition();
	local ahead = p.EyeAngles().Forward();
	foreach (other in ::HyperDM.Players()) {
		if (!::HyperDM.Enemy(p, other))
			continue;
		local way = other.GetCenter() - eye;
		local far = way.Norm();
		if (far > BotRange || way.Dot(ahead) < BotAim)
			continue;
		local t = { start = eye, end = other.GetCenter(), mask = HyperMask.SHOT, ignore = p };
		TraceLineEx(t);
		if (("enthit" in t) && t.enthit == other) {
			if (look.since == null)
				look.since = now;
			return look.seen = now - look.since >= BotReact;
		}
	}
	look.since = null;
	return false;
}

// Bots do not know the great guns and would go back to anything else they have, even a crowbar.
// A living bot with empty hands crashes the server, so the rest only goes once the great gun is out.
function HyperPrize::Disarm(p, now) {
	if (NetProps.GetPropEntity(p, "m_hActiveWeapon") != Gun) {
		if (now >= ArmAt) {
			Gun.Kill();
			Gun = null;
		}
		return;
	}
	foreach (w in ::HyperLoot.Weapons(p))
		if (w != Gun) {
			local cls = w.GetClassname();
			if (::HyperLoot.Keeps(w) && ::HyperLoot.Starters.find(cls) == null)
				Taken.append(cls);
			w.Kill();
		}
}

// The game has no stance for these guns and leaves the body limp, so another gun's stance is put on it every tick.
function HyperPrize::Pose() {
	local p = Holder;
	if (p != null && p.IsValid() && p.IsAlive())
		Stand(p, Posed, Kinds[Kind].pose);
}

// Holds the player model as the game does for its own guns: the borrowed classes have no poses.
function HyperPrize::Stand(p, posed, pose) {
	local now = Time();
	local moving = p.GetAbsVelocity().Length2D() > 1.0;
	local name = "idle";
	if (NetProps.GetPropEntity(p, "m_hGroundEntity") == null)
		name = "jump";
	else if (p.GetFlags() & PRIZE_DUCKING)
		name = moving ? "cwalk" : "cidle";
	else if (moving)
		name = "run";
	if (name != posed.name) {
		posed.name = name;
		posed.at = now;
	}
	local seq = p.LookupSequence(name + pose);
	if (seq < 0)
		return;
	local cycle = (now - posed.at) / p.GetSequenceDuration(seq);
	p.SetSequence(seq);
	p.SetCycle(name == "jump" && cycle > 1.0 ? 1.0 : cycle - cycle.tointeger());
}

function HyperPrize::Carry(p, now) {
	if (!("builder" in Kinds[Kind]))
		Glow(p);
	if (Gun == null || !Gun.IsValid() || Gun.GetOwner() != p) {
		Feature().Hush(p);
		Arm(p, now);
		return;
	}
	if (IsPlayerABot(p)) {
		Disarm(p, now);
		if (Gun == null)
			return;
	}
	if (NetProps.GetPropEntity(p, "m_hActiveWeapon") == Gun) {
		Wear(p);
		// Bots move after every entity has had its turn, and the event queue comes last.
		EntFireByHandle(p, "RunScriptCode", "::HyperPrize.Pose()", 0.0, null, null);
	}
	// The gun itself never fires; its feature does.
	NetProps.SetPropFloat(Gun, "m_flNextPrimaryAttack", now + 0.3);
	NetProps.SetPropFloat(Gun, "m_flNextSecondaryAttack", now + 0.3);
	local keys = NetProps.GetPropInt(p, "m_nButtons");
	if (IsPlayerABot(p) && Aims(p, now, Look))
		keys = keys | HyperKey.ATTACK;
	local left = Feature().Carry(p, now, NetProps.GetPropEntity(p, "m_hActiveWeapon") == Gun, keys);
	local clip = left < 0.0 ? 0 : left.tointeger();
	if (Gun.Clip1() != clip)
		Gun.SetClip1(clip);
}

function HyperPrize::Dark() {
	foreach (eye in Eyes)
		if (eye.IsValid())
			eye.Kill();
	Eyes.clear();
}

function HyperPrize::Glow(p) {
	if (Eyes.len() > 0 && Eyes[0].IsValid())
		return;
	Eyes.clear();
	local at = p.LookupAttachment("eyes");
	if (at <= 0)
		return;
	foreach (side in [ -EyeGap, EyeGap ]) {
		local eye = SpawnEntityFromTable("env_sprite", { origin = p.GetAttachmentOrigin(at), model = EyeSprite, rendercolor = EyeColor,
		                                                 rendermode = 5, scale = EyeScale, spawnflags = 1 });
		eye.AcceptInput("SetParent", "!activator", p, p);
		eye.AcceptInput("SetParentAttachment", "eyes", p, p);
		eye.SetLocalOrigin(Vector(EyeAhead, side, 0));
		Eyes.append(eye);
	}
}

// The game takes a second gun of the same name for its ammunition, so the carrier would use up an AK by walking over it.
function HyperPrize::Spare() {
	local gun = null;
	while ((gun = Entities.FindByClassname(gun, Weapon)) != null)
		if (gun.GetOwner() == null) {
			if (Holder != null && (gun.GetOrigin() - Holder.GetCenter()).Length() < Apart)
				gun.RemoveSolidFlags(PRIZE_TRIGGER);
			else
				gun.AddSolidFlags(PRIZE_TRIGGER);
		}
}

function HyperPrize::Tick(now) {
	if (Holder != null && !::HyperDM.Playing(Holder))
		Leave(Ground);
	if (Holder != null) {
		Carry(Holder, now);
		if (NetProps.GetPropEntity(Holder, "m_hGroundEntity") != null)
			Ground = Holder.GetOrigin();
	}
	else if (Item != null)
		Offer(now);
	Spare();
}

function HyperPrize::OnGameEvent_player_death(params) {
	local victim = ::HyperDM.FromUserid(params.userid);
	if (victim == null || victim != Holder)
		return;
	local below = ::HyperSupply.Trace(victim.GetCenter(), victim.GetCenter() - Vector(0, 0, 512));
	Leave(below.hit ? below.pos : Ground);
}

function HyperPrize::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p == Holder)
		Leave(Ground);
}

::HyperDM.Register(HyperPrize);
