const AK_HEAD = 1;
const AK_ACTIVE = 2;
const AK_TRIGGER = 8;

// The AK47 of the Half-Life 2 beta, an ordinary gun from the canister. The game holds, reloads and drops it by itself; its shots are made here, since the class
// it borrows has none. The great guns borrow the same one, see hyperdm_prize.nut.
::HyperAk <- {
	Id = "ak",
	Weapon = "weapon_cubemap",
	// The kill feed of the game has none for this gun.
	Icon = "ar2",
	Every = 0.08,
	Damage = 34.0,
	// Kills through a full suit.
	Head = 6.0,
	// A trace does not tell what it hit, so a shot this close to the eyes is one to the head.
	HeadSize = 7.0,
	// Half the cone in tangents: the first shot, what each shot adds, the most, and what a second takes off once it has rested.
	Tight = 0.006,
	Bloom = 0.0015,
	Loose = 0.02,
	Settle = 0.1,
	Rest = 0.15,
	Punch = 1.0,
	Clip = 30,
	// The model's kicks as a burst goes on, strong and weak in turn so each shot shows; the last two repeat.
	Kicks = [ 3, 1, 3, 1, 4, 2 ],
	Reach = 8192.0,
	Pose = "_ar2",
	Sounds = { Fire = "weapons/hyperdm/ak_fire.wav", Out = "weapons/hyperdm/ak_out.wav", In = "weapons/hyperdm/ak_in.wav" },
	// Seconds into the reload.
	Reload = { Out = 0.35, In = 1.2 },

	// The bots do not know this gun, so they are told to draw it.
	DrawEvery = 2.0,
	// How much wider they shoot. Their shots to the head count as any other.
	BotCone = 0.03,

	// One on the ground cannot be touched while a player who has one is this close, unless a player without is closer. Within the second reach it never can.
	Near = 130.0,
	Touch = 70.0,

	Hands = {},
	DrawAt = 0.0
}

function HyperAk::Precache() {
	foreach (name, path in Sounds)
		PrecacheSound(path);
	foreach (model in [ "models/hyperdm/v_ak.mdl", "models/hyperdm/w_ak.mdl" ])
		PrecacheModel(model);
}

function HyperAk::Play(p, sound, channel, level) {
	EmitSoundEx({ sound_name = sound, entity = p, channel = channel, volume = 1.0, sound_level = level, pitch = RandomInt(97, 103) });
}

// Draws the tracer and the bullet hole, with the sounds the game has for them.
function HyperAk::Mark(p, hand, muzzle, spot, dir) {
	if (hand.tracer == null || !hand.tracer.IsValid()) {
		hand.aim = SpawnEntityFromTable("info_target", { origin = spot });
		local name = "hyperdm_aim_" + hand.aim.entindex();
		hand.aim.KeyValueFromString("targetname", name);
		hand.tracer = SpawnEntityFromTable("env_gunfire", { origin = muzzle, target = name, startdisabled = 1, minburstsize = 1, maxburstsize = 1, minburstdelay = 9999,
		                                                    maxburstdelay = 9999, rateoffire = 1, spread = 0, collisions = 1, shootsound = "" });
	}
	hand.aim.SetAbsOrigin(spot + dir * 4);
	hand.tracer.SetAbsOrigin(muzzle);
	hand.tracer.AcceptInput("Enable", "", null, null);
}

// Marks and hurts what a shot hit, at the far side of any portals.
function HyperAk::Land(p, gun, hand, shot, damage, more) {
	local t = shot.t;
	if (!t.hit)
		return;
	Mark(p, hand, shot.doors.len() == 0 ? ::HyperGrav.Muzzle(p) : shot.from, t.pos, shot.dir);
	local struck = ("enthit" in t) ? t.enthit : null;
	if (struck == null || struck.GetClassname() == "worldspawn" || struck.IsPlayer() && !::HyperDM.Enemy(p, struck))
		return;
	local head = false;
	if (struck.IsPlayer()) {
		local way = struck.EyePosition() - shot.from;
		head = (way - shot.dir * way.Dot(shot.dir)).Length() < HeadSize;
		NetProps.SetPropInt(struck, "m_LastHitGroup", head ? AK_HEAD : 0);
	}
	struck.TakeDamageEx(gun.GetClassname() == Weapon ? ::HyperDM.Blame(p, Icon) : p, p, gun, shot.dir * 1500.0, t.pos, head ? damage * more : damage, HyperDmg.BULLET);
}

// A random direction within a cone around the aim.
function HyperAk::Stray(a, cone) {
	local turn = RandomFloat(0, 6.2832);
	local off = cone * sqrt(RandomFloat(0, 1));
	local dir = a.Forward() + a.Left() * (cos(turn) * off) + a.Up() * (sin(turn) * off);
	dir.Norm();
	return dir;
}

function HyperAk::Shoot(p, gun, hand) {
	local dir = Stray(p.EyeAngles(), IsPlayerABot(p) ? hand.cone + BotCone : hand.cone);
	local eye = p.EyePosition();
	local shot = ::HyperPortal.Follow(eye, dir, Reach, p);
	local kick = Kicks[hand.burst < Kicks.len() ? hand.burst : Kicks.len() - 2 + hand.burst % 2];
	hand.burst++;
	hand.cone = hand.cone + Bloom < Loose ? hand.cone + Bloom : Loose;
	gun.SetClip1(gun.Clip1() - 1);
	Play(p, Sounds.Fire, 1, 95);
	::HyperTau.Animate(p, "fire" + kick);
	p.ViewPunch(QAngle(-Punch, RandomFloat(-Punch, Punch) * 0.5, 0));
	Land(p, gun, hand, shot, Damage, IsPlayerABot(p) ? 1.0 : Head);
}

function HyperAk::Hold(p, gun, now) {
	local id = p.entindex();
	if (!(id in Hands))
		Hands[id] <- { cone = Tight, burst = 0, next = 0.0, tracer = null, aim = null, posed = { name = "", at = 0.0 }, look = { at = 0.0, seen = false, since = null }, reload = -1.0, step = 0 };
	local hand = Hands[id];
	if (now > hand.next + Rest) {
		hand.cone = hand.cone - Settle * ::HyperDM.LastDelta > Tight ? hand.cone - Settle * ::HyperDM.LastDelta : Tight;
		hand.burst = 0;
	}
	local busy = NetProps.GetPropInt(gun, "m_bInReload") != 0;
	Clicks(p, hand, busy, now);
	// The game fires a shot of its own in the very frame a reload ends, so the trigger is dead until then.
	local wants = !busy && Wants(p, gun);
	Lock(p, busy || wants);
	// It may have the trigger when the gun is empty, as that makes it reload, and it starts and ends a reload only when the next attack is due.
	if (wants)
		NetProps.SetPropFloat(gun, "m_flNextPrimaryAttack", now);
	else if (gun.Clip1() > 0 && !busy)
		NetProps.SetPropFloat(gun, "m_flNextPrimaryAttack", now + 0.3);
	EntFireByHandle(p, "RunScriptCode", "::HyperAk.Stand(self)", 0.0, null, null);
	if (busy || wants || gun.Clip1() <= 0 || now < hand.next || now < NetProps.GetPropFloat(p, "m_flNextAttack"))
		return;
	local pull = (NetProps.GetPropInt(p, "m_nButtons") & HyperKey.ATTACK) != 0;
	if (!pull && !(IsPlayerABot(p) && ::HyperPrize.Aims(p, now, hand.look)))
		return;
	hand.next = now - hand.next < Every ? hand.next + Every : now + Every;
	Shoot(p, gun, hand);
}

function HyperAk::Wants(p, gun) {
	return (NetProps.GetPropInt(p, "m_nButtons") & HyperKey.RELOAD) != 0 && gun.Clip1() < Clip;
}

function HyperAk::Lock(p, on) {
	local off = NetProps.GetPropInt(p, "m_afButtonDisabled");
	NetProps.SetPropInt(p, "m_afButtonDisabled", on ? off | HyperKey.ATTACK : off & ~HyperKey.ATTACK);
}

function HyperAk::Clicks(p, hand, busy, now) {
	if (!busy) {
		hand.reload = -1.0;
		return;
	}
	if (hand.reload < 0.0) {
		hand.reload = now;
		hand.step = 0;
	}
	foreach (i, name in [ "Out", "In" ])
		if (hand.step == i && now - hand.reload >= Reload[name]) {
			hand.step++;
			Play(p, Sounds[name], 6, 70);
		}
}

function HyperAk::Stand(p) {
	if (p.IsAlive() && p.entindex() in Hands)
		::HyperPrize.Stand(p, Hands[p.entindex()].posed, Pose);
}

function HyperAk::Forget(p) {
	local id = p.entindex();
	if (!(id in Hands))
		return;
	Lock(p, false);
	Clear(delete Hands[id]);
}

function HyperAk::Clear(hand) {
	foreach (ent in [ hand.tracer, hand.aim ])
		if (ent != null && ent.IsValid())
			ent.Kill();
}

function HyperAk::Swap(p, held, gun) {
	NetProps.SetPropEntity(p, "m_hActiveWeapon", gun);
	::HyperPrize.PutAway(p, held);
	NetProps.SetPropInt(gun, "m_fEffects", NetProps.GetPropInt(gun, "m_fEffects") & ~PRIZE_NODRAW);
	NetProps.SetPropInt(gun, "m_iState", AK_ACTIVE);
}

function HyperAk::Draw(p, held) {
	// The claws of a gravity gun keep glowing when it is put away like this.
	if (held.GetClassname() == ::HyperGrav.Weapon)
		return;
	foreach (w in ::HyperLoot.Weapons(p))
		if (w.GetClassname() == Weapon && w.Clip1() > 0) {
			Swap(p, held, w);
			return;
		}
}

function HyperAk::Lying() {
	local all = [], gun = null;
	while ((gun = Entities.FindByClassname(gun, Weapon)) != null)
		if (gun.GetOwner() == null)
			all.append(gun);
	return all;
}

function HyperAk::Has(p) {
	foreach (w in ::HyperLoot.Weapons(p))
		if (w.GetClassname() == Weapon)
			return true;
	return p == ::HyperPrize.Holder;
}

// The game takes a second gun of the same name for its ammunition, so whoever has an AK or a great gun would use up any AK they walk over.
function HyperAk::Spare() {
	local guns = Lying().filter(@(i, gun) ::HyperPrize.Given.find(gun) == null);
	if (guns.len() == 0)
		return;
	local all = [];
	foreach (p in ::HyperDM.Players())
		if (::HyperDM.Playing(p))
			all.append({ p = p, has = Has(p) });
	foreach (gun in guns) {
		local with = Near, without = Near;
		foreach (one in all) {
			local far = (gun.GetOrigin() - one.p.GetCenter()).Length();
			if (one.has && far < with)
				with = far;
			else if (!one.has && far < without)
				without = far;
		}
		if (with < Touch || with < without)
			gun.RemoveSolidFlags(AK_TRIGGER);
		else
			gun.AddSolidFlags(AK_TRIGGER);
	}
}

function HyperAk::Tick(now) {
	Spare();
	local draw = now >= DrawAt;
	if (draw)
		DrawAt = now + DrawEvery;
	foreach (p in ::HyperDM.Players()) {
		local gun = ::HyperDM.Playing(p) ? NetProps.GetPropEntity(p, "m_hActiveWeapon") : null;
		if (gun != null && gun.GetClassname() == Weapon && !::HyperPrize.Is(gun))
			Hold(p, gun, now);
		else {
			Forget(p);
			if (draw && gun != null && IsPlayerABot(p) && !::HyperPrize.Is(gun))
				Draw(p, gun);
		}
	}
}

::HyperDM.Register(HyperAk);
