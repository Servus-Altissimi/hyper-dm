// Hatsune Miku among the Combine and Kasane Teto among the rebels. Whoever has not picked a model with !model gets one by chance. The skins come from tools/skins.py.
::HyperSkins <- {
	Id = "skins",
	Path = "models/",
	Names = { [HyperTeam.COMBINE] = "miku", [HyperTeam.REBELS] = "teto" },
	// How often chance brings one of the two; the stock models share the rest.
	Share = 0.25,

	Worn = {}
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

function HyperSkins::Draw(p) {
	local pool = ::HyperChat.ModelsFor(p);
	local stock = pool.filter(@(i, name) name != ::HyperSkins.Names[HyperTeam.COMBINE] && name != ::HyperSkins.Names[HyperTeam.REBELS]);
	if (RandomFloat(0.0, 1.0) >= Share)
		return stock[RandomInt(0, stock.len() - 1)];
	return pool[RandomInt(0, pool.len() - stock.len() - 1)];
}

// The model of a player lasts until they change sides.
function HyperSkins::Model(p) {
	local id = p.entindex();
	local pool = ::HyperChat.ModelsFor(p);
	if (id in ::HyperChat.Model && pool.find(::HyperChat.Model[id]) != null)
		return ::HyperChat.ModelPath(::HyperChat.Model[id]);
	if (!(id in Worn) || pool.find(Worn[id]) == null)
		Worn[id] <- Draw(p);
	return ::HyperChat.ModelPath(Worn[id]);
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

function HyperSkins::OnGameEvent_player_disconnect(params) {
	local p = ::HyperDM.FromUserid(params.userid);
	if (p != null && p.entindex() in Worn)
		delete Worn[p.entindex()];
}

::HyperDM.Register(HyperSkins);
