--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const UPDATE_PERIOD = 0.2
const LOOKAHEAD_SECONDS = 2.4
const MAX_LOOKAHEAD = 1536
const TELEPORT_DISTANCE = 1024

type FocusRecord = {
	part: Part,
	ground: Part,
	root: BasePart,
	runId: number,
	position: Vector3,
	at: number,
	death: RBXScriptConnection,
}

-- Variables --
local IsStarted = false
const TerrainParams = RaycastParams.new()
TerrainParams.FilterType = Enum.RaycastFilterType.Include
TerrainParams.FilterDescendantsInstances = { Workspace.Terrain, Workspace:WaitForChild("Baseplates") }
TerrainParams.RespectCanCollide = true

-- Tables --
const FociByPlayer = {} :: { [Player]: FocusRecord }
const FlightStreaming = {}

-- Functions --
-- ============================================================================
-- 1. LOOKAHEAD & GROUND REPLICATION FOCUS MANAGEMENT
-- ============================================================================

const function ProjectGroundPosition(Destination: Vector3): Vector3
	const HitResult = Workspace:Raycast(
		Vector3.new(Destination.X, 4096, Destination.Z),
		Vector3.new(0, -8192, 0),
		TerrainParams
	)
	if HitResult then
		return Vector3.new(Destination.X, math.min(Destination.Y, HitResult.Position.Y + 150), Destination.Z)
	end
	return Destination
end

const function IsFiniteVector(Value: Vector3): boolean
	return Value.X > -math.huge
		and Value.X < math.huge
		and Value.Y > -math.huge
		and Value.Y < math.huge
		and Value.Z > -math.huge
		and Value.Z < math.huge
end

--[=[
	Removes and destroys any active lookahead and ground replication foci owned by a player.
	@param TargetPlayer Player -- Player whose flight streaming foci should be cleared.
]=]
function FlightStreaming.clear(TargetPlayer: Player)
	const ExistingFocus = FociByPlayer[TargetPlayer]
	if not ExistingFocus then
		return
	end
	FociByPlayer[TargetPlayer] = nil
	ExistingFocus.death:Disconnect()
	TargetPlayer:RemoveReplicationFocus(ExistingFocus.part)
	TargetPlayer:RemoveReplicationFocus(ExistingFocus.ground)
	ExistingFocus.part:Destroy()
	ExistingFocus.ground:Destroy()
end

--[=[
	Updates or creates lookahead and nearby-ground replication foci for an actively sliding or gliding player.
	@param TargetPlayer Player -- Rider player.
	@param RootPart BasePart? -- Authoritative rider `HumanoidRootPart` (or nil on exit).
	@param RunId number? -- Active run identifier (or nil on exit).
]=]
function FlightStreaming.update(TargetPlayer: Player, RootPart: BasePart?, RunId: number?)
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if
		not Workspace.StreamingEnabled
		or not RootPart
		or not RunId
		or not Character
		or not RootPart:IsDescendantOf(Character)
		or not RootPart:IsDescendantOf(Workspace)
		or not Humanoid
		or Humanoid.Health <= 0
	then
		FlightStreaming.clear(TargetPlayer)
		return
	end

	const CurrentPosition = RootPart.Position
	const Now = os.clock()
	local HorizontalVelocity = RootPart.AssemblyLinearVelocity
	if not IsFiniteVector(CurrentPosition) or not IsFiniteVector(HorizontalVelocity) then
		FlightStreaming.clear(TargetPlayer)
		return
	end

	local ActiveFocus = FociByPlayer[TargetPlayer]
	if
		ActiveFocus
		and (
			ActiveFocus.root ~= RootPart
			or ActiveFocus.runId ~= RunId
			or ActiveFocus.part.Parent == nil
			or ActiveFocus.ground.Parent == nil
		)
	then
		FlightStreaming.clear(TargetPlayer)
		ActiveFocus = nil
	end

	HorizontalVelocity = Vector3.new(HorizontalVelocity.X, 0, HorizontalVelocity.Z)
	if ActiveFocus then
		const Displacement = CurrentPosition - ActiveFocus.position
		const Elapsed = Now - ActiveFocus.at
		if Displacement.Magnitude > TELEPORT_DISTANCE then
			HorizontalVelocity = Vector3.zero
		elseif Elapsed >= UPDATE_PERIOD * 0.5 then
			const ObservedVelocity = Vector3.new(Displacement.X, 0, Displacement.Z) / Elapsed
			if ObservedVelocity.Magnitude > HorizontalVelocity.Magnitude then
				HorizontalVelocity = ObservedVelocity
			end
		end
	end

	const Speed = HorizontalVelocity.Magnitude
	const LeadOffset = if Speed > 0.001
		then HorizontalVelocity.Unit * math.min(Speed * LOOKAHEAD_SECONDS, MAX_LOOKAHEAD)
		else Vector3.zero
	const LookaheadPos = ProjectGroundPosition(CurrentPosition + LeadOffset)
	const NearbyGroundPos = ProjectGroundPosition(CurrentPosition)

	if not ActiveFocus then
		local FociFolder = Workspace:FindFirstChild("FlightStreamingFoci")
		if not FociFolder then
			const CreatedFolder = Instance.new("Folder")
			CreatedFolder.Name = "FlightStreamingFoci"
			CreatedFolder.Parent = Workspace
			FociFolder = CreatedFolder
		end

		const LeadPart = Instance.new("Part")
		LeadPart.Name = tostring(TargetPlayer.UserId)
		LeadPart.Size = Vector3.one
		LeadPart.Anchored = true
		LeadPart.Transparency = 1
		LeadPart.CanCollide = false
		LeadPart.CanTouch = false
		LeadPart.CanQuery = false
		LeadPart.CastShadow = false
		LeadPart.Position = LookaheadPos
		LeadPart.Parent = FociFolder
		TargetPlayer:AddReplicationFocus(LeadPart)

		const GroundPart = LeadPart:Clone()
		GroundPart.Name = tostring(TargetPlayer.UserId) .. "_Ground"
		GroundPart.Position = NearbyGroundPos
		GroundPart.Parent = FociFolder
		TargetPlayer:AddReplicationFocus(GroundPart)

		FociByPlayer[TargetPlayer] = {
			part = LeadPart,
			ground = GroundPart,
			root = RootPart,
			runId = RunId,
			position = CurrentPosition,
			at = Now,
			death = Humanoid.Died:Connect(function()
				FlightStreaming.clear(TargetPlayer)
			end),
		}
	else
		ActiveFocus.part.Position = LookaheadPos
		ActiveFocus.ground.Position = NearbyGroundPos
		ActiveFocus.position = CurrentPosition
		ActiveFocus.at = Now
	end
end

--[=[
	Starts the 5 Hz background replication-focus updater when `Workspace.StreamingEnabled` is active.
]=]
function FlightStreaming.start()
	if IsStarted or not Workspace.StreamingEnabled then
		return
	end
	IsStarted = true

	const Ride = require(script.Parent:WaitForChild("Ride"))
	const function WatchPlayer(TargetPlayer: Player)
		TargetPlayer.CharacterRemoving:Connect(function()
			FlightStreaming.clear(TargetPlayer)
		end)
		TargetPlayer:GetAttributeChangedSignal("UiRunPhase"):Connect(function()
			const CurrentPhase = Ride.phaseOf(TargetPlayer)
			if CurrentPhase ~= "sliding" and CurrentPhase ~= "gliding" then
				FlightStreaming.clear(TargetPlayer)
			end
		end)
	end

	Players.PlayerAdded:Connect(WatchPlayer)
	Players.PlayerRemoving:Connect(FlightStreaming.clear)
	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		WatchPlayer(PresentPlayer)
	end

	task.spawn(function()
		while true do
			for _, TargetPlayer: Player in ipairs(Players:GetPlayers()) do
				const CurrentPhase = Ride.phaseOf(TargetPlayer)
				const Character = TargetPlayer.Character
				const RootCandidate = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
				const ActiveRoot = if (CurrentPhase == "sliding" or CurrentPhase == "gliding")
						and RootCandidate
						and RootCandidate:IsA("BasePart")
					then RootCandidate
					else nil
				FlightStreaming.update(TargetPlayer, ActiveRoot, Ride.runIdOf(TargetPlayer))
			end
			task.wait(UPDATE_PERIOD)
		end
	end)
end

return table.freeze(FlightStreaming)
