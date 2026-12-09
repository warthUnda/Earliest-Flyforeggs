--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const FlightController = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(PackagesFolder:WaitForChild("Janitor"))
const Berths = require(StationController:WaitForChild("Berths"))
const Stations = require(StationController:WaitForChild("Stations"))
const Sleds = require(StationController:WaitForChild("Sleds"))
const Ride = require(FlightController:WaitForChild("Ride"))
const BossProgress = require(script.Parent:WaitForChild("BossProgress"))

-- Configs --
const MAX_BOSS_ID = 4 :: number
const DEFAULT_HEALTH = 10000 :: number

export type BossId = number
export type HitResult = "ignored" | "blocked" | "defeated" | "gate"
export type JanitorObject = typeof(Janitor.new())

export type Target = {
	id: BossId,
	hitbox: BasePart,
	maxHealth: number,
}

export type Gate = {
	model: Model,
	panels: { BasePart },
}

export type WorldRigContext = {
	targets: { [BossId]: Target },
	gates: { [BossId]: Gate },
	playerJanitors: { [Player]: JanitorObject },
	characterJanitors: { [Player]: JanitorObject },
	sledJanitors: { [Player]: JanitorObject },
	characterRefs: { [Player]: Model },
	sledRefs: { [Player]: BasePart },
}

-- Tables --
const BossesWorldHelper = {
	MAX_BOSS_ID = MAX_BOSS_ID,
}

-- Local Functions --
const function PanelsOf(GateInstance: Instance?): { BasePart }
	const Panels = {} :: { BasePart }
	if not GateInstance then
		return Panels
	end
	if GateInstance:IsA("BasePart") then
		table.insert(Panels, GateInstance)
		return Panels
	end
	for _, Descendant: Instance in GateInstance:GetDescendants() do
		if Descendant:IsA("BasePart") and Descendant.CanCollide then
			table.insert(Panels, Descendant)
		end
	end
	return Panels
end

const function AddGateConstraints(
	Gates: { [BossId]: Gate },
	TargetJanitor: JanitorObject,
	TargetPart: BasePart,
	DefeatedCount: number
)
	for RawId = 1, DefeatedCount do
		const FoundGate = Gates[RawId :: BossId]
		if not FoundGate then
			continue
		end
		for _, Panel: BasePart in FoundGate.panels do
			if not Panel.Parent then
				continue
			end
			const Constraint = Instance.new("NoCollisionConstraint")
			Constraint.Part0 = Panel
			Constraint.Part1 = TargetPart
			Constraint.Parent = TargetPart
			TargetJanitor:Add(Constraint, "Destroy")
		end
	end
end

-- Functions --

-- ============================================================================
-- 1. BOSS COURSE LOADING & PROGRESSION QUERIES
-- ============================================================================

--[=[
	Checks whether the Studio developer gate bypass applies to a player.

	@param TargetPlayer Player -- Player to evaluate.
	@return boolean -- True for the Studio developer bypass UserId.
]=]
function BossesWorldHelper.StudioGateBypass(TargetPlayer: Player): boolean
	return RunService:IsStudio() and TargetPlayer.UserId == 9417785376
end

--[=[
	Returns a player's clamped integer defeated-boss count, or nil while unloaded.

	@param TargetPlayer Player -- Player to query.
	@return number? -- Clamped boss count [0..4].
]=]
function BossesWorldHelper.ProgressionCount(TargetPlayer: Player): number?
	const Count = BossProgress.countOf(TargetPlayer)
	if type(Count) ~= "number" or Count ~= Count then
		return nil
	end
	return math.clamp(math.floor(Count), 0, MAX_BOSS_ID)
end

--[=[
	Validates Workspace.BossCourse, configures Boss1..Boss4 hitboxes and gate panels,
	and computes the normalized horizontal course direction vector.

	@param Targets { [BossId]: Target } -- Destination boss hitbox map.
	@param Gates { [BossId]: Gate } -- Destination boss gate map.
	@return boolean -- True when BossCourse is complete and valid.
	@return Vector3 -- Unit horizontal course direction.
]=]
function BossesWorldHelper.LoadWorld(Targets: { [BossId]: Target }, Gates: { [BossId]: Gate }): (boolean, Vector3)
	local CourseDirection = Vector3.new(-1, 0, 0)
	const FoundCourse = Workspace:FindFirstChild("BossCourse")
	if not FoundCourse or not FoundCourse:IsA("Model") then
		warn("[Bosses] Workspace.BossCourse is missing; boss damage is disabled")
		return false, CourseDirection
	end
	if
		FoundCourse:GetAttribute("SetupOwner") ~= "FlyForeverBossPrototype"
		or FoundCourse:GetAttribute("PrototypeVersion") ~= 1
	then
		warn("[Bosses] BossCourse version is invalid; rerun tools/setup-boss-course.luau")
		return false, CourseDirection
	end

	for RawId = 1, MAX_BOSS_ID do
		const Id = RawId :: BossId
		const FoundBoss = FoundCourse:FindFirstChild(`Boss{RawId}`)
		if not FoundBoss or not FoundBoss:IsA("Model") then
			warn(`[Bosses] Boss{RawId} is missing; refusing to start`)
			return false, CourseDirection
		end
		const BossIdAttr = FoundBoss:GetAttribute("BossId")
		if type(BossIdAttr) ~= "number" or BossIdAttr ~= RawId then
			warn(`[Bosses] Boss{RawId}.BossId is invalid; refusing to start`)
			return false, CourseDirection
		end
		local MaxHealth = FoundBoss:GetAttribute("MaxHealth")
		if MaxHealth == nil then
			MaxHealth = DEFAULT_HEALTH
		elseif type(MaxHealth) ~= "number" or MaxHealth <= 0 or MaxHealth >= math.huge or MaxHealth ~= MaxHealth then
			warn(`[Bosses] Boss{RawId}.MaxHealth is invalid; refusing to start`)
			return false, CourseDirection
		end
		FoundBoss:SetAttribute("MaxHealth", MaxHealth)

		const Hitbox = FoundBoss:FindFirstChild("Hitbox")
		const Visual = FoundBoss:FindFirstChild("Visual")
		const HealthAnchor = FoundBoss:FindFirstChild("HealthAnchor")
		if not Visual or not Visual:IsA("Model") or not HealthAnchor or not HealthAnchor:IsA("BasePart") then
			warn(`[Bosses] Boss{RawId} presentation is incomplete; refusing to start`)
			return false, CourseDirection
		end
		if not Hitbox or not Hitbox:IsA("BasePart") then
			warn(`[Bosses] Boss{RawId}.Hitbox is missing; refusing to start`)
			return false, CourseDirection
		end

		Targets[Id] = {
			id = Id,
			hitbox = Hitbox,
			maxHealth = MaxHealth :: number,
		}
		Hitbox.CanCollide = false
		Hitbox.CanTouch = false
		Hitbox.CanQuery = true
		Hitbox.Transparency = 1
		for _, Part: Instance in Visual:GetDescendants() do
			if Part:IsA("BasePart") then
				Part.CanCollide = false
				Part.CanTouch = false
				Part.CanQuery = false
			end
		end

		const GateModel = FoundBoss:FindFirstChild("Gate")
		const GatePanels = PanelsOf(GateModel)
		if GateModel and GateModel:IsA("Model") then
			if #GatePanels == 0 then
				warn(`[Bosses] Boss{RawId}.Gate has no colliding panels; refusing to start`)
				return false, CourseDirection
			end
			Gates[Id] = { model = GateModel, panels = GatePanels }
		elseif GateModel then
			warn(`[Bosses] Boss{RawId}.Gate must be a Model; refusing to start`)
			return false, CourseDirection
		else
			warn(`[Bosses] Boss{RawId}.Gate is missing; refusing to start`)
			return false, CourseDirection
		end
	end

	const FirstTarget = Targets[1]
	const LastTarget = Targets[4]
	if FirstTarget and LastTarget then
		const RawDirection = Vector3.new(
			LastTarget.hitbox.Position.X - FirstTarget.hitbox.Position.X,
			0,
			LastTarget.hitbox.Position.Z - FirstTarget.hitbox.Position.Z
		)
		if RawDirection.Magnitude > 1e-3 then
			CourseDirection = RawDirection.Unit
		end
	end
	return true, CourseDirection
end

-- ============================================================================
-- 2. GATE NO-COLLISION CONSTRAINT SYNCHRONIZATION
-- ============================================================================

--[=[
	Returns the active spawned sled BasePart occupied by a player on their current ramp.

	@param TargetPlayer Player -- Player to query.
	@return BasePart? -- Occupied sled BasePart, or nil.
]=]
function BossesWorldHelper.CurrentSled(TargetPlayer: Player): BasePart?
	const Berth = Stations.currentOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	if not World or Ride.occupantOf(World.ramp) ~= TargetPlayer then
		return nil
	end
	return Sleds.of(World.ramp)
end

--[=[
	Synchronizes NoCollisionConstraints across a player's character and sled for all
	defeated boss gates.

	@param Context WorldRigContext -- Bosses rig/janitor state maps.
	@param TargetPlayer Player -- Player to synchronize.
	@param Force boolean -- True to rebuild constraints even if character/sled refs match.
]=]
function BossesWorldHelper.SyncPlayer(Context: WorldRigContext, TargetPlayer: Player, Force: boolean)
	const Count = if BossesWorldHelper.StudioGateBypass(TargetPlayer)
		then MAX_BOSS_ID
		else BossesWorldHelper.ProgressionCount(TargetPlayer) or 0

	const Character = TargetPlayer.Character
	if Character and (Force or Context.characterRefs[TargetPlayer] ~= Character) then
		const PreviousCharJanitor = Context.characterJanitors[TargetPlayer]
		if PreviousCharJanitor then
			PreviousCharJanitor:Destroy()
		end
		const CharJanitor = Janitor.new()
		Context.characterJanitors[TargetPlayer] = CharJanitor
		Context.characterRefs[TargetPlayer] = Character

		const function AddPart(TargetInstance: Instance)
			if TargetInstance:IsA("BasePart") and TargetInstance:IsDescendantOf(Character) and Count > 0 then
				const PartJanitor = Janitor.new()
				CharJanitor:Add(PartJanitor, "Destroy", TargetInstance)
				AddGateConstraints(Context.gates, PartJanitor, TargetInstance, Count)
			end
		end
		for _, Descendant: Instance in Character:GetDescendants() do
			AddPart(Descendant)
		end
		CharJanitor:Add(Character.DescendantAdded:Connect(AddPart), "Disconnect")
		CharJanitor:Add(
			Character.DescendantRemoving:Connect(function(RemovingInstance: Instance)
				if RemovingInstance:IsA("BasePart") then
					CharJanitor:Remove(RemovingInstance)
				end
			end),
			"Disconnect"
		)
	end

	const ActiveSled = BossesWorldHelper.CurrentSled(TargetPlayer)
	if Force or Context.sledRefs[TargetPlayer] ~= ActiveSled then
		const PreviousSledJanitor = Context.sledJanitors[TargetPlayer]
		if PreviousSledJanitor then
			PreviousSledJanitor:Destroy()
		end
		Context.sledJanitors[TargetPlayer] = nil
		Context.sledRefs[TargetPlayer] = nil
		if ActiveSled then
			const SledJanitor = Janitor.new()
			Context.sledJanitors[TargetPlayer] = SledJanitor
			Context.sledRefs[TargetPlayer] = ActiveSled
			AddGateConstraints(Context.gates, SledJanitor, ActiveSled, Count)
		end
	end
end

return BossesWorldHelper
