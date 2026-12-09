--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const MAX_CAST_DISTANCE = 1024
const SURFACE_CLEARANCE = 0.1
const PROBE_MARGIN = 8

-- Tables --
const CameraGround = {}

-- Local Functions --
const function FloorHeight(
	Position: Vector3,
	Focus: Vector3,
	BoomLength: number,
	Radius: number,
	Parameters: RaycastParams
): number?
	-- Start above the entire boom to recover cameras already submerged inside geometry.
	const Rise = math.min(MAX_CAST_DISTANCE, math.max(0, Focus.Y - Position.Y) + BoomLength + Radius + PROBE_MARGIN)
	const Origin = Position + Vector3.yAxis * Rise
	const Depth = math.min(MAX_CAST_DISTANCE, Rise + BoomLength + Radius + PROBE_MARGIN)
	const Hit = Workspace:Spherecast(Origin, Radius, -Vector3.yAxis * Depth, Parameters)
	if Hit and Hit.Normal.Y > 0 then
		return Origin.Y - Hit.Distance + SURFACE_CLEARANCE
	end
	return nil
end

-- Functions --
-- ============================================================================
-- 1. CAMERA FLOOR RESOLUTION
-- ============================================================================

--[=[
	Lifts a camera frame above collidable ground surfaces without folding the boom past the focus.
	@param Frame CFrame -- Candidate camera world CFrame.
	@param Focus Vector3 -- World-space camera subject focus point.
	@param Radius number -- Spherecast radius enclosing the camera near plane.
	@param Parameters RaycastParams -- Ground inclusion raycast parameters.
	@param FocusFallback boolean? -- Optional flag enabling map-edge fallback under the focus XZ.
	@return CFrame -- Ground-resolved camera CFrame.
]=]
function CameraGround.resolve(
	Frame: CFrame,
	Focus: Vector3,
	Radius: number,
	Parameters: RaycastParams,
	FocusFallback: boolean?
): CFrame
	const Position = Frame.Position
	const BoomLength = (Position - Focus).Magnitude
	local MinimumY = FloorHeight(Position, Focus, BoomLength, Radius, Parameters)
	if FocusFallback ~= false and not MinimumY and Position.Y < Focus.Y then
		-- Prevent low orbits just outside a platform edge from exposing its underside.
		MinimumY = FloorHeight(Vector3.new(Focus.X, Position.Y, Focus.Z), Focus, BoomLength, Radius, Parameters)
	end
	if not MinimumY or Position.Y >= MinimumY then
		return Frame
	end

	return Frame + Vector3.new(0, MinimumY - Position.Y, 0)
end

return CameraGround
