function HyperDM::StartMove(p, s, buttons, now, move) {
	if (s.move != "" || !Spend(p, s, move))
		return;
	local dir = MoveDir(p, buttons);
	if (dir == null)
		dir = Flat(p.EyeAngles().Forward());
	local speed = move == "heavy" ? HeavySpeed : (move == "slide" ? SlideSpeed : DashSpeed);
	local time = move == "heavy" ? HeavyTime : (move == "slide" ? SlideTime : DashTime);

	s.move = move;
	s.moveDir = dir;
	s.moveUntil = now + time;
	s.hits = {};
	s.parried = {};
	if (move == "dash")
		s.dashCooldownUntil = now + DashCooldown;

	local vel = p.GetAbsVelocity();
	p.SetAbsVelocity(Vector(dir.x * speed, dir.y * speed, vel.z));
	if (move == "slide")
		try { p.SetFriction(SlideFriction); } catch (e) {}
	EmitSoundOn(Sounds.Dash, p);
	MoveCheck(p, s);
}

function HyperDM::EndMove(p, s) {
	if (s.move == "")
		return;
	local was = s.move;
	s.move = "";
	if (was == "slide")
		try { p.SetFriction(1.0); } catch (e) {}
}

function HyperDM::MoveCheck(p, s) {
	local centre = p.GetOrigin() + Vector(0, 0, 36);
	Parry(p, s, centre);
	local heavy = s.move == "heavy";
	foreach (target in Targets(p, centre, s.moveDir, s.hits, HitDot)) {
		if (GloryFinish(p, s, target))
			continue;
		local push = heavy ? HeavyPush : DashPush;
		local lift = heavy ? HeavyLift : DashLift;
		if (s.move == "slide")
			lift = HeavyLift;
		Push(target, s.moveDir * push + Vector(0, 0, lift));
		target.TakeDamage(heavy ? HeavyDamage : DashDamage, HyperDmg.CLUB, p);
		EmitSoundOn(Sounds.Hit, target);
	}
}

function HyperDM::DoubleJump(p, s) {
	if (!Spend(p, s, "jump"))
		return;
	s.jumps--;
	local vel = p.GetAbsVelocity();
	local dir = MoveDir(p, Buttons(p));
	if (dir != null) {
		local flat = Vector(vel.x, vel.y, 0).Length();
		vel.x = dir.x * flat;
		vel.y = dir.y * flat;
	}
	vel.z = JumpSpeed;
	p.SetAbsVelocity(vel);
	ResetFall(p);
	EmitSoundOn(Sounds.Jump, p);
}

function HyperDM::StartKick(p, s, now) {
	if (!Spend(p, s, "kick"))
		return;
	local dir = p.EyeAngles().Forward();
	if (dir.z < -0.6) {
		dir.z = -0.6;
		dir.Norm();
	}
	local pitch = p.EyeAngles().x;
	if (pitch > 180.0) pitch -= 360.0;
	local level = 1.0 - fabs(pitch) / 90.0;
	if (level < 0.0) level = 0.0;
	local launch = s.wallRun || now - s.wallRunAt <= WallKickGrace;

	EndMove(p, s);
	EndWallRun(p, s);
	s.wallRunAt = -10.0;
	p.SetAbsVelocity(dir * (launch ? KickSpeed * WallKickSpeed : KickSpeed) + Vector(0, 0, KickLift * level));
	ResetFall(p);
	Gravity(p, KickGravity);
	s.kick = true;
	s.kickUntil = now + KickTime;
	s.kickDir = dir;
	s.hits = {};
	s.parried = {};
	s.kickLaunch = launch;
	s.kicks--;
	EmitSoundOn(Sounds.Kick, p);
}

function HyperDM::EndKick(p, s, hit) {
	if (!s.kick)
		return;
	s.kick = false;
	Gravity(p, 1.0);
	if (!hit && Hyper(s, Time()))
		s.kicks = AirKicks;
}

function HyperDM::KickCheck(p, s) {
	local centre = p.GetOrigin() + Vector(0, 0, 36);
	local hit = Parry(p, s, centre);
	foreach (target in Targets(p, centre, s.kickDir, s.hits, KickDot)) {
		hit = true;
		if (GloryFinish(p, s, target))
			continue;
		Push(target, s.kickDir * KickPush + Vector(0, 0, KickLaunchUp));
		target.TakeDamage(KickDamage * (s.kickLaunch ? WallKickDamage : 1.0), HyperDmg.CLUB, p);
		EmitSoundOn(Sounds.Hit, target);
	}
	if (hit) {
		Bounce(p, s);
		return;
	}
	local trace = { start = centre, end = centre + s.kickDir * WallKickReach, ignore = p, mask = 33570827 };
	TraceLineEx(trace);
	if (trace.hit && (!("enthit" in trace) || trace.enthit == null || !trace.enthit.IsPlayer()))
		WallBounce(p, s);
}

function HyperDM::Bounce(p, s) {
	local back = Flat(s.kickDir) * -BounceBack;
	p.SetAbsVelocity(Vector(back.x, back.y, BounceUp));
	ResetFall(p);
	EndKick(p, s, true);
	if (RefundOnHit) {
		s.kicks = AirKicks;
		Refund(s, Cost.kick);
	}
}

function HyperDM::WallBounce(p, s) {
	local back = Flat(s.kickDir) * -BounceBack;
	p.SetAbsVelocity(Vector(back.x, back.y, BounceUp));
	ResetFall(p);
	EndKick(p, s, true);
	s.kicks = AirKicks;
	EmitSoundOn(Sounds.Dash, p);
}

function HyperDM::StartDive(p, s, side, now) {
	if (!Spend(p, s, "dive"))
		return;
	local yaw = p.EyeAngles().y * 0.0174533;
	local right = Vector(sin(yaw), -cos(yaw), 0) * side.tofloat();
	local vel = p.GetAbsVelocity();
	p.SetAbsVelocity(Vector(right.x * DiveSpeed, right.y * DiveSpeed, vel.z + 120.0));
	s.dive = "dash";
	s.diveUntil = now + DiveTime;
	s.diveCooldownUntil = now + DiveCooldown;
	s.godUntil = now + DiveGod;
	try { NetProps.SetPropInt(p, "m_takedamage", 0); } catch (e) {}
	EmitSoundOn(Sounds.Dash, p);
}

function HyperDM::DiveUpdate(p, s, now) {
	if (now < s.diveUntil)
		return;
	if (s.dive == "dash") {
		s.dive = "slow";
		s.diveUntil = now + DiveSlowTime;
	} else
		s.dive = "";
}

function HyperDM::Mortal(p, s) {
	s.godUntil = 0.0;
	try { NetProps.SetPropInt(p, "m_takedamage", 2); } catch (e) {}
}

function HyperDM::Parry(p, s, centre) {
	local dir = p.EyeAngles().Forward();
	local any = false;
	foreach (cls in Projectiles) {
		local ent = null;
		while ((ent = Entities.FindByClassnameWithin(ent, cls, centre, ParryRange)) != null) {
			if (!Mark(s.parried, ent) || ent.GetOwner() == p)
				continue;
			Deflect(p, ent, cls, dir);
			any = true;
		}
	}
	if (any) {
		Refund(s, Cost.kick);
		EmitSoundOn(Sounds.Parry, p);
	}
	return any;
}

function HyperDM::Deflect(p, ent, cls, dir) {
	local speed = ent.GetAbsVelocity().Length() * ParryScale;
	if (speed < ParryMin)
		speed = ParryMin;
	ent.SetOwner(p);
	try { NetProps.SetPropEntity(ent, "m_hThrower", p); } catch (e) {}
	try { NetProps.SetPropEntity(ent, "m_hOwner", null); } catch (e) {}
	local yaw = atan2(dir.y, dir.x) / 0.0174533;
	local pitch = -asin(dir.z) / 0.0174533;
	ent.SetAbsAngles(QAngle(pitch, yaw, 0));
	if (cls == "prop_combine_ball" || cls == "npc_grenade_frag")
		try { ent.SetPhysVelocity(dir * speed); } catch (e) { ent.SetAbsVelocity(dir * speed); }
	else
		ent.SetAbsVelocity(dir * speed);
}
