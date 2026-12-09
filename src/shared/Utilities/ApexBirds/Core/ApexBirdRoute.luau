--!strict
--!native
--!optimize 2

-- Configs --
export type Route = {
	points: { Vector3 },
	distances: { number },
	length: number,
	speed: number,
}

-- Tables --
const ApexBirdRoute = {}

-- Functions --
-- ============================================================================
-- 1. CLOSED POLYLINE ROUTE EVALUATION
-- ============================================================================

--[=[
	Builds a pre-measured looping flight route from authored waypoints and speed.
	@param Points { Vector3 } -- Ordered closed-loop waypoints.
	@param Speed number -- Constant travel speed in studs per second.
	@return Route -- Pre-indexed cumulative arc-length route.
]=]
function ApexBirdRoute.new(Points: { Vector3 }, Speed: number): Route
	assert(#Points >= 4 and Speed > 0, "Apex route requires authored points and positive speed")
	const PointCount = #Points
	const Distances = table.create(PointCount + 1, 0) :: { number }
	local TotalLength = 0
	for Index = 1, PointCount do
		const NextPoint = Points[Index % PointCount + 1]
		const SpanLength = (NextPoint - Points[Index]).Magnitude
		assert(SpanLength > 0.001, "Apex route contains a repeated point")
		TotalLength += SpanLength
		Distances[Index + 1] = TotalLength
	end
	return {
		points = Points,
		distances = Distances,
		length = TotalLength,
		speed = Speed,
	}
end

--[=[
	Samples the world position along a looping route at `Elapsed` seconds.
	@param TargetRoute Route -- Pre-indexed route.
	@param Elapsed number -- Elapsed seconds since route epoch.
	@return Vector3 -- Interpolated position on the polyline.
]=]
function ApexBirdRoute.position(TargetRoute: Route, Elapsed: number): Vector3
	const Distance = (Elapsed * TargetRoute.speed) % TargetRoute.length
	const PointCount = #TargetRoute.points
	local Low = 1
	local High = PointCount
	while Low < High do
		const Middle = math.ceil((Low + High) / 2)
		if TargetRoute.distances[Middle] > Distance then
			High = Middle - 1
		else
			Low = Middle
		end
	end
	const Span = TargetRoute.distances[Low + 1] - TargetRoute.distances[Low]
	const Alpha = (Distance - TargetRoute.distances[Low]) / Span
	return TargetRoute.points[Low]:Lerp(TargetRoute.points[Low % PointCount + 1], Alpha)
end

--[=[
	Samples the banked world CFrame along a looping route at `Elapsed` seconds.
	@param TargetRoute Route -- Pre-indexed route.
	@param Elapsed number -- Elapsed seconds since route epoch.
	@return CFrame -- Oriented and turn-banked world CFrame.
]=]
function ApexBirdRoute.frame(TargetRoute: Route, Elapsed: number): CFrame
	const Point = ApexBirdRoute.position(TargetRoute, Elapsed)
	const Before = ApexBirdRoute.position(TargetRoute, Elapsed - 0.75)
	const After = ApexBirdRoute.position(TargetRoute, Elapsed + 0.75)
	const LookFrame = CFrame.lookAt(Point, Point + After - Before)
	const Incoming = (Point - Before).Unit
	const Outgoing = (After - Point).Unit
	const BankAngle = math.clamp(Incoming:Cross(Outgoing).Y * 1.6, -0.22, 0.22)
	return LookFrame * CFrame.Angles(0, 0, BankAngle)
end

return table.freeze(ApexBirdRoute)
