--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))

-- Configs --
const TAKEOFF_TARGET_FACTOR = 3.8
const GATE_DV_MIN = 3
const GATE_END_MARGIN = 10
const APEX_MARGIN = 0
const LENGTH_MAX_GAIN = 0.5

export type GateGeom = {
	height: number,
	vxApex: number,
	yGd: number,
	yG0: number,
	yG1: number,
	yG2: number,
	yG3: number,
	trim: number,
	entryCap: number?,
}

export type ZoneWindow = {
	lo: number?,
	hi: number?,
}

export type SolvedTakeoffPlan = {
	takeoffTarget: number,
	geom: GateGeom,
	lengthScale: number,
	zones: { ZoneWindow },
	keNeed: { number },
	latchFinish: number?,
	lipTipY: number?,
}

type BaselineEntry = { height: number, rise: number }
type LossSegment = { a: number, b: number }
type ReleaseAnchor = { height: number, F: number, trim: number, boost: number }

-- Tables --
const GateDvCap = { 20, 30, 60, 150, 250 }

const TakeoffBaseline = {
	{ height = 50.544, rise = 12.62 },
	{ height = 62.772, rise = 13.72 },
	{ height = 72.376, rise = 15.91 },
	{ height = 83.727, rise = 15.91 },
	{ height = 105.077, rise = 25.15 },
	{ height = 131.649, rise = 34.24 },
	{ height = 169.244, rise = 50.23 },
	{ height = 185.504, rise = 56.51 },
	{ height = 217.011, rise = 70.58 },
	{ height = 233.142, rise = 78.45 },
	{ height = 270.838, rise = 97.69 },
	{ height = 290.374, rise = 104.58 },
	{ height = 326.443, rise = 121.78 },
	{ height = 346.420, rise = 129.68 },
	{ height = 353.442, rise = 131.08 },
	{ height = 372.715, rise = 143.93 },
	{ height = 391.989, rise = 151.27 },
} :: { BaselineEntry }

const GateLossSegments = {
	{ a = 27774.0, b = -133.3322 },
	{ a = 169.5, b = 0.0195 },
	{ a = 191.6, b = 0.0124 },
	{ a = 733.0, b = 0.0395 },
	{ a = 2841.6, b = 0.1534 },
} :: { LossSegment }

const GateGeometries = {
	{ height = 50.544, vxApex = 102.4, yGd = 53.7, yG0 = 53.7, yG1 = 5.4, yG2 = 5.8, yG3 = 7.2, trim = 11.0, entryCap = 120 },
	{ height = 62.772, vxApex = 94.3, yGd = 65.6, yG0 = 65.6, yG1 = 5.7, yG2 = 6.3, yG3 = 8.6, trim = 6.0 },
	{ height = 72.376, vxApex = 88.8, yGd = 75.3, yG0 = 75.3, yG1 = 5.6, yG2 = 6.3, yG3 = 9.7, trim = 11.3 },
	{ height = 83.727, vxApex = 93.9, yGd = 86.7, yG0 = 86.7, yG1 = 5.5, yG2 = 6.6, yG3 = 10.8, trim = 8.7 },
	{ height = 105.077, vxApex = 113.1, yGd = 107.3, yG0 = 66.6, yG1 = 5.8, yG2 = 6.8, yG3 = 11.9, trim = -0.9 },
	{ height = 131.649, vxApex = 130.3, yGd = 133.9, yG0 = 49.6, yG1 = 6.1, yG2 = 7.5, yG3 = 14.1, trim = -1.2 },
	{ height = 169.244, vxApex = 159.6, yGd = 170.7, yG0 = 30.8, yG1 = 6.5, yG2 = 8.1, yG3 = 17.0, trim = -2.6 },
	{ height = 185.504, vxApex = 169.0, yGd = 186.9, yG0 = 27.4, yG1 = 6.5, yG2 = 8.3, yG3 = 17.3, trim = -3.5 },
	{ height = 217.011, vxApex = 187.7, yGd = 218.2, yG0 = 20.4, yG1 = 6.7, yG2 = 9.0, yG3 = 19.6, trim = -8.3 },
	{ height = 233.142, vxApex = 197.5, yGd = 235.7, yG0 = 17.9, yG1 = 7.4, yG2 = 9.8, yG3 = 20.9, trim = -7.7 },
	{ height = 270.838, vxApex = 231.4, yGd = 273.6, yG0 = 13.4, yG1 = 7.9, yG2 = 10.7, yG3 = 23.8, trim = -17.4 },
	{ height = 290.374, vxApex = 240.7, yGd = 292.8, yG0 = 11.8, yG1 = 7.6, yG2 = 10.9, yG3 = 24.6, trim = -30.6 },
	{ height = 326.443, vxApex = 259.7, yGd = 328.8, yG0 = 10.1, yG1 = 7.8, yG2 = 10.8, yG3 = 26.5, trim = -36.3 },
	{ height = 346.420, vxApex = 259.5, yGd = 348.8, yG0 = 9.3, yG1 = 7.8, yG2 = 11.2, yG3 = 28.4, trim = -25.7 },
	{ height = 353.442, vxApex = 270.1, yGd = 355.9, yG0 = 8.9, yG1 = 7.7, yG2 = 11.4, yG3 = 29.1, trim = -41.6 },
	{ height = 372.715, vxApex = 278.8, yGd = 375.1, yG0 = 8.6, yG1 = 7.7, yG2 = 11.2, yG3 = 29.9, trim = -48.3 },
	{ height = 391.989, vxApex = 284.6, yGd = 394.4, yG0 = 8.2, yG1 = 7.7, yG2 = 11.5, yG3 = 30.7, trim = -43.7 },
} :: { GateGeom }

const ReleaseAnchors = {
	{ height = 50.544, F = 110.5, trim = 1.47, boost = 1.732 },
	{ height = 62.772, F = 100.9, trim = 1.45, boost = 1.969 },
	{ height = 72.376, F = 95.0, trim = 1.64, boost = 1.972 },
	{ height = 83.727, F = 99.8, trim = 1.50, boost = 2.098 },
	{ height = 105.077, F = 121.0, trim = 1.55, boost = 1.749 },
	{ height = 233.142, F = 214.5, trim = 1.22, boost = 1.414 },
	{ height = 391.989, F = 299.3, trim = 1.07, boost = 1.225 },
} :: { ReleaseAnchor }

const RideCalibrationHelper = {
	GATE_DV_MIN = GATE_DV_MIN,
	GATE_DV_CAP = GateDvCap,
	GATE_END_MARGIN = GATE_END_MARGIN,
	LENGTH_MAX_GAIN = LENGTH_MAX_GAIN,
}

-- Functions --
-- ============================================================================
-- 1. CALIBRATED TAKEOFF TARGETS, GATE GEOMETRY & BACKWARD LOSS SOLVER
-- ============================================================================

--[=[
	Returns the target apex rise above the lip tip for a given ramp height.
	@param Height number -- Measured ramp extents height in studs.
	@return number -- Target peak rise above lip in studs.
]=]
function RideCalibrationHelper.takeoffTargetForHeight(Height: number): number
	local BestEntry = TakeoffBaseline[1]
	local BestDiff = math.abs(Height - BestEntry.height)
	for Index = 2, #TakeoffBaseline do
		const Entry = TakeoffBaseline[Index]
		const Diff = math.abs(Height - Entry.height)
		if Diff < BestDiff then
			BestEntry = Entry
			BestDiff = Diff
		end
	end
	return BestEntry.rise * TAKEOFF_TARGET_FACTOR
end

--[=[
	Returns the nearest calibrated gate elevation record for a given ramp height.
	@param Height number -- Measured ramp extents height in studs.
	@return GateGeom -- Nearest calibrated gate geometry entry.
]=]
function RideCalibrationHelper.gateGeomFor(Height: number): GateGeom
	local BestGeom = GateGeometries[1]
	local BestDiff = math.abs(Height - BestGeom.height)
	for Index = 2, #GateGeometries do
		const Candidate = GateGeometries[Index]
		const Diff = math.abs(Height - Candidate.height)
		if Diff < BestDiff then
			BestGeom = Candidate
			BestDiff = Diff
		end
	end
	return BestGeom
end

--[=[
	Linearly interpolates the calibrated rung-0 forward release speed, trim, and distance boost scalar.
	@param Height number -- Measured ramp extents height in studs.
	@return (number, number, number) -- `(ForwardSpeed0, TrimFactor, DistanceBoostSqrt)`.
]=]
function RideCalibrationHelper.releaseGoalFor(Height: number): (number, number, number)
	const First = ReleaseAnchors[1]
	if Height <= First.height then
		return First.F, First.trim, First.boost
	end
	const Last = ReleaseAnchors[#ReleaseAnchors]
	if Height >= Last.height then
		return Last.F, Last.trim, Last.boost
	end
	for Index = 1, #ReleaseAnchors - 1 do
		const Left = ReleaseAnchors[Index]
		const Right = ReleaseAnchors[Index + 1]
		if Height <= Right.height then
			const Alpha = (Height - Left.height) / (Right.height - Left.height)
			return Left.F + (Right.F - Left.F) * Alpha,
				Left.trim + (Right.trim - Left.trim) * Alpha,
				Left.boost + (Right.boost - Left.boost) * Alpha
		end
	end
	return Last.F, Last.trim, Last.boost
end

--[=[
	Returns the calibrated distance-boost velocity multiplier for a live ramp model.
	@param RampModel Model -- Mega-ramp model.
	@return number -- Distance-boost speed multiplier.
]=]
function RideCalibrationHelper.boostFor(RampModel: Model): number
	const _, _, Boost = RideCalibrationHelper.releaseGoalFor(RideGeometryHelper.rampHeight(RampModel))
	return Boost
end

--[=[
	Solves the five pre-lip takeoff zone windows and backward-chained kinetic energy needs for a slide run.
	@param RampModel Model -- Mega-ramp model.
	@param SledPart BasePart -- Launching sled root part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param Height number -- Measured ramp height in studs.
	@param SpeedScale number -- Equipped sled speed scale multiplier.
	@param EnergyScale number -- `SpeedScale ^ 2`.
	@param TrimAdd number -- Optional Studio `TrimOverride` delta.
	@return SolvedTakeoffPlan -- Solved zone windows, kinetic energy goals, and lip bounds.
]=]
function RideCalibrationHelper.solveTakeoffPlan(
	RampModel: Model,
	SledPart: BasePart,
	RunDirection: Vector3,
	Height: number,
	SpeedScale: number,
	EnergyScale: number,
	TrimAdd: number
): SolvedTakeoffPlan
	const TakeoffTarget = RideCalibrationHelper.takeoffTargetForHeight(Height)
	const Geom = RideCalibrationHelper.gateGeomFor(Height)
	const LengthScale = 1 + LENGTH_MAX_GAIN * math.clamp(RideStoreHelper.lipRungOf(RampModel) / 11, 0, 1)
	const Gravity = Workspace.Gravity

	local Zones: { ZoneWindow } = {
		{ lo = nil, hi = nil },
		{ lo = nil, hi = nil },
		{ lo = nil, hi = nil },
		{ lo = nil, hi = nil },
		{ lo = nil, hi = nil },
	}
	const KeNeed = { 0, 0, 0, 0, 0 }
	const LipStart, LipFinish, LipTip = RideGeometryHelper.lipTakeoffFrame(RampModel, RunDirection)
	SledPart:SetAttribute("SlideCameraZoomEnd", LipFinish)

	if LipStart ~= nil and LipFinish ~= nil then
		const LipLength = LipFinish - LipStart
		const _, EdgePoint = RideGeometryHelper.startEdge(RampModel, SledPart)
		const EdgeDot = if EdgePoint then EdgePoint:Dot(RunDirection) else nil
		local DescentLo: number? = if EdgeDot then EdgeDot + 10 else nil
		const DescentHi = LipStart - 80
		if DescentLo ~= nil and DescentLo >= DescentHi then
			DescentLo = nil
		end

		Zones = {
			{ lo = DescentLo, hi = DescentHi },
			{ lo = DescentHi, hi = LipStart - 5 },
			{ lo = LipStart - 5, hi = LipStart + 0.25 * LipLength },
			{ lo = LipStart + 0.25 * LipLength, hi = LipStart + 0.5 * LipLength },
			{ lo = LipStart + 0.5 * LipLength, hi = nil },
		}

		const ApexGoalY = (LipTip or 0) + TakeoffTarget + APEX_MARGIN + Geom.trim + TrimAdd
		const GateHeights = { Geom.yGd, Geom.yG0, Geom.yG1, Geom.yG2, Geom.yG3 }
		const OutHeights = { GateHeights[2], GateHeights[3], GateHeights[4], GateHeights[5], ApexGoalY }

		const Forward0, TrimFactor, BoostScalar = RideCalibrationHelper.releaseGoalFor(Height)
		const HotForward = Forward0 * LengthScale * TrimFactor * BoostScalar
		local NextKinetic = 0.5 * HotForward * HotForward

		for ZoneIdx = 5, 1, -1 do
			const LossSeg = GateLossSegments[ZoneIdx]
			NextKinetic = (NextKinetic + LossSeg.a + Gravity * (OutHeights[ZoneIdx] - GateHeights[ZoneIdx]))
				/ math.max(1 - LossSeg.b, 0.05)
			KeNeed[ZoneIdx] = if SpeedScale > 1 then NextKinetic else NextKinetic * EnergyScale
		end
	end

	return {
		takeoffTarget = TakeoffTarget,
		geom = Geom,
		lengthScale = LengthScale,
		zones = Zones,
		keNeed = KeNeed,
		latchFinish = LipFinish,
		lipTipY = LipTip,
	}
end

return table.freeze(RideCalibrationHelper)
