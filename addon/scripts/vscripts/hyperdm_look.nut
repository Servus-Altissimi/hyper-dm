::HyperLook <- {
	Id = "look",
	Grade = "hyperdm_clarity",
	Weight = 1.0,
	Bloom = 1.4,
	ExposureMin = 0.6,
	ExposureMax = 2.2,
	FadeTime = 1.0,

	Base = null,
	Overlay = null,
	Tonemap = null
}

function HyperLook::Correction(name, weight) {
	local cc = SpawnEntityFromTable("color_correction", { filename = "materials/correction/" + name + ".raw", minfalloff = -1, maxfalloff = -1,
	                                                       maxweight = weight, fadeInDuration = FadeTime, fadeOutDuration = FadeTime,
	                                                       StartDisabled = 0 });
	cc.AcceptInput("Enable", "", null, null);
	return cc;
}

function HyperLook::Apply() {
	if (Base == null || !Base.IsValid())
		Base = Correction(Grade, Weight);
	if (Tonemap == null || !Tonemap.IsValid()) {
		Tonemap = SpawnEntityFromTable("env_tonemap_controller", { targetname = "hyperdm_tonemap" });
		Tonemap.AcceptInput("SetBloomScale", Bloom.tostring(), null, null);
		Tonemap.AcceptInput("SetAutoExposureMin", ExposureMin.tostring(), null, null);
		Tonemap.AcceptInput("SetAutoExposureMax", ExposureMax.tostring(), null, null);
	}
}

function HyperLook::Event(name) {
	if (Overlay != null && Overlay.IsValid()) {
		Overlay.AcceptInput("Disable", "", null, null);
		EntFireByHandle(Overlay, "Kill", "", FadeTime + 0.1, null, null);
	}
	Overlay = name == null ? null : Correction(name, 1.0);
}

function HyperLook::Tick(now) {
	if (Base == null || !Base.IsValid() || Tonemap == null || !Tonemap.IsValid())
		Apply();
}

::HyperDM.Register(HyperLook);
