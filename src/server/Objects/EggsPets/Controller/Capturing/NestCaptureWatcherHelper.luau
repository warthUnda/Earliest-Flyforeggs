--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const FlightCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Flight"):WaitForChild("Core") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(PackagesFolder:WaitForChild("Janitor"))
const Berths = require(StationController:WaitForChild("Berths"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const LandingGround = require(FlightCore:WaitForChild("LandingGround"))
const DeliveryState = require(script.Parent.Parent:WaitForChild("DeliveryState"))
const EggPets = require(script.Parent.Parent:WaitForChild("EggPets"))
const MotionHelper = require(script.Parent:WaitForChild("NestCaptureMotionHelper"))
const CarryHelper = require(script.Parent:WaitForChild("NestCaptureCarryHelper"))

-- Configs --
type CapturePhase = DeliveryState.Phase
type Capture = MotionHelper.Capture
type Cheer = MotionHelper.Cheer

-- Tables --
const NestCaptureWatcherHelper = {}

-- Functions --

-- ============================================================================
-- 1. APEX LANDING DISPLAY & MOVEMENT CONTROL LOCK WATCHERS
-- ============================================================================

--[=[
	Spawns and grounds the landed player's pending Apex egg prop ahead of their character.

	@param Cheering { [Player]: Cheer } -- Active celebration state map.
	@param TargetPlayer Player -- Landed player.
]=]
function NestCaptureWatcherHelper.SpawnApexLandingEgg(Cheering: { [Player]: Cheer }, TargetPlayer: Player)
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if not Character or not Humanoid or Humanoid.Health <= 0 then
		return
	end
	const Root = Character:FindFirstChild("HumanoidRootPart")
	const Data = BossProgress.dataOf(TargetPlayer)
	const Reward = if Data then Data.EggPets.pendingApex else nil
	if not Root or not Root:IsA("BasePart") or not Reward then
		return
	end

	const EggModel = EggPets.apexModel(TargetPlayer, Reward)
	Cheering[TargetPlayer] = { character = Character, egg = EggModel }
	EggModel.Name = "ApexLandingEgg"
	const _: CFrame, InitialSize: Vector3 = EggModel:GetBoundingBox()
	EggModel:ScaleTo(EggModel:GetScale() * 4.5 / math.max(InitialSize.X, InitialSize.Y, InitialSize.Z))
	EggModel:PivotTo(CFrame.new())

	const Point = Root.Position + Root.CFrame.LookVector * 5.5
	const Query = RaycastParams.new()
	Query.FilterDescendantsInstances, Query.RespectCanCollide = { Character }, true
	const Ground = LandingGround.probe(Point, Root.Position, 8, 64, Query)
	const GroundY = if Ground then Ground.Position.Y else Root.Position.Y - LandingGround.standHeight(Character, Root, Humanoid)

	const Bounds: CFrame, Dimensions: Vector3 = EggModel:GetBoundingBox()
	const HalfHeight = (
		math.abs(Bounds.RightVector.Y) * Dimensions.X
		+ math.abs(Bounds.UpVector.Y) * Dimensions.Y
		+ math.abs(Bounds.LookVector.Y) * Dimensions.Z
	) / 2
	const Offset = EggModel:GetPivot().Position - Bounds.Position + Vector3.yAxis * HalfHeight
	EggModel:PivotTo(CFrame.new(Point.X, GroundY + 0.05, Point.Z) + Offset)
	EggModel.Parent = Workspace
end

--[=[
	Starts the placement prompt availability heartbeat and per-player movement-mode locks.

	@param Carrying { [Player]: Capture } -- Active carried-egg map.
	@param LastPlacementRequest { [Player]: number } -- Placement cooldown map.
	@param PhaseOf (Player) -> CapturePhase? -- Capture phase lookup.
	@param ClearPlayer (Player) -> () -- Cleanup callback on character/player removal.
]=]
function NestCaptureWatcherHelper.StartWatchers(
	Carrying: { [Player]: Capture },
	LastPlacementRequest: { [Player]: number },
	PhaseOf: (Player) -> CapturePhase?,
	ClearPlayer: (Player) -> ()
)
	local Elapsed = 0 :: number
	RunService.Heartbeat:Connect(function(DeltaTime: number)
		Elapsed += DeltaTime
		if Elapsed < 0.1 then
			return
		end
		Elapsed = 0
		for OwnerPlayer: Player, CarriedCapture: Capture in Carrying do
			const Prompt = CarriedCapture.placementPrompt
			if not Prompt then
				continue
			end
			const Berth = Berths.berthOf(OwnerPlayer)
			const World = if Berth then Berths.worldOf(Berth) else nil
			const Patch = if World then World.plate:FindFirstChild("GrowPatch") else nil
			const Available = Patch ~= nil
				and Patch:IsA("BasePart")
				and World ~= nil
				and CarryHelper.StandingAtStation(CarriedCapture, World.plate, Patch)
			if Prompt:GetAttribute("PlacementAvailable") ~= Available then
				Prompt:SetAttribute("PlacementAvailable", Available)
			end
		end
	end)

	const Watchers = {} :: { [Player]: any }
	const function Watch(TargetPlayer: Player)
		if Watchers[TargetPlayer] then
			return
		end
		const Watcher = Janitor.new()
		local WatcherStopped = false :: boolean
		Watchers[TargetPlayer] = Watcher
		local ComputerMode = nil :: Enum.DevComputerMovementMode?
		local TouchMode = nil :: Enum.DevTouchMovementMode?

		const function UpdateControls()
			if WatcherStopped then
				return
			end
			const State = PhaseOf(TargetPlayer)
			const Humanoid = if TargetPlayer.Character then TargetPlayer.Character:FindFirstChildOfClass("Humanoid") else nil
			if Humanoid then
				Humanoid:SetStateEnabled(
					Enum.HumanoidStateType.Climbing,
					State == "Walking" and not TargetPlayer:GetAttribute("NestWaterWalking")
				)
			end
			if State == "Landing" or State == "Walking" or State == "Celebrating" or State == "Returning" then
				if ComputerMode == nil then
					ComputerMode = TargetPlayer.DevComputerMovementMode
					TouchMode = TargetPlayer.DevTouchMovementMode
					TargetPlayer.DevComputerMovementMode = Enum.DevComputerMovementMode.Scriptable
					TargetPlayer.DevTouchMovementMode = Enum.DevTouchMovementMode.Scriptable
					if Humanoid then
						Humanoid:Move(Vector3.zero)
						Humanoid.Jump = false
					end
				end
			elseif ComputerMode and TouchMode then
				TargetPlayer.DevComputerMovementMode = ComputerMode
				TargetPlayer.DevTouchMovementMode = TouchMode
				ComputerMode, TouchMode = nil, nil
			end
		end

		Watcher:Add(TargetPlayer:GetAttributeChangedSignal("NestCaptureState"):Connect(UpdateControls))
		Watcher:Add(TargetPlayer:GetAttributeChangedSignal("NestWaterWalking"):Connect(UpdateControls))
		UpdateControls()
		Watcher:Add(TargetPlayer.CharacterRemoving:Connect(function()
			if not WatcherStopped then
				ClearPlayer(TargetPlayer)
				BossProgress.onboardingEvent(TargetPlayer, "Returned")
			end
		end))
		Watcher:Add(function()
			UpdateControls()
			WatcherStopped = true
		end, true)
	end

	Players.PlayerAdded:Connect(Watch)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		LastPlacementRequest[LeavingPlayer] = nil
		ClearPlayer(LeavingPlayer)
		const Watcher = Watchers[LeavingPlayer]
		Watchers[LeavingPlayer] = nil
		if Watcher then
			Watcher:Destroy()
		end
	end)

	for _, ExistingPlayer: Player in ipairs(Players:GetPlayers()) do
		Watch(ExistingPlayer)
	end
end

return NestCaptureWatcherHelper
