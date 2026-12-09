--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))

-- Configs --
export type PetRecord = {
	saved: { [Instance]: any },
	enabled: { [Instance]: boolean },
	owned: any,
}

-- Tables --
const PlayerSettingsPetHelper = {}

-- Local Functions --
const function RestoreVisualInstance(Target: Instance, SavedValue: any)
	const IsBeamOrParticle = Target:IsA("ParticleEmitter") or Target:IsA("Trail") or Target:IsA("Beam")
	if Target:IsA("BasePart") and type(SavedValue) == "number" then
		Target.LocalTransparencyModifier = SavedValue
	elseif IsBeamOrParticle and typeof(SavedValue) == "NumberSequence" then
		const Effect = Target :: ParticleEmitter | Trail | Beam
		Effect.Transparency = SavedValue
	elseif type(SavedValue) == "boolean" then
		if Target:IsA("Highlight") then
			Target.Enabled = SavedValue
		elseif Target:IsA("BillboardGui") then
			Target.Enabled = SavedValue
		elseif Target:IsA("SurfaceGui") then
			Target.Enabled = SavedValue
		end
	end
end

const function SetEffectEnabled(Target: Instance, EnabledValue: boolean)
	if Target:IsA("ParticleEmitter") then
		Target.Enabled = EnabledValue
	elseif Target:IsA("Trail") then
		Target.Enabled = EnabledValue
	elseif Target:IsA("Beam") then
		Target.Enabled = EnabledValue
	end
end

const function HideVisualInstance(Target: Instance, Record: PetRecord)
	if Record.saved[Target] ~= nil then
		return
	end
	if Target:IsA("BasePart") then
		Record.saved[Target] = Target.LocalTransparencyModifier
		Target.LocalTransparencyModifier = 1
	elseif Target:IsA("ParticleEmitter") or Target:IsA("Trail") or Target:IsA("Beam") then
		const Effect = Target :: ParticleEmitter | Trail | Beam
		Record.saved[Target] = Effect.Transparency
		Effect.Transparency = NumberSequence.new(1)
		Record.enabled[Target] = Effect.Enabled
		Effect.Enabled = false
	elseif Target:IsA("Highlight") then
		Record.saved[Target] = Target.Enabled
		Target.Enabled = false
	elseif Target:IsA("BillboardGui") then
		Record.saved[Target] = Target.Enabled
		Target.Enabled = false
	elseif Target:IsA("SurfaceGui") then
		Record.saved[Target] = Target.Enabled
		Target.Enabled = false
	end
end

-- Functions --

-- ============================================================================
-- 1. PET VISUAL HIDING & RESTORATION
-- ============================================================================

--[=[
	Restores all saved descendant transparencies and Enabled flags for a hidden PetRecord.
	@param record Target PetRecord.
]=]
function PlayerSettingsPetHelper.restorePetVisuals(record: PetRecord)
	for SavedInstance, SavedValue: any in pairs(record.saved) do
		RestoreVisualInstance(SavedInstance, SavedValue)
	end
	for SavedInstance, WasEnabled: boolean in pairs(record.enabled) do
		SetEffectEnabled(SavedInstance, WasEnabled)
	end
	table.clear(record.enabled)
	table.clear(record.saved)
end

--[=[
	Mounts workspace pet visibility filtering bound to ownPetsAtom and otherPetsAtom.
	@param cleanup Owning Janitor.
	@param ownPetsAtom Charm atom for own pet visibility.
	@param otherPetsAtom Charm atom for other players' pet visibility.
	@return Tracked Pets map plus BindPet and RemovePet handlers.
]=]
function PlayerSettingsPetHelper.createPetFilter(
	cleanup: any,
	ownPetsAtom: any,
	otherPetsAtom: any
): ({ [Model]: PetRecord }, (Candidate: Instance) -> (), (Candidate: Instance) -> ())
	const Pets = {} :: { [Model]: PetRecord }

	const function UpdatePet(PetModel: Model, Record: PetRecord)
		const IsOwn = PetModel:GetAttribute("OwnerUserId") == Players.LocalPlayer.UserId
		const VisualMode = PetModel:GetAttribute("VisualMode")
		const IsAllowed = if IsOwn then ownPetsAtom() else otherPetsAtom()
		const IsHidden = (VisualMode == "Roaming" or VisualMode == "Companion") and not IsAllowed
		if not IsHidden then
			PlayerSettingsPetHelper.restorePetVisuals(Record)
		else
			for _, Descendant: Instance in ipairs(PetModel:GetDescendants()) do
				HideVisualInstance(Descendant, Record)
			end
		end
		PetModel:SetAttribute("PetVisualHidden", IsHidden)
	end

	const function RemovePet(Candidate: Instance)
		if not Candidate:IsA("Model") then
			return
		end
		const Record = Pets[Candidate]
		if not Record then
			return
		end
		Pets[Candidate] = nil
		cleanup:Remove(Candidate)
		Candidate:SetAttribute("PetVisualHidden", nil)
		PlayerSettingsPetHelper.restorePetVisuals(Record)
	end

	const function BindPet(Candidate: Instance)
		if not Candidate:IsA("Model") or Pets[Candidate] or type(Candidate:GetAttribute("PetId")) ~= "string" then
			return
		end
		const ParentContainer = Candidate.Parent
		const IsStationPet = ParentContainer ~= nil and string.match(ParentContainer.Name, "^PlayerPlate[1-6]$") ~= nil
		const IsCompanionPet = ParentContainer == Workspace and Candidate:GetAttribute("VisualMode") == "Companion"
		if not IsStationPet and not IsCompanionPet then
			return
		end

		const Owned = Janitor.new()
		const Record: PetRecord = { saved = {}, enabled = {}, owned = Owned }
		Pets[Candidate] = Record
		cleanup:Add(Owned, "Destroy", Candidate)
		Owned:Add(Candidate:GetAttributeChangedSignal("VisualMode"):Connect(function()
			UpdatePet(Candidate, Record)
		end))
		Owned:Add(Candidate.DescendantAdded:Connect(function(Added: Instance)
			if Candidate:GetAttribute("PetVisualHidden") == true then
				HideVisualInstance(Added, Record)
			end
		end))
		Owned:Add(Candidate.DescendantRemoving:Connect(function(Removed: Instance)
			const SavedValue = Record.saved[Removed]
			if SavedValue ~= nil then
				RestoreVisualInstance(Removed, SavedValue)
				Record.saved[Removed] = nil
			end
			const SavedEnabled = Record.enabled[Removed]
			if SavedEnabled ~= nil then
				SetEffectEnabled(Removed, SavedEnabled)
				Record.enabled[Removed] = nil
			end
		end))
		Owned:Add(Candidate.Destroying:Connect(function()
			RemovePet(Candidate)
		end))
		UpdatePet(Candidate, Record)
	end

	for _, IsTargetOwn: boolean in ipairs({ true, false }) do
		const Atom = if IsTargetOwn then ownPetsAtom else otherPetsAtom
		cleanup:Add(
			Charm.subscribe(Atom, function()
				const LocalUserId = Players.LocalPlayer.UserId
				for PetModel, Record: PetRecord in pairs(Pets) do
					if (PetModel:GetAttribute("OwnerUserId") == LocalUserId) == IsTargetOwn then
						UpdatePet(PetModel, Record)
					end
				end
			end),
			true
		)
	end

	return Pets, BindPet, RemovePet
end

return PlayerSettingsPetHelper
