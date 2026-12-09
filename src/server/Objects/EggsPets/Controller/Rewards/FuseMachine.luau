--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const NetworkController = SharedFolder:WaitForChild("Utilities"):WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const FlightController = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggsPetsNetwork = require(NetworkController:WaitForChild("EggsPetsNetwork"))
const Berths = require(StationController:WaitForChild("Berths"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const RideState = require(FlightController:WaitForChild("RideState"))
const DeliveryState = require(script.Parent.Parent:WaitForChild("DeliveryState"))
const EggPets = require(script.Parent.Parent:WaitForChild("EggPets"))

-- Configs --
const RANGE = 16 :: number

-- Variables --
local Started = false :: boolean

-- Tables --
const Machines = {} :: { [number]: Model }
const Connections = {} :: { [Player]: { RBXScriptConnection } }
const LastRequests = {} :: { [Player]: number }
const FuseMachine = {}

-- Local Functions --
const function PromptOf(Machine: Model): ProximityPrompt?
	const FoundPrompt = Machine:FindFirstChild("FuseMachinePrompt", true)
	return if FoundPrompt and FoundPrompt:IsA("ProximityPrompt") then FoundPrompt else nil
end

const function Refresh(TargetPlayer: Player)
	const Berth = Berths.berthOf(TargetPlayer)
	const Machine = if Berth then Machines[Berth] else nil
	const Prompt = if Machine then PromptOf(Machine) else nil
	if not Machine or not Prompt then
		return
	end
	Machine:SetAttribute("OwnerUserId", TargetPlayer.UserId)
	Prompt:SetAttribute("OwnerUserId", TargetPlayer.UserId)
	Prompt.Enabled = BossProgress.dataOf(TargetPlayer) ~= nil and TargetPlayer:GetAttribute("UiAtStation") == true
end

const function Watch(TargetPlayer: Player)
	Connections[TargetPlayer] = {
		TargetPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(function()
			Refresh(TargetPlayer)
		end),
		TargetPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(function()
			Refresh(TargetPlayer)
		end),
	}
	Refresh(TargetPlayer)
end

-- Functions --

-- ============================================================================
-- 1. ACCESS VALIDATION & FUSION REQUESTS
-- ============================================================================

--[=[
	Validates whether a player is standing within range of their station's fuse machine
	while idle at their station with loaded profile data.

	@param TargetPlayer Player -- The player attempting to access fusion.
	@return boolean -- True when the player is permitted to use the fuse machine.
]=]
function FuseMachine.canAccess(TargetPlayer: Player): boolean
	const Berth = Berths.berthOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	const Machine = if Berth then Machines[Berth] else nil
	const Prompt = if Machine then PromptOf(Machine) else nil
	const Anchor = if Prompt then Prompt.Parent else nil
	const Character = TargetPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if
		TargetPlayer.Parent ~= Players
		or not World
		or not Machine
		or World.plate:FindFirstChild("FuseMachine") ~= Machine
		or not Machine:IsDescendantOf(Workspace)
		or not Anchor
		or not Anchor:IsA("Attachment")
		or TargetPlayer:GetAttribute("UiAtStation") ~= true
		or not BossProgress.dataOf(TargetPlayer)
		or RideState.get().phaseOf(TargetPlayer) ~= nil
		or DeliveryState.get().phaseOf(TargetPlayer) ~= nil
		or not Root
		or not Root:IsA("BasePart")
		or not Humanoid
		or Humanoid.Health <= 0
	then
		return false
	end
	const Distance = (Root.Position - Anchor.WorldPosition).Magnitude
	return Distance == Distance and Distance <= RANGE
end

--[=[
	Processes a rate-limited pet fusion request for a player at their fuse machine.

	@param TargetPlayer Player -- The player requesting fusion.
	@param Ids any -- Candidate array of three pet IDs to fuse.
	@return boolean -- Whether the fusion succeeded.
	@return string -- Status or failure message for UI feedback.
	@return string? -- The newly created pending fusion egg ID on success.
]=]
function FuseMachine.request(TargetPlayer: Player, Ids: any): (boolean, string, string?)
	const Now = os.clock()
	if Now - (LastRequests[TargetPlayer] or -math.huge) < 0.5 then
		return false, "Please wait a moment.", nil
	end
	LastRequests[TargetPlayer] = Now
	if not FuseMachine.canAccess(TargetPlayer) then
		return false, "Return to your station's fuse machine.", nil
	end
	return EggPets.fuse(TargetPlayer, Ids)
end

-- ============================================================================
-- 2. STATION CLONING & LIFECYCLE
-- ============================================================================

--[=[
	Clones and anchors fuse machine models across all station plates, installs
	proximity prompts, and binds fusion network requests.
]=]
function FuseMachine.start()
	if Started then
		return
	end
	Started = true

	const SourceWorld = Berths.worldOf(1)
	const Source = if SourceWorld then SourceWorld.plate:FindFirstChild("FuseMachine") else nil
	if not SourceWorld or not Source or not Source:IsA("Model") then
		warn("[FuseMachine] Authored PlayerPlate1.FuseMachine is missing; fusion remains disabled")
		return
	end

	const RelativeOffset = SourceWorld.plate.CFrame:ToObjectSpace(Source:GetPivot())
	for Berth = 1, Berths.stationCount do
		const World = Berths.worldOf(Berth)
		if not World then
			continue
		end
		const Existing = World.plate:FindFirstChild("FuseMachine")
		if Existing and not Existing:IsA("Model") then
			continue
		end
		const Machine = (if Existing then Existing else Source:Clone()) :: Model
		if not Existing then
			Machine:PivotTo(World.plate.CFrame * RelativeOffset)
			Machine.Parent = World.plate
		end
		for _, Child: Instance in Machine:GetDescendants() do
			if
				Child:IsA("LuaSourceContainer")
				or Child:IsA("ProximityPrompt")
				or (Child:IsA("Attachment") and Child.Name == "FuseMachineAnchor")
			then
				Child:Destroy()
			elseif Child:IsA("BasePart") then
				Child.Anchored = true
			end
		end
		Machines[Berth] = Machine
		const HostPart = Machine.PrimaryPart or Machine:FindFirstChildWhichIsA("BasePart", true)
		if not HostPart then
			continue
		end
		const BoundsFrame: CFrame, BoundsSize: Vector3 = Machine:GetBoundingBox()
		const Anchor = Instance.new("Attachment")
		Anchor.Name = "FuseMachineAnchor"
		Anchor.Parent = HostPart
		Anchor.WorldPosition = BoundsFrame.Position + Vector3.new(0, -BoundsSize.Y / 2 + math.min(4, BoundsSize.Y / 2), 0)

		const Prompt = Instance.new("ProximityPrompt")
		Prompt.Name = "FuseMachinePrompt"
		Prompt.ActionText = "Fuse pets"
		Prompt.ObjectText = "Fuse machine"
		Prompt.Style = Enum.ProximityPromptStyle.Custom
		Prompt.ClickablePrompt = true
		Prompt.KeyboardKeyCode = Enum.KeyCode.E
		Prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		Prompt.HoldDuration = 0.35
		Prompt.MaxActivationDistance = RANGE
		Prompt.RequiresLineOfSight = false
		Prompt.Enabled = false
		Prompt.Parent = Anchor
		Prompt.Triggered:Connect(function(TriggeringPlayer: Player)
			if Machines[Berths.berthOf(TriggeringPlayer) or 0] == Machine and FuseMachine.canAccess(TriggeringPlayer) then
				EggsPetsNetwork.packets.FuseMachineOpen.sendTo(nil, TriggeringPlayer)
			end
		end)
	end

	EggsPetsNetwork.packets.FuseMachineRequest.listen(function(Ids: { string }, TargetPlayer: Player?)
		if not TargetPlayer then
			return
		end
		const Success: boolean, Message: string, EggId: string? = FuseMachine.request(TargetPlayer, Ids)
		EggsPetsNetwork.packets.FuseMachineResult.sendTo({
			ok = Success,
			message = Message,
			eggId = EggId,
		}, TargetPlayer)
	end)

	Players.PlayerAdded:Connect(Watch)
	Players.PlayerRemoving:Connect(function(TargetPlayer: Player)
		const OwnedConnections = Connections[TargetPlayer]
		if OwnedConnections then
			for _, Connection: RBXScriptConnection in OwnedConnections do
				Connection:Disconnect()
			end
		end
		Connections[TargetPlayer] = nil
		LastRequests[TargetPlayer] = nil
		for _, Machine: Model in Machines do
			if Machine:GetAttribute("OwnerUserId") ~= TargetPlayer.UserId then
				continue
			end
			Machine:SetAttribute("OwnerUserId", nil)
			const Prompt = PromptOf(Machine)
			if Prompt then
				Prompt.Enabled = false
				Prompt:SetAttribute("OwnerUserId", nil)
			end
		end
	end)

	for _, ExistingPlayer: Player in Players:GetPlayers() do
		Watch(ExistingPlayer)
	end
end

return FuseMachine
