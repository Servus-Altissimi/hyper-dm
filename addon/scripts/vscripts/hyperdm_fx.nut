function HyperDM::Scored(p) {
	local s = StateOf(p);
	local now = Time();
	Refund(s, KillRefund);
	if (s.stacks < StackMax)
		s.stacks++;
	s.stackUntil = now + StackSeconds;
	s.kills.append(now);
	while (s.kills.len() > 0 && now - s.kills[0] > HyperWindow)
		s.kills.remove(0);
	if (s.kills.len() >= HyperKills && !Hyper(s, now))
		StartHyper(p, s, now);
}

function HyperDM::StartHyper(p, s, now) {
	s.hyperUntil = now + HyperSeconds;
	s.kills.clear();
	s.stamina = StaminaMax;
	s.kicks = AirKicks;
	EmitSoundOn(Sounds.Hyper, p);
	ScreenFade(p, 255, 176, 60, 70, 0.4, 0.0, 1);
	if (s.trail == null || !s.trail.IsValid()) {
		s.trail = SpawnEntityFromTable("env_spritetrail", { origin = p.GetOrigin() + Vector(0, 0, 40), spritename = HyperTrail,
		                                                     rendercolor = HyperTrailColor, rendermode = 5, renderamt = 200,
		                                                     lifetime = 0.4, startwidth = 14.0, endwidth = 1.0 });
		s.trail.AcceptInput("SetParent", "!activator", p, p);
	}
}

function HyperDM::EndHyper(p, s) {
	s.hyperUntil = 0.0;
	if (s.trail != null && s.trail.IsValid())
		s.trail.Kill();
	s.trail = null;
}

function HyperDM::StartReel(p, s) {
	local now = Time();
	if (now < s.reelUntil)
		return;
	s.reelUntil = now + GlorySeconds;
	s.reelAt = now;
	EmitSoundOn(Sounds.Reel, p);
}

function HyperDM::Reel(p, s, now) {
	if (s.reelUntil <= 0.0)
		return;
	if (now >= s.reelUntil || p.GetHealth() > GloryHealth) {
		s.reelUntil = 0.0;
		return;
	}
	if (now < s.reelAt)
		return;
	s.reelAt = now + GloryPulse;
	local spark = SpawnEntityFromTable("env_spark", { origin = p.GetOrigin() + Vector(0, 0, 48), MaxDelay = 0, Magnitude = 2, TrailLength = 1, spawnflags = 0 });
	spark.AcceptInput("SparkOnce", "", null, null);
	EntFireByHandle(spark, "Kill", "", 0.3, null, null);
}

function HyperDM::GloryFinish(p, s, target) {
	local ts = StateOf(target);
	if (Time() >= ts.reelUntil)
		return false;
	local origin = target.GetOrigin() + Vector(0, 0, 36);
	ts.reelUntil = 0.0;
	target.TakeDamage(target.GetHealth() + 500, HyperDmg.CLUB | HyperDmg.ALWAYSGIB, p);
	Blast(origin);
	EmitSoundOn(Sounds.Glory, p);
	local ent = null;
	while ((ent = Entities.FindByClassnameWithin(ent, "player", origin, GloryRadius)) != null) {
		if (ent == target || !Enemy(p, ent))
			continue;
		Push(ent, Flat(ent.GetOrigin() - origin) * GloryPush + Vector(0, 0, GloryLift));
		ent.TakeDamage(GloryDamage, HyperDmg.BLAST, p);
	}
	local health = p.GetHealth() + GloryHeal;
	p.SetHealth(health > GloryMaxHealth ? GloryMaxHealth : health);
	s.stamina = StaminaMax;
	ScreenFade(p, 215, 45, 35, 60, 0.3, 0.0, 1);
	return true;
}

function HyperDM::Shockwave(victim) {
	local origin = victim.GetOrigin() + Vector(0, 0, 36);
	Shocks.append({ origin = origin, owner = victim, ring = 0, at = Time(), hits = {} });
	Blast(origin);
	EmitSoundOn(Sounds.Shock, victim);
	ScreenShake(origin, 8.0, 150.0, 0.6, ShockRadius * 1.5, 0, true);
}

function HyperDM::ShockTick(now) {
	for (local i = Shocks.len() - 1; i >= 0; i--) {
		local w = Shocks[i];
		if (now < w.at)
			continue;
		w.ring++;
		w.at = now + ShockGap;
		local outer = ShockRadius * w.ring / ShockRings;
		local owner = (w.owner != null && w.owner.IsValid()) ? w.owner : null;
		local ent = null;
		while ((ent = Entities.FindByClassnameWithin(ent, "player", w.origin, outer)) != null) {
			if (ent == owner || !Playing(ent) || (owner != null && !Enemy(owner, ent)) || !Mark(w.hits, ent))
				continue;
			local away = ent.GetOrigin() - w.origin;
			local scale = 1.0 - 0.5 * away.Length() / ShockRadius;
			Push(ent, Flat(away) * (ShockPush * scale) + Vector(0, 0, ShockLift));
			ent.TakeDamage(ShockDamage, HyperDmg.BLAST, owner);
		}
		if (w.ring >= ShockRings)
			Shocks.remove(i);
	}
}

function HyperDM::Blast(origin) {
	local boom = SpawnEntityFromTable("env_sprite", { origin = origin, model = BlastSprite, rendermode = 5, renderamt = 255,
	                                                  rendercolor = "255 255 255", scale = BlastScale, framerate = 15, spawnflags = 3 });
	EntFireByHandle(boom, "Kill", "", BlastLife, null, null);
}

function HyperDM::ShowHud(p, s, now) {
	if (Hud == null || !Hud.IsValid() || IsPlayerABot(p))
		return;
	local filled = (s.stamina / StaminaMax * HudCells).tointeger();
	local text = "[";
	for (local i = 0; i < HudCells; i++)
		text += i < filled ? "|" : ".";
	text += "]";
	if (s.stacks > 0)
		text += "  x" + s.stacks;
	local hyper = Hyper(s, now);
	if (hyper)
		text += format("  HYPER %.1f", s.hyperUntil - now);
	if (now < s.reelUntil)
		text += "  REELING";
	Hud.KeyValueFromString("message", text);
	Hud.KeyValueFromString("color", hyper ? HudHyperColor : HudColor);
	Hud.AcceptInput("Display", "", p, p);
}
