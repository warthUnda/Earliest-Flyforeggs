--!strict
--!native
--!optimize 2

-- Tables --
const Prices = {
	sleds = table.freeze({
		BobSled = 208000000,
		HighTechBobsled = 74800000000,
		HighTechSleigh = 5600000000,
		OldSled = 1,
		OpenBackSled = 272000,
		Plank = 0,
		SantaSleigh = 1500000000000,
	}),
	gliders = table.freeze({
		Balloon = 1,
		CeilingFan = 74000000,
		HighTechGlider = 620000000,
		HotAirBalloon = 4100000000,
		OldGlider = 1,
		Parachute = 358700000,
		Paratrike = 7000000000,
		ProGlider = 3000000,
		SailPlane = 63300000000,
		Umbrella = 422500,
		Wings = 1600000000000,
		Zeppelin = 33400000000,
		kite = 0,
	}),
	boosters = table.freeze({
		AlienPropulsor = 988600000000,
		ClockworkJetpack = 7000000,
		ExtinguisherJetpack = 3300000,
		Firework = 274600000,
		Jetpack = 451000000,
		Missile = 20100000000,
		Model = 3500000000,
		NuclearJetpack = 37300000000,
		["Oxygen Tank (VEX)"] = 1,
		SpaceshipBooster = 602400000000,
		ToyRocket = 2200000000,
		WaterJetpack = 1,
	}),
	height = table.freeze({
		1725,
		11000,
		38000,
		108000,
		360000,
		3000000,
		20000000,
		76000000,
		200000000,
		446000000,
		1100000000,
		2900000000,
		7100000000,
		15800000000,
		24100000000,
		57600000000,
	}),
	length = table.freeze({
		1150,
		9750,
		69000,
		428000,
		14000000,
		76000000,
		372000000,
		1400000000,
		6000000000,
		15900000000,
		54500000000,
	}),
	dash = table.freeze({
		31000,
		2000000,
		232000000,
		3900000000,
		22500000000,
		185800000000,
	}),
	pen = table.freeze({
		10000000,
		57000000,
		169000000,
		1200000000,
		5700000000,
		16900000000,
		39500000000,
	}),
}

const EconomyConfig = table.freeze({
	Prices = table.freeze(Prices),
})

return EconomyConfig
