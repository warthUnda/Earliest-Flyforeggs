--!strict
--!native
--!optimize 2

-- Tables --
const GlideTuningConfig = table.freeze({
	StallSpeed = 25,
	BoosterRampSeconds = 1,
	PitchAcceleration = 160,
	Drag = 0.0009,
	DiveDragRelief = 1,
	MaxSink = 85,
	MinSink = 6,
	BaseFov = 70,
	FovGain = 35,
	FovSpeedScale = 180,
	MaxStep = 1 / 120,
	MaxFrame = 0.25,
	FovRate = 5,
	MaxPitch = math.rad(55),
	MaxBank = math.rad(35),
	MaxVisualBank = math.rad(60),
	RollGain = 8,
	HeadingGain = 8,
	MinTurnAuthority = 0.5,
	CameraBankPerTurn = 0.25,
	CameraBankRate = 10,
	LandingGrace = 0.2,
	SpringBonusStartSpeed = 100,
	SpringBonusFullSpeed = 500,
	SpringMaxHeightBonus = 0.35,
})

return GlideTuningConfig
