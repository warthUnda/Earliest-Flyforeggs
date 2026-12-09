--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder
const NetworkController = SharedUtilities:WaitForChild("Network"):WaitForChild("Controller") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const EggPetIncomeHelper = require(EggsPetsCore.Rewards.EggPetIncomeHelper)
const EggPetMigrateHelper = require(EggsPetsCore.Changer.EggPetMigrateHelper)
const Network = require(NetworkController:WaitForChild("GliderNetwork"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const Berths = require(StationController:WaitForChild("Berths"))
const AssetHelper = require(script.Parent.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsAssetHelper"))
const RecordHelper = require(script.Parent.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsRecordHelper"))

-- Configs --
type EggDeadline = AssetHelper.EggDeadline
type Projection = AssetHelper.Projection

export type ReconcileContext = {
	projections: { [Player]: Projection },
	clear: (Player) -> (),
	hatch: (Player, string) -> boolean?,
	reconcile: (Player, string?) -> (),
	isBusy: (Player) -> boolean,
	getSelectedPet: (Player) -> string?,
	selectPet: (Player, string?) -> (),
	restoreFusion: (Player, Model?) -> boolean,
	restoreApex: (Player) -> boolean,
}

-- Tables --
const EggPetsProjectionHelper = {}

-- Local Functions --
const function CreateFolder(FolderName: string, ParentInstance: Instance): Folder
	const Result = Instance.new("Folder")
	Result.Name, Result.Parent = FolderName, ParentInstance
	return Result
end

const function ScheduleEgg(
	Context: ReconcileContext,
	TargetPlayer: Player,
	EggId: string,
	TargetProjection: Projection,
	WakeAt: number?
)
	const Previous = TargetProjection.deadlines[EggId]
	if Previous and Previous.at == WakeAt then
		return
	end
	if Previous then
		task.cancel(Previous.thread)
		TargetProjection.deadlines[EggId] = nil
	end
	if WakeAt == nil then
		return
	end
	local DeadlineRecord: EggDeadline
	DeadlineRecord = {
		at = WakeAt,
		thread = task.delay(math.max(0.01, WakeAt - Workspace:GetServerTimeNow()), function()
			if Context.projections[TargetPlayer] == TargetProjection and TargetProjection.deadlines[EggId] == DeadlineRecord then
				TargetProjection.deadlines[EggId] = nil
				Context.reconcile(TargetPlayer, EggId)
			end
		end),
	}
	TargetProjection.deadlines[EggId] = DeadlineRecord
end

-- Functions --

-- ============================================================================
-- 1. STATION EGG & PET PROJECTION RECONCILIATION
-- ============================================================================

--[=[
	Reconciles a player's placed eggs, active station pets, replicated PetInventory
	folders, and pending fusion/Apex carry states.

	@param Context ReconcileContext -- EggPets controller state bindings.
	@param TargetPlayer Player -- Player to reconcile.
	@param ChangedId string? -- Optional single egg/pet ID to update incrementally.
]=]
function EggPetsProjectionHelper.Reconcile(Context: ReconcileContext, TargetPlayer: Player, ChangedId: string?)
	const Data = BossProgress.dataOf(TargetPlayer)
	const Berth = Berths.berthOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	const Patch = if World then World.plate:FindFirstChild("GrowPatch") else nil
	if not Data or not World or not Patch or not Patch:IsA("BasePart") then
		Context.clear(TargetPlayer)
		return
	end

	local TargetIdFilter = ChangedId
	local ExistingProjection = Context.projections[TargetPlayer]
	if ExistingProjection and ExistingProjection.patch ~= Patch then
		Context.clear(TargetPlayer)
		ExistingProjection = nil
	end
	if not ExistingProjection then
		const Created: Projection = {
			eggs = CreateFolder("PlacedEggs", World.plate),
			pets = CreateFolder("ActivePets", World.plate),
			inventory = CreateFolder("PetInventory", TargetPlayer),
			patch = Patch,
			deadlines = {},
			connections = {},
		}
		Created.eggs:SetAttribute("OwnerUserId", TargetPlayer.UserId)
		Created.pets:SetAttribute("OwnerUserId", TargetPlayer.UserId)
		ExistingProjection, Context.projections[TargetPlayer], TargetIdFilter = Created, Created, nil
		const function GeometryChanged()
			Context.clear(TargetPlayer)
			Context.reconcile(TargetPlayer, nil)
		end
		table.insert(Created.connections, Patch:GetPropertyChangedSignal("CFrame"):Connect(GeometryChanged))
		table.insert(Created.connections, Patch:GetPropertyChangedSignal("Size"):Connect(GeometryChanged))
	end

	const ActiveProjection = assert(ExistingProjection, "Egg projection was not initialized")
	const TargetIds = {} :: { [string]: boolean }
	if TargetIdFilter then
		TargetIds[TargetIdFilter] = true
	else
		for Id: string in Data.EggPets.eggs do
			TargetIds[Id] = true
		end
		for Id: string in Data.EggPets.pets do
			TargetIds[Id] = true
		end
		for _, Container: Folder in { ActiveProjection.eggs, ActiveProjection.inventory, ActiveProjection.pets } do
			for _, ChildRecord: Instance in Container:GetChildren() do
				TargetIds[ChildRecord.Name] = true
			end
		end
	end

	const MoneyMultiplier = if BossProgress.passBonus(TargetPlayer, Data.Entitlements.Money) then 2 else 1
	for Id: string in TargetIds do
		local EggRecord: EggPetPools.Egg? = Data.EggPets.eggs[Id]
		local EggModel = ActiveProjection.eggs:FindFirstChild(Id)
		if EggRecord then
			if Workspace:GetServerTimeNow() >= EggRecord.readyAt then
				BossProgress.onboardingEvent(TargetPlayer, "EggReady", Id)
			end
			if not EggModel then
				const Ok: boolean, Failure: any =
					pcall(RecordHelper.ProjectEggModel, TargetPlayer, Id, EggRecord, ActiveProjection, Context.hatch)
				if not Ok then
					warn(`[EggPets] unable to display saved egg {TargetPlayer.UserId}/{Id}: {Failure}`)
				end
				EggModel = ActiveProjection.eggs:FindFirstChild(Id)
			end
			if EggModel and EggRecord then
				EggModel:SetAttribute("IncomePerSecond", EggPetIncomeHelper.petIncome(EggRecord) * MoneyMultiplier)
				EggModel:SetAttribute("PlacedAt", EggRecord.placedAt)
				EggModel:SetAttribute("ReadyAt", EggRecord.readyAt)
				EggModel:SetAttribute("Premium", EggRecord.premium == true)
				EggModel:SetAttribute("HatchPetName", if EggRecord.hatchStartedAt then EggRecord.pet else nil)
				EggModel:SetAttribute("HatchStartedAt", EggRecord.hatchStartedAt)
				const Prompt = EggModel:FindFirstChild("HatchEgg", true)
				if Prompt and Prompt:IsA("ProximityPrompt") then
					Prompt.Enabled = not EggRecord.hatchStartedAt and Workspace:GetServerTimeNow() >= EggRecord.readyAt
				end
				if EggRecord.hatchStartedAt and Workspace:GetServerTimeNow() >= EggRecord.hatchStartedAt + EggPetPools.hatchSeconds then
					const Foot = EggModel:GetAttribute("FootPosition")
					const NewDiscovery = not Data.EggPets.discovered[EggRecord.pet]
					const HatchedPet = EggPetMigrateHelper.hatch(Data.EggPets, Id, Workspace:GetServerTimeNow())
					if HatchedPet then
						if NewDiscovery then
							Network.packets.StationNotice.sendTo("New Index Discovery!", TargetPlayer)
						end
						if typeof(Foot) == "Vector3" then
							const LocalPos = Patch.CFrame:PointToObjectSpace(Foot)
							HatchedPet.origin = { x = LocalPos.X, y = LocalPos.Y, z = LocalPos.Z, yaw = EggRecord.placement.yaw }
						end
						EggModel:Destroy()
						BossProgress.save(TargetPlayer)
						EggRecord = nil
					end
				end
			end
		elseif EggModel then
			EggModel:Destroy()
		end

		const NextWakeAt = if not EggRecord
			then nil
			elseif not EggModel then Workspace:GetServerTimeNow() + 1
			elseif EggRecord.hatchStartedAt then EggRecord.hatchStartedAt + EggPetPools.hatchSeconds
			elseif Workspace:GetServerTimeNow() < EggRecord.readyAt then EggRecord.readyAt
			else nil
		ScheduleEgg(Context, TargetPlayer, Id, ActiveProjection, NextWakeAt)

		const PetRecord = Data.EggPets.pets[Id]
		const Tutorial = Data.Onboarding
		if PetRecord and Tutorial and Tutorial.eggId == Id and (Tutorial.step == "WaitFirstEgg" or Tutorial.step == "HatchFirstEgg" or Tutorial.step == "PlaceFirstPet") then
			const ReadyAt = EggPetIncomeHelper.petReadyAt(PetRecord)
			if Workspace:GetServerTimeNow() >= ReadyAt then
				BossProgress.onboardingEvent(TargetPlayer, "PetHatched", Id)
				if Tutorial.step == "PlaceFirstPet" and not PetRecord.active and not Context.isBusy(TargetPlayer) then
					Context.selectPet(TargetPlayer, Id)
				end
			else
				ScheduleEgg(Context, TargetPlayer, Id, ActiveProjection, ReadyAt)
			end
		end
		RecordHelper.ProjectPetRecords(TargetPlayer, Id, PetRecord, MoneyMultiplier, Patch, World.plate.Name, ActiveProjection)
	end

	ActiveProjection.inventory:SetAttribute("ActiveCapacity", Data.EggPets.capacity)
	ActiveProjection.inventory:SetAttribute("ActiveCount", EggPetIncomeHelper.activeCount(Data.EggPets))
	for DiscoveredName: string in Data.EggPets.discovered do
		ActiveProjection.inventory:SetAttribute("Discovered_" .. DiscoveredName, true)
	end
	TargetPlayer:SetAttribute("EquippedIndexTrail", Data.EggPets.equippedTrail)
	TargetPlayer:SetAttribute("UnreadIndexTrails", Data.EggPets.unreadTrails)
	TargetPlayer:SetAttribute("IndexTrailGuideCompleted", Data.EggPets.trailGuideCompleted)

	const CurrentSelected = Context.getSelectedPet(TargetPlayer)
	if CurrentSelected and (not Data.EggPets.pets[CurrentSelected] or Data.EggPets.pets[CurrentSelected].active or Context.isBusy(TargetPlayer)) then
		Context.selectPet(TargetPlayer, nil)
	end
	ActiveProjection.inventory:SetAttribute("SelectedPetId", Context.getSelectedPet(TargetPlayer))
	task.defer(Context.restoreFusion, TargetPlayer, nil)
	task.defer(Context.restoreApex, TargetPlayer)
end

return EggPetsProjectionHelper
