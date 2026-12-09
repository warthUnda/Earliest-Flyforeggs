--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const RAMP_PARTS = { "base", "slope", "lip" }

export type JanitorLike = {
	Add: (self: any, Object: any, MethodName: any?, Index: any?) -> any,
	Remove: (self: any, Index: any) -> (),
	Destroy: (self: any) -> (),
}

export type RampRequestRecord = {
	finished: boolean,
	failures: number,
	start: BasePart,
	lip: BasePart,
	startPosition: Vector3,
	lipPosition: Vector3,
}

-- Local Functions --
const function CollectStationSurfaces(TargetPlayer: Player): ({ Instance }?, { number }?)
	const Spawn = TargetPlayer.RespawnLocation
	const Plate = if Spawn then Spawn.Parent else nil
	const Berth = if Plate then Plate.Name:match("^PlayerPlate([1-6])$") else nil
	if
		not Berth
		or not Plate
		or TargetPlayer:GetAttribute("PlayerDataReady") ~= true
		or TargetPlayer:GetAttribute("OnboardingRestoring") == true
		or Plate:GetAttribute("Morphing")
		or Plate:GetAttribute("LipMorphing")
	then
		return nil, nil
	end

	const Surfaces = {} :: { Instance }
	const Revisions = {} :: { number }
	for Index = 1, 6 do
		const Ramp = Workspace:FindFirstChild("MegaRamp" .. tostring(Index))
		const Generated = if Ramp then Ramp:FindFirstChild("Generated") else nil
		const Shape = if Generated then Generated:FindFirstChild("MegaRamp") else nil
		const IsOwned = tostring(Index) == Berth
		const StartPart = if Ramp then Ramp:FindFirstChild("StartPlatform") else nil
		if IsOwned and (not Shape or not StartPart or not StartPart:IsA("BasePart")) then
			return nil, nil
		end
		if Shape then
			for _, PartName: string in RAMP_PARTS do
				const SurfacePart = Shape:FindFirstChild(PartName)
				if SurfacePart and SurfacePart:IsA("BasePart") then
					table.insert(Surfaces, SurfacePart)
					const RevAttr = Shape:GetAttribute("RampGeometryRevision")
					table.insert(Revisions, if type(RevAttr) == "number" then RevAttr else 0)
				elseif IsOwned then
					return nil, nil
				end
			end
		end
	end
	return Surfaces, Revisions
end

const function HasSameSurfaces(TargetPlayer: Player, Surfaces: { Instance }, Revisions: { number }): boolean
	const Actual, Versions = CollectStationSurfaces(TargetPlayer)
	if not Actual or not Versions or #Actual ~= #Surfaces then
		return false
	end
	for Index, ExpectedPart: Instance in Surfaces do
		if Actual[Index] ~= ExpectedPart or Versions[Index] ~= Revisions[Index] then
			return false
		end
	end
	return true
end

const function FindLaunchGeometry(TargetPlayer: Player): (Instance?, Instance?, Instance?)
	const Spawn = TargetPlayer.RespawnLocation
	const Plate = if Spawn then Spawn.Parent else nil
	const Visited = TargetPlayer:GetAttribute("VisitingBerth")
	const Berth = if type(Visited) == "number" and Visited % 1 == 0 and Visited >= 1 and Visited <= 6
		then tostring(Visited)
		else if Plate then Plate.Name:match("^PlayerPlate([1-6])$") else nil
	const Ramp = if Berth then Workspace:FindFirstChild("MegaRamp" .. Berth) else nil
	const StartPart = if Ramp then Ramp:FindFirstChild("StartPlatform") else nil
	const Generated = if Ramp then Ramp:FindFirstChild("Generated") else nil
	const Geometry = if Generated then Generated:FindFirstChild("MegaRamp") else nil
	const LipPart = if Geometry then Geometry:FindFirstChild("lip", true) else nil
	return Ramp, StartPart, LipPart
end

-- Tables --
const FlightAssetsStationHelper = {}

-- Functions --
-- ============================================================================
-- 1. THREAD OWNERSHIP & STATION LAUNCH STREAMING
-- ============================================================================

--[=[
	Registers a coroutine thread on a Janitor so destruction cancels suspended work cleanly.
	@param Owner JanitorLike -- Owning Janitor scope.
	@param WorkerThread thread -- Spawned or deferred coroutine.
	@param Key any? -- Optional Janitor slot key.
]=]
function FlightAssetsStationHelper.OwnThread(Owner: JanitorLike, WorkerThread: thread, Key: any?)
	Owner:Add(function()
		if coroutine.status(WorkerThread) == "suspended" then
			task.cancel(WorkerThread)
		end
	end, true, Key)
end

--[=[
	Launches the asynchronous station ramp geometry preload loop.
	@param Lifetime JanitorLike -- Root warmup Janitor.
	@param TargetPlayer Player -- LocalPlayer reference.
	@param TargetPlayerGui PlayerGui -- PlayerGui attribute target.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
]=]
function FlightAssetsStationHelper.StartStationWarmup(
	Lifetime: JanitorLike,
	TargetPlayer: Player,
	TargetPlayerGui: PlayerGui,
	IsStopped: () -> boolean
)
	FlightAssetsStationHelper.OwnThread(
		Lifetime,
		task.defer(function()
			while not IsStopped() do
				const Surfaces, Revisions = CollectStationSurfaces(TargetPlayer)
				if not Surfaces or not Revisions then
					TargetPlayerGui:SetAttribute("StationWarmupStatus", "WaitingForGeometry")
					task.wait(0.1)
					continue
				end

				TargetPlayerGui:SetAttribute("StationWarmupStatus", "Loading")
				local Failures = 0
				const Ok = pcall(function()
					ContentProvider:PreloadAsync(Surfaces, function(_AssetId: string, Status: Enum.AssetFetchStatus)
						Failures += if Status == Enum.AssetFetchStatus.Success then 0 else 1
					end)
				end)
				if IsStopped() then
					return
				end

				TargetPlayerGui:SetAttribute("StationWarmupFailures", Failures + (if Ok then 0 else 1))
				if Ok and Failures == 0 and HasSameSurfaces(TargetPlayer, Surfaces, Revisions) then
					while not IsStopped() and HasSameSurfaces(TargetPlayer, Surfaces, Revisions) do
						const GearStatus = TargetPlayerGui:GetAttribute("FlightWarmupStatus")
						const ReadyToFinish = game:IsLoaded()
							and TargetPlayer:GetAttribute("UiAtStation") == true
							and TargetPlayerGui:GetAttribute("UiBootstrapReady") == true
							and (GearStatus == "Ready" or GearStatus == "Failed" or GearStatus == "TimedOut")
						if ReadyToFinish then
							break
						end
						task.wait(0.1)
					end
					RunService.RenderStepped:Wait()
					RunService.RenderStepped:Wait()
					if HasSameSurfaces(TargetPlayer, Surfaces, Revisions) then
						TargetPlayerGui:SetAttribute("StationWarmupSurfaces", #Surfaces)
						TargetPlayerGui:SetAttribute("StationWarmupStatus", "Ready")
						return
					end
				end

				TargetPlayerGui:SetAttribute("StationWarmupStatus", "Retrying")
				task.wait(2)
			end
		end),
		"StationWarmup"
	)
end

--[=[
	Requests streaming around the active station launch platform and ramp lip.
	@param Lifetime JanitorLike -- Root warmup Janitor.
	@param TargetPlayer Player -- LocalPlayer reference.
	@param TargetPlayerGui PlayerGui -- PlayerGui attribute target.
	@param RequestedRamps { [Instance]: RampRequestRecord } -- Weak-keyed ramp streaming cache.
	@param Retry boolean -- Whether to poll up to 2 seconds for ramp parts to appear.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
]=]
function FlightAssetsStationHelper.RequestLaunchArea(
	Lifetime: JanitorLike,
	TargetPlayer: Player,
	TargetPlayerGui: PlayerGui,
	RequestedRamps: { [Instance]: RampRequestRecord },
	Retry: boolean,
	IsStopped: () -> boolean
)
	local Ramp, StartInst, LipInst = FindLaunchGeometry(TargetPlayer)
	const Deadline = os.clock() + (if Retry then 2 else 0)
	while Retry and (not StartInst or not LipInst) and os.clock() < Deadline do
		task.wait(0.1)
		Ramp, StartInst, LipInst = FindLaunchGeometry(TargetPlayer)
	end
	if not Ramp or not StartInst or not StartInst:IsA("BasePart") or not LipInst or not LipInst:IsA("BasePart") then
		TargetPlayerGui:SetAttribute("FlightLaunchRequestStatus", "GeometryUnavailable")
		return
	end

	const StartPart = StartInst :: BasePart
	const LipPart = LipInst :: BasePart
	local Request = RequestedRamps[Ramp]
	const NeedsRefresh = not Request
		or Request.start ~= StartPart
		or Request.lip ~= LipPart
		or Request.startPosition ~= StartPart.Position
		or Request.lipPosition ~= LipPart.Position
		or (Request.finished and Request.failures > 0)

	if NeedsRefresh then
		const NextRequest: RampRequestRecord = {
			finished = false,
			failures = 0,
			start = StartPart,
			lip = LipPart,
			startPosition = StartPart.Position,
			lipPosition = LipPart.Position,
		}
		Request = NextRequest
		RequestedRamps[Ramp] = NextRequest
		const Positions = { StartPart.Position, LipPart.Position }
		const TargetRamp = Ramp

		FlightAssetsStationHelper.OwnThread(
			Lifetime,
			task.defer(function()
				TargetPlayerGui:SetAttribute("FlightLaunchRequestStatus", "Requesting")
				TargetPlayerGui:SetAttribute("FlightLaunchRequestRamp", TargetRamp:GetFullName())
				const BeganAt = os.clock()
				local Failures = 0
				for _, Position: Vector3 in Positions do
					const Ok = pcall(TargetPlayer.RequestStreamAroundAsync, TargetPlayer, Position, 2)
					if IsStopped() or RequestedRamps[TargetRamp] ~= NextRequest then
						return
					end
					Failures += if Ok then 0 else 1
					const PreviousCount = TargetPlayerGui:GetAttribute("FlightLaunchRequestCount")
					const CountValue = if type(PreviousCount) == "number" then PreviousCount else 0
					TargetPlayerGui:SetAttribute("FlightLaunchRequestCount", CountValue + 1)
				end
				TargetPlayerGui:SetAttribute("FlightLaunchRequestSeconds", os.clock() - BeganAt)
				TargetPlayerGui:SetAttribute("FlightLaunchRequestStatus", if Failures == 0 then "Returned" else "Failed")
				NextRequest.failures = Failures
				NextRequest.finished = true
			end),
			TargetRamp
		)
	end

	while RequestedRamps[Ramp] == Request and Request and not Request.finished and not IsStopped() do
		RunService.Heartbeat:Wait()
	end
end

return FlightAssetsStationHelper
