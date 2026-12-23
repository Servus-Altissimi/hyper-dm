// Hatsune Miku for the Combine and Kasane Teto for the rebels, for everyone who has not picked a model with !model. The models come from tools/skins.py.
::HyperSkins <- {
	Id = "skins",
	Path = "models/",
	Names = { [HyperTeam.COMBINE] = "miku", [HyperTeam.REBELS] = "teto" }
}

function HyperSkins::Precache() {
	foreach (name in Names) {
		PrecacheModel(Path + name + ".mdl");
		if (::HyperCorpse.Models.find(name) == null)
			::HyperCorpse.Models.append(name);
		if (::HyperClarity.Shapes.find(name) == null)
			::HyperClarity.Shapes.append(name);
		PrecacheModel(::HyperCorpse.Path + name + ".mdl");
		PrecacheModel(::HyperClarity.OutlinePath + name + ".mdl");
	}
}

function HyperSkins::Has(name) {
	return name == Names[HyperTeam.COMBINE] || name == Names[HyperTeam.REBELS];
}

function HyperSkins::Model(p) {
	local id = p.entindex();
	if (id in ::HyperChat.Model && ::HyperChat.ModelsFor(p).find(::HyperChat.Model[id]) != null)
		return ::HyperChat.ModelPath(::HyperChat.Model[id]);
	if (p.GetTeam() in Names)
		return Path + Names[p.GetTeam()] + ".mdl";
	return Path + (id % 2 == 0 ? Names[HyperTeam.COMBINE] : Names[HyperTeam.REBELS]) + ".mdl";
}

function HyperSkins::Dress(p) {
	local model = Model(p);
	if (p.GetModelName().tolower() != model)
		p.SetModel(model);
}

// The game puts its own model back a moment after a spawn and on a change of team, so everyone is looked at every tick.
function HyperSkins::Tick(now) {
	foreach (p in ::HyperDM.Players())
		if (::HyperDM.Playing(p))
			Dress(p);
}

function HyperSkins::OnGameEvent_player_spawn(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && ::HyperDM.Playing(p))
		Dress(p);
}

::HyperDM.Register(HyperSkins);
