::HyperSkins <- {
	Id = "skins",
	Path = "models/",
	Names = { [HyperTeam.COMBINE] = [ "miku", "hecu" ], [HyperTeam.REBELS] = [ "teto", "gordon" ] },
	Share = 0.01,

	Worn = {}
}

function HyperSkins::All() {
	local all = clone Names[HyperTeam.COMBINE];
	all.extend(Names[HyperTeam.REBELS]);
	return all;
}

function HyperSkins::Precache() {
	foreach (name in All()) {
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
	local ours = All();
	local stock = pool.filter(@(i, name) ours.find(name) == null);
	if (RandomFloat(0.0, 1.0) >= Share)
		return stock[RandomInt(0, stock.len() - 1)];
	return pool[RandomInt(0, pool.len() - stock.len() - 1)];
}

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
