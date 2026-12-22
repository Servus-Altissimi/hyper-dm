function HyperDM::SolidAt(p, from, dir, reach) {
	local trace = { start = from, end = from + dir * reach, ignore = p, mask = 33570827 };
	TraceLineEx(trace);
	if (!trace.hit)
		return false;
	return !("enthit" in trace) || trace.enthit == null || !trace.enthit.IsPlayer();
}

function HyperDM::WallAt(p, centre, dir) {
	local feet = p.GetOrigin();
	if (!SolidAt(p, feet + Vector(0, 0, 20), dir, WallRunReach))
		return false;
	if (!SolidAt(p, feet + Vector(0, 0, 60), dir, WallRunReach))
		return false;
	local ahead = Flat(p.EyeAngles().Forward()) * 0.8 + dir;
	ahead.Norm();
	return SolidAt(p, centre, ahead, WallRunReach * 1.7);
}

function HyperDM::SetRoll(p, roll) {
	try {
		NetProps.SetPropVector(p, "m_Local.m_vecPunchAngle", Vector(0, 0, roll));
		NetProps.SetPropVector(p, "m_Local.m_vecPunchAngleVel", Vector(0, 0, 0));
	} catch (e) {}
}

function HyperDM::WallRunUpdate(p, s, buttons, pressed, now) {
	if (!(buttons & HyperKey.FORWARD) || s.stamina <= 0.0) {
		EndWallRun(p, s);
		return false;
	}
	local yaw = p.EyeAngles().y * 0.0174533;
	local right = Vector(sin(yaw), -cos(yaw), 0);
	local centre = p.GetOrigin() + Vector(0, 0, 36);

	if (!s.wallRun) {
		local vel = p.GetAbsVelocity();
		if (Vector(vel.x, vel.y, 0).Length() < WallRunMinSpeed || s.stamina < 5.0)
			return false;
		local side = 0;
		if (WallAt(p, centre, right))
			side = 1;
		else if (WallAt(p, centre, right * -1.0))
			side = -1;
		if (side == 0)
			return false;
		s.wallRun = true;
		s.wallSide = side;
		EndMove(p, s);
		Gravity(p, WallRunGravity);
		if (vel.z < WallRunHop) {
			vel.z = WallRunHop;
			p.SetAbsVelocity(vel);
		}
		ResetFall(p);
		EmitSoundOn(Sounds.Dash, p);
		return false;
	}

	if (!WallAt(p, centre, right * s.wallSide.tofloat())) {
		EndWallRun(p, s);
		return false;
	}
	if (pressed & HyperKey.JUMP) {
		WallJump(p, s, right);
		return true;
	}
	s.stamina -= WallRunDrain * s.dt;
	if (s.stamina < 0.0)
		s.stamina = 0.0;
	s.spentAt = now;
	SetRoll(p, -s.wallSide * WallRunRoll);
	return false;
}

function HyperDM::WallJump(p, s, right) {
	local away = right * (-s.wallSide.tofloat());
	local forward = Flat(p.EyeAngles().Forward());
	p.SetAbsVelocity(forward * WallJumpForward + away * WallJumpAway + Vector(0, 0, WallJumpUp));
	ResetFall(p);
	EndWallRun(p, s);
	s.jumps = ExtraJumps;
	EmitSoundOn(Sounds.Jump, p);
}

function HyperDM::EndWallRun(p, s) {
	if (!s.wallRun)
		return;
	s.wallRun = false;
	s.wallSide = 0;
	s.wallRunAt = Time();
	if (!s.kick)
		Gravity(p, 1.0);
	SetRoll(p, 0.0);
}
