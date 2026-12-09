--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder

-- Libraries --
const Janitor = require(PackagesFolder:WaitForChild("Janitor"))
const Berths = require(StationController:WaitForChild("Berths"))
const AssetHelper = require(script.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsAssetHelper"))

-- Configs --
type Projection = AssetHelper.Projection

export type LifecycleContext = {
	projections: { [Player]: Projection },
	isBusy: (Player) -> boolean,
	getSelectedPet: (Player) -> string?,
	selectPet: (Player, string?) -> (),
	clearPlayer: (Player) -> (),
	reconcile: (Player, string?) -> (),
	restoreFusion: (Player, Model?) -> boolean,
	restoreApex: (Player) -> boolean,
}

-- Tables --
const EggPetsWatcherHelper = {}

-- Functions --

-- ============================================================================
-- 1. PLAYER & BERTH GROW-PATCH LIFECYCLE WATCHERS
-- ============================================================================

--[=[
	Starts per-player attribute/character observers and per-berth GrowPatch child listeners.

	@param Context LifecycleContext -- EggPets controller lifecycle callbacks.
]=]
function EggPetsWatcherHelper.StartWatchers(Context: LifecycleContext)
	const Watchers = {} :: { [Player]: any }
	const function Watch(TargetPlayer: Player)
		if Watchers[TargetPlayer] then
			return
		end
		const Watcher = Janitor.new()
		local WatcherStopped = false :: boolean
		Watchers[TargetPlayer] = Watcher
		Watcher:Add(function()
			WatcherStopped = true
		end, true)

		Watcher:Add(TargetPlayer.CharacterRemoving:Connect(function()
			if WatcherStopped then
				return
			end
			Context.selectPet(TargetPlayer, nil)
			const CurrentProjection = Context.projections[TargetPlayer]
			if CurrentProjection then
				CurrentProjection.inventory:SetAttribute("SelectedPetId", nil)
			end
		end))

		const function CancelBusySelection()
			if WatcherStopped or not Context.getSelectedPet(TargetPlayer) or not Context.isBusy(TargetPlayer) then
				return
			end
			Context.selectPet(TargetPlayer, nil)
			const CurrentProjection = Context.projections[TargetPlayer]
			if CurrentProjection then
				CurrentProjection.inventory:SetAttribute("SelectedPetId", nil)
			end
		end

		Watcher:Add(TargetPlayer:GetAttributeChangedSignal("NestCaptureState"):Connect(CancelBusySelection))
		Watcher:Add(TargetPlayer:GetAttributeChangedSignal("UiRunPhase"):Connect(CancelBusySelection))
		Watcher:Add(TargetPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(function()
			if not WatcherStopped then
				Context.reconcile(TargetPlayer, nil)
			end
		end))

		const CharacterOwner = Janitor.new()
		Watcher:Add(CharacterOwner)
		const function OnCharacterAdded(Character: Model)
			CharacterOwner:Cleanup()
			const function Restore()
				if not WatcherStopped and TargetPlayer.Character == Character then
					Context.restoreFusion(TargetPlayer, nil)
					Context.restoreApex(TargetPlayer)
				end
			end
			CharacterOwner:Add(Character.ChildAdded:Connect(Restore))
			CharacterOwner:Add(Character.AncestryChanged:Connect(Restore))
			Restore()
		end

		Watcher:Add(TargetPlayer.CharacterAdded:Connect(OnCharacterAdded))
		Watcher:Add(TargetPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(function()
			if not WatcherStopped then
				Context.restoreFusion(TargetPlayer, nil)
				Context.restoreApex(TargetPlayer)
			end
		end))
		for _, AttrName: string in { "UiRunPhase", "NestCaptureState" } do
			Watcher:Add(TargetPlayer:GetAttributeChangedSignal(AttrName):Connect(function()
				if not WatcherStopped then
					task.defer(Context.restoreApex, TargetPlayer)
				end
			end))
		end
		Watcher:Add(TargetPlayer:GetPropertyChangedSignal("RespawnLocation"):Connect(function()
			if not WatcherStopped then
				Context.reconcile(TargetPlayer, nil)
			end
		end))

		if TargetPlayer.Character then
			OnCharacterAdded(TargetPlayer.Character)
		end
		Context.reconcile(TargetPlayer, nil)
	end

	Players.PlayerAdded:Connect(Watch)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		const Watcher = Watchers[LeavingPlayer]
		Watchers[LeavingPlayer] = nil
		if Watcher then
			Watcher:Destroy()
		end
		Context.clearPlayer(LeavingPlayer)
	end)
	for _, ExistingPlayer: Player in Players:GetPlayers() do
		Watch(ExistingPlayer)
	end

	for Berth = 1, Berths.stationCount do
		const World = Berths.worldOf(Berth)
		if not World then
			continue
		end
		const function PatchChanged(Child: Instance)
			if Child.Name ~= "GrowPatch" then
				return
			end
			task.defer(function()
				for _, ConnectedPlayer: Player in Players:GetPlayers() do
					if Berths.berthOf(ConnectedPlayer) == Berth then
						Context.reconcile(ConnectedPlayer, nil)
					end
				end
			end)
		end
		World.plate.ChildAdded:Connect(PatchChanged)
		World.plate.ChildRemoved:Connect(PatchChanged)
	end
end

return EggPetsWatcherHelper
