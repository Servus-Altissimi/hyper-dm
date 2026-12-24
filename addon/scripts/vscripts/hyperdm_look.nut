::HyperLook <- {
	Id = "look",
	Grade = "hyperdm_lume",
	Weight = 1.0,
	Bloom = 0.6,
	ExposureMin = 0.8,
	ExposureMax = 1.1,
	FadeTime = 1.0,

	// Darker edges for everyone. The pack has its own version of this, which also sharpens.
	Shader = "hyperdm/screen2/picture",

	// The published maps hold light shafts that looked bad. Taking them out here saves everyone a new download.
	Shaft = "models/hyperdm/sunshaft.mdl",

	Base = null,
	Post = null,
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

// A client keeps its picture between maps and starts none while it has one, but it does take the second when told to switch.
function HyperLook::Treat() {
	Post = SpawnEntityFromTable("env_screenoverlay", { targetname = "hyperdm_post", OverlayName1 = Shader, OverlayTime1 = -1.0, OverlayName2 = Shader, OverlayTime2 = -1.0 });
	EntFireByHandle(Post, "StartOverlays", "", 0.1, null, null);
	EntFireByHandle(Post, "SwitchOverlay", "2", 0.2, null, null);
}

function HyperLook::Clear() {
	local shaft = null;
	while ((shaft = Entities.FindByModel(shaft, Shaft)) != null)
		shaft.Kill();
}

function HyperLook::Tick(now) {
	if (Post == null || !Post.IsValid()) {
		Treat();
		Clear();
	}
	if (Base == null || !Base.IsValid() || Tonemap == null || !Tonemap.IsValid())
		Apply();
}

::HyperDM.Register(HyperLook);
