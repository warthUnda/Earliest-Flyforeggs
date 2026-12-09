--!strict
--!native
--!optimize 2

-- Configs --
export type GearAsset = {
	previewBounds: Rect?,
	preview: string,
	previewLocked: string,
}

-- Tables --
const GearItems: { [string]: GearAsset } = table.freeze({
	OldGlider = table.freeze({
		previewBounds = Rect.new(6, 77, 252, 178),
		preview = "rbxassetid://88271203960523",
		previewLocked = "rbxassetid://89208569516697",
	}),
	HighTechGlider = table.freeze({
		previewBounds = Rect.new(6, 81, 250, 172),
		preview = "rbxassetid://89234958096873",
		previewLocked = "rbxassetid://103394863253176",
	}),
	Wings = table.freeze({
		previewBounds = Rect.new(6, 40, 250, 218),
		preview = "rbxassetid://85087857501757",
		previewLocked = "rbxassetid://83620942743766",
	}),
	SailPlane = table.freeze({
		previewBounds = Rect.new(6, 58, 250, 192),
		preview = "rbxassetid://74190933232133",
		previewLocked = "rbxassetid://77805830817934",
	}),
	ProGlider = table.freeze({
		previewBounds = Rect.new(8, 84, 248, 172),
		preview = "rbxassetid://123423217354048",
		previewLocked = "rbxassetid://108277603800553",
	}),
	kite = table.freeze({
		previewBounds = Rect.new(34, 8, 222, 248),
		preview = "rbxassetid://81216639342659",
		previewLocked = "rbxassetid://79084453341339",
	}),
	Balloon = table.freeze({
		previewBounds = Rect.new(66, 8, 190, 248),
		preview = "rbxassetid://71248303032308",
		previewLocked = "rbxassetid://118444656358010",
	}),
	Umbrella = table.freeze({
		previewBounds = Rect.new(8, 24, 248, 232),
		preview = "rbxassetid://110477206474141",
		previewLocked = "rbxassetid://115920012685610",
	}),
	Parachute = table.freeze({
		previewBounds = Rect.new(26, 5, 230, 250),
		preview = "rbxassetid://139043867035962",
		previewLocked = "rbxassetid://111998198710622",
	}),
	HotAirBalloon = table.freeze({
		previewBounds = Rect.new(12, 5, 244, 250),
		preview = "rbxassetid://115152747844663",
		previewLocked = "rbxassetid://120398101144403",
	}),
	Zeppelin = table.freeze({
		previewBounds = Rect.new(6, 29, 250, 226),
		preview = "rbxassetid://132437615894380",
		previewLocked = "rbxassetid://118415462593051",
	}),
	CeilingFan = table.freeze({
		previewBounds = Rect.new(6, 65, 250, 188),
		preview = "rbxassetid://140087643022508",
		previewLocked = "rbxassetid://122660510758182",
	}),
	Paratrike = table.freeze({
		previewBounds = Rect.new(6, 28, 250, 226),
		preview = "rbxassetid://72242014720461",
		previewLocked = "rbxassetid://139733537288513",
	}),
	AlienPropulsor = table.freeze({
		preview = "rbxassetid://98819731804488",
		previewLocked = "rbxassetid://126350153776250",
	}),
	ClockworkJetpack = table.freeze({
		preview = "rbxassetid://109545600942738",
		previewLocked = "rbxassetid://106300379931461",
	}),
	Model = table.freeze({
		preview = "rbxassetid://136883120402323",
		previewLocked = "rbxassetid://136542260630843",
	}),
	ToyRocket = table.freeze({
		preview = "rbxassetid://102254862285812",
		previewLocked = "rbxassetid://103329540631350",
	}),
	WaterJetpack = table.freeze({
		preview = "rbxassetid://78758924915663",
		previewLocked = "rbxassetid://85729980829883",
	}),
	NuclearJetpack = table.freeze({
		preview = "rbxassetid://108554539703257",
		previewLocked = "rbxassetid://124583607574346",
	}),
	Jetpack = table.freeze({
		preview = "rbxassetid://89393006755903",
		previewLocked = "rbxassetid://114223201207093",
	}),
	ExtinguisherJetpack = table.freeze({
		preview = "rbxassetid://91152701884622",
		previewLocked = "rbxassetid://78879496807719",
	}),
	Missile = table.freeze({
		preview = "rbxassetid://102979200999111",
		previewLocked = "rbxassetid://73375163926857",
	}),
	Firework = table.freeze({
		preview = "rbxassetid://133822921567596",
		previewLocked = "rbxassetid://126863619730279",
	}),
	SpaceshipBooster = table.freeze({
		preview = "rbxassetid://82430612572584",
		previewLocked = "rbxassetid://121020754032324",
	}),
	["Oxygen Tank (VEX)"] = table.freeze({
		preview = "rbxassetid://87796365952738",
		previewLocked = "rbxassetid://101518170813713",
	}),
})

const RusticGearAssets = table.freeze({
	GuidanceArrow = "rbxassetid://134107764734994",
	PenLock = table.freeze({
		Locked = "rbxassetid://120484133527290",
		Unlocked = "rbxassetid://115127513213626",
	}),
	IndexTrails = table.freeze({
		"rbxassetid://136154666383944",
		"rbxassetid://92592215764243",
		"rbxassetid://115349046438329",
		"rbxassetid://76710320252739",
	}),
	InstantGrowthPrompt = "rbxassetid://86410539284281",
	FusionWindow = "rbxassetid://119710005140115",
	FusionSlot = "rbxassetid://80972559351103",
	FusionMysteryEgg = "rbxassetid://109071677077737",
	SpeedLines = table.freeze({
		"rbxassetid://79062378055348",
		"rbxassetid://85690819773625",
		"rbxassetid://102475097742409",
	}),
	GearItems = GearItems,
	BuyGearTitle = "rbxassetid://96158419712105",
	RunPanel = "rbxassetid://100568828094672",
	RunBarSpeed = "rbxassetid://110426171744650",
	RunBarAltitude = "rbxassetid://102501829256899",
	RunBarDuration = "rbxassetid://135701849703583",
	RunBarDistance = "rbxassetid://96587354634270",
	StatBarEmpty = "rbxassetid://100368460863837",
	StatBarFull = "rbxassetid://72918199636305",
	FuelGauges = table.freeze({
		Rustic = table.freeze({ Dial = "rbxassetid://118797725447377", Needle = "rbxassetid://72762184706048" }),
		Modern = table.freeze({ Dial = "rbxassetid://94061154063099", Needle = "rbxassetid://88683444621518" }),
		Futuristic = table.freeze({ Dial = "rbxassetid://115930062498265", Needle = "rbxassetid://85116918513382" }),
	}),
	GrowAll = "rbxassetid://93992314180258",
	UnequipAction = "rbxassetid://99543989739971",
	PawIcon = "rbxassetid://82540111624417",
	BookIcon = "rbxassetid://95493234923528",
	BoosterIcon = "rbxassetid://122541718943601",
	CartIcon = "rbxassetid://133420214472974",
	SidebarButton = "rbxassetid://116256841386932",
	SidebarButtonHover = "rbxassetid://83966240216674",
	SidebarButtonPressed = "rbxassetid://72850572073602",
	EggIcon = "rbxassetid://98076712920326",
	Cash = "rbxassetid://110727126648046",
	FinishFlag = "rbxassetid://113087559927079",
	Clover = "rbxassetid://132077968976025",
	OverviewPanel = "rbxassetid://94179985755687",
	OverviewTitle = "rbxassetid://138224231553587",
	Gear = "rbxassetid://101358092359351",
	Shop = "rbxassetid://137382122756956",
	Settings = "rbxassetid://100120527937573",
	SettingsButton = "rbxassetid://75089366873124",
	SettingsButtonHover = "rbxassetid://90910781884355",
	SettingsButtonPressed = "rbxassetid://125067488090352",
	Daily = "rbxassetid://116217393495050",
	DailyLocked = table.freeze({
		Card = "rbxassetid://131651398018172",
		Clover = "rbxassetid://103330794668196",
		Cash = "rbxassetid://121588433149476",
		EggIcon = "rbxassetid://105255005691308",
	}),
	Code = "rbxassetid://91474593339906",
	Notice = "rbxassetid://111010676090988",
	Confirm = "rbxassetid://135096283339917",
	Index = "rbxassetid://129716018674610",
	Close = "rbxassetid://134252807113242",
	CloseHover = "rbxassetid://134252807113242",
	ClosePressed = "rbxassetid://100643260106819",
	Gliders = "rbxassetid://108594098212546",
	GlidersHover = "rbxassetid://139545440838113",
	GlidersPressed = "rbxassetid://111137561605140",
	Boosters = "rbxassetid://99135995885315",
	BoostersHover = "rbxassetid://126998158651803",
	BoostersPressed = "rbxassetid://123033649751183",
	Action = "rbxassetid://106679967851118",
	ActionHover = "rbxassetid://125494037445504",
	ActionPressed = "rbxassetid://97320345612184",
	OK = "rbxassetid://98850105664613",
	OKHover = "rbxassetid://100582892754061",
	OKPressed = "rbxassetid://134609392421765",
	YES = "rbxassetid://139524334336811",
	YESHover = "rbxassetid://76055228472354",
	YESPressed = "rbxassetid://138580300181912",
	NO = "rbxassetid://99158692722293",
	NOHover = "rbxassetid://109228471201081",
	NOPressed = "rbxassetid://87358237881567",
	Cards = table.freeze({
		Common = "rbxassetid://88517660059842",
		Rare = "rbxassetid://79617968217966",
		Epic = "rbxassetid://78952758713237",
		Legendary = "rbxassetid://108783042132803",
		Mythic = "rbxassetid://97308661220501",
		Divine = "rbxassetid://114229898246534",
	}),
	States = table.freeze({
		Common = table.freeze({ Hover = "rbxassetid://129772279952417", Pressed = "rbxassetid://103228713637749" }),
		Rare = table.freeze({ Hover = "rbxassetid://104226563201691", Pressed = "rbxassetid://80051369403626" }),
		Epic = table.freeze({ Hover = "rbxassetid://85636100435439", Pressed = "rbxassetid://110886000825871" }),
		Legendary = table.freeze({ Hover = "rbxassetid://120492284654543", Pressed = "rbxassetid://110488950958798" }),
		Mythic = table.freeze({ Hover = "rbxassetid://89854390377417", Pressed = "rbxassetid://132693001806796" }),
		Divine = table.freeze({ Hover = "rbxassetid://92596230215960", Pressed = "rbxassetid://86281806934891" }),
	}),
	Zones = table.freeze({
		"rbxassetid://115818783911308",
		"rbxassetid://102630916691745",
		"rbxassetid://70680917950118",
		"rbxassetid://111621757126119",
	}),
})

return RusticGearAssets
