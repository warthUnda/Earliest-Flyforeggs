--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const StationVisibilityHelper = require(script.Parent.StationVisibilityHelper)

-- Configs --
export type DressingController = {
	RefreshDressing: () -> (),
	BindDressing: (Candidate: Instance) -> (),
}

-- Tables --
const StationDressingHelper = {}

-- Local Functions --
const function MakeInstanceInert(TargetInstance: Instance)
	if not TargetInstance:IsA("BasePart") then
		return
	end
	TargetInstance.Anchored = true
	TargetInstance.CanCollide = false
	TargetInstance.CanTouch = false
	TargetInstance.CanQuery = false
end

-- Functions --
-- ============================================================================
-- 1. LOCAL STATION DRESSING CONTROLLER
-- ============================================================================

--[=[
	Creates the local station dressing cloner that mirrors `ReplicatedStorage.StationDressing` onto the player's plate.

	@param LocalPlayer The local `Player`.
	@param Cleanup Root `Janitor` owning the `LocalStationDressing` folder.
	@param Stations Live map of tracked station plates.
	@return A `DressingController` exposing `RefreshDressing` and `BindDressing`.
]=]
function StationDressingHelper.CreateDressingController(
	LocalPlayer: Player,
	Cleanup: any,
	Stations: { [Instance]: StationVisibilityHelper.StationRecord }
): DressingController
	const DressingFolder = Instance.new("Folder")
	DressingFolder.Name = "LocalStationDressing"
	DressingFolder.Parent = Workspace
	Cleanup:Add(DressingFolder)

	local DressingBank: Folder? = nil
	local DressedPlate: BasePart? = nil
	const DressingClones = {} :: { [Instance]: Instance }

	const function RefreshDressing()
		if DressingFolder.Parent ~= Workspace then
			return
		end

		local OwnedPlate: BasePart? = nil
		for CandidatePlate in Stations do
			if CandidatePlate:IsA("BasePart") and StationVisibilityHelper.IsOwnedPlate(LocalPlayer, CandidatePlate) then
				OwnedPlate = CandidatePlate
				break
			end
		end

		if OwnedPlate ~= DressedPlate then
			DressingFolder:ClearAllChildren()
			table.clear(DressingClones)
			DressedPlate = OwnedPlate
		end

		const ActiveBank = DressingBank
		const OriginCFrame = ActiveBank and ActiveBank:GetAttribute("OriginCFrame")
		if not OwnedPlate or not ActiveBank or typeof(OriginCFrame) ~= "CFrame" then
			return
		end

		for _, Template: Instance in ipairs(ActiveBank:GetChildren()) do
			if DressingClones[Template] or not (Template:IsA("Model") or Template:IsA("BasePart")) then
				continue
			end
			const ClonePv = Template:Clone()
			MakeInstanceInert(ClonePv)
			for _, Descendant: Instance in ipairs(ClonePv:GetDescendants()) do
				MakeInstanceInert(Descendant)
			end
			ClonePv:PivotTo(OwnedPlate.CFrame * OriginCFrame:ToObjectSpace(Template:GetPivot()))
			const CloneInstance: Instance = ClonePv
			CloneInstance.Parent = DressingFolder
			DressingClones[Template] = CloneInstance
		end
	end

	const function BindDressing(Candidate: Instance)
		if Candidate.Name ~= "StationDressing" or not Candidate:IsA("Folder") or Candidate == DressingBank then
			return
		end

		Cleanup:Remove("DressingBank")
		DressingFolder:ClearAllChildren()
		table.clear(DressingClones)
		DressingBank = Candidate

		const BankScope = Janitor.new()
		Cleanup:Add(BankScope, "Destroy", "DressingBank")
		const PendingTemplates = {} :: { [Instance]: boolean }
		local IsRefreshQueued = false

		const function OnTemplateDescendantChanged(ChangedInstance: Instance)
			local RootTemplate = ChangedInstance
			while RootTemplate.Parent and RootTemplate.Parent ~= Candidate do
				RootTemplate = RootTemplate.Parent
			end
			if RootTemplate.Parent ~= Candidate then
				return
			end
			PendingTemplates[RootTemplate] = true
			if IsRefreshQueued then
				return
			end
			IsRefreshQueued = true
			task.defer(function()
				IsRefreshQueued = false
				if
					DressingBank ~= Candidate
					or Candidate.Parent ~= ReplicatedStorage
					or DressingFolder.Parent ~= Workspace
				then
					return
				end
				for ChangedTemplate in PendingTemplates do
					const ExistingClone = DressingClones[ChangedTemplate]
					if ExistingClone then
						ExistingClone:Destroy()
						DressingClones[ChangedTemplate] = nil
					end
				end
				table.clear(PendingTemplates)
				RefreshDressing()
			end)
		end

		BankScope:Add(Candidate.DescendantAdded:Connect(OnTemplateDescendantChanged))
		BankScope:Add(Candidate.DescendantRemoving:Connect(OnTemplateDescendantChanged))
		BankScope:Add(Candidate.ChildAdded:Connect(RefreshDressing))
		BankScope:Add(Candidate.ChildRemoved:Connect(function(RemovedTemplate: Instance)
			const ExistingClone = DressingClones[RemovedTemplate]
			if ExistingClone then
				ExistingClone:Destroy()
				DressingClones[RemovedTemplate] = nil
			end
		end))
		BankScope:Add(Candidate:GetAttributeChangedSignal("OriginCFrame"):Connect(function()
			DressingFolder:ClearAllChildren()
			table.clear(DressingClones)
			RefreshDressing()
		end))
		BankScope:Add(Candidate.AncestryChanged:Connect(function()
			if Candidate.Parent ~= ReplicatedStorage then
				DressingBank = nil
				DressingFolder:ClearAllChildren()
				table.clear(DressingClones)
				Cleanup:Remove("DressingBank")
			end
		end))
		RefreshDressing()
	end

	return {
		RefreshDressing = RefreshDressing,
		BindDressing = BindDressing,
	}
end

return StationDressingHelper
