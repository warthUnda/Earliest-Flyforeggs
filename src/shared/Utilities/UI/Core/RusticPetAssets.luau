--!strict
--!native
--!optimize 2

-- Configs --
export type PetAsset = {
	preview: string,
	previewLocked: string,
}

-- Tables --
const RusticPetAssets: { [string]: PetAsset } = table.freeze({
	Bat = table.freeze({
		preview = "rbxassetid://114277451979468",
		previewLocked = "rbxassetid://109796214003513",
	}),
	Bumblebee = table.freeze({
		preview = "rbxassetid://131173388586303",
		previewLocked = "rbxassetid://88707447281330",
	}),
	UglyDuckling = table.freeze({
		preview = "rbxassetid://105365301273923",
		previewLocked = "rbxassetid://97681862248240",
	}),
	BaldEagle = table.freeze({
		preview = "rbxassetid://105058821213587",
		previewLocked = "rbxassetid://109562319154674",
	}),
	Duck = table.freeze({
		preview = "rbxassetid://124688318091894",
		previewLocked = "rbxassetid://97507719228209",
	}),
	Raven = table.freeze({
		preview = "rbxassetid://78650641442594",
		previewLocked = "rbxassetid://104251038777605",
	}),
	Cherryblossombird = table.freeze({
		preview = "rbxassetid://123818906119714",
		previewLocked = "rbxassetid://95098061166002",
	}),
	Toucan = table.freeze({
		preview = "rbxassetid://98992041746683",
		previewLocked = "rbxassetid://106740711511320",
	}),
	Macaw = table.freeze({
		preview = "rbxassetid://109591861234933",
		previewLocked = "rbxassetid://105336537534723",
	}),
	Rooster = table.freeze({
		preview = "rbxassetid://101363145086797",
		previewLocked = "rbxassetid://74396296568706",
	}),
	Moth = table.freeze({
		preview = "rbxassetid://139836790977769",
		previewLocked = "rbxassetid://118268124245305",
	}),
	Beetle = table.freeze({
		preview = "rbxassetid://129637286348482",
		previewLocked = "rbxassetid://133061927759459",
	}),
	DullBird = table.freeze({
		preview = "rbxassetid://103732588893656",
		previewLocked = "rbxassetid://135173126672964",
	}),
	MountainDullBird = table.freeze({
		preview = "rbxassetid://81518389300619",
		previewLocked = "rbxassetid://105761036598625",
	}),
	Crane = table.freeze({
		preview = "rbxassetid://101483555077655",
		previewLocked = "rbxassetid://111905608469117",
	}),
	VenoBee = table.freeze({
		preview = "rbxassetid://120954432393835",
		previewLocked = "rbxassetid://106432092115054",
	}),
	Crow = table.freeze({
		preview = "rbxassetid://116474842487619",
		previewLocked = "rbxassetid://119179209864962",
	}),
	FatChirp = table.freeze({
		preview = "rbxassetid://106882813270581",
		previewLocked = "rbxassetid://117186039781858",
	}),
	Wasp = table.freeze({
		preview = "rbxassetid://73025544242427",
		previewLocked = "rbxassetid://94407643936905",
	}),
	MonkeyBat = table.freeze({
		preview = "rbxassetid://111150998308906",
		previewLocked = "rbxassetid://137903108252324",
	}),
	Ostrich = table.freeze({
		preview = "rbxassetid://75629731294932",
		previewLocked = "rbxassetid://80849219153788",
	}),
	Butterfly = table.freeze({
		preview = "rbxassetid://82893437496373",
		previewLocked = "rbxassetid://107076884995895",
	}),
	UnderVulture = table.freeze({
		preview = "rbxassetid://132660911340236",
		previewLocked = "rbxassetid://97602297814704",
	}),
	SnowyOwl = table.freeze({
		preview = "rbxassetid://84814946002768",
		previewLocked = "rbxassetid://86385596069118",
	}),
	Lovebird = table.freeze({
		preview = "rbxassetid://99402381350418",
		previewLocked = "rbxassetid://95667244062286",
	}),
	BlueEagle = table.freeze({
		preview = "rbxassetid://70649302425935",
		previewLocked = "rbxassetid://105185705525848",
	}),
	MoonOwl = table.freeze({
		preview = "rbxassetid://134248227439861",
		previewLocked = "rbxassetid://92911332378023",
	}),
	SunOwl = table.freeze({
		preview = "rbxassetid://96217699335116",
		previewLocked = "rbxassetid://91972428493184",
	}),
	BirdDemon = table.freeze({
		preview = "rbxassetid://121658602512382",
		previewLocked = "rbxassetid://75901166617452",
	}),
	DesertBat = table.freeze({
		preview = "rbxassetid://90076850396741",
		previewLocked = "rbxassetid://109796214003513",
	}),
	HighlandToucan = table.freeze({
		preview = "rbxassetid://106786038801642",
		previewLocked = "rbxassetid://106740711511320",
	}),
	OceanBumblebee = table.freeze({
		preview = "rbxassetid://104417053987478",
		previewLocked = "rbxassetid://88707447281330",
	}),
	IslandMacaw = table.freeze({
		preview = "rbxassetid://81257242214626",
		previewLocked = "rbxassetid://105336537534723",
	}),
	GlacierEagle = table.freeze({
		preview = "rbxassetid://88117509198273",
		previewLocked = "rbxassetid://109562319154674",
	}),
	CoralButterfly = table.freeze({
		preview = "rbxassetid://91826395942392",
		previewLocked = "rbxassetid://92971709758947",
	}),
	MarinerRaven = table.freeze({
		preview = "rbxassetid://138749134462258",
		previewLocked = "rbxassetid://104251038777605",
	}),
})

return RusticPetAssets
