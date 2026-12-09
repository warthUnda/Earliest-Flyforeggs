--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const SoundService = game:GetService("SoundService") :: SoundService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Charm = require(Packages:WaitForChild("Charm"))
const Janitor = require(Packages:WaitForChild("Janitor"))
const PlayerSettingsPetHelper = require(script.Parent:WaitForChild("PlayerSettingsPetHelper"))

-- Configs --
export type SettingsAtoms = {
	music: any,
	sfx: any,
	ownPets: any,
	otherPets: any,
}

export type SoundChannels = {
	music: SoundGroup,
	sfx: SoundGroup,
}

export type SoundRecord = {
	group: SoundGroup?,
	owned: any,
}

export type GroupRecord = {
	parent: Instance?,
}

export type PetRecord = PlayerSettingsPetHelper.PetRecord

export type MediaContext = {
	channels: SoundChannels,
	originalGroups: { [SoundGroup]: GroupRecord },
	sounds: { [Sound]: SoundRecord },
	pets: { [Model]: PetRecord },
}

-- Tables --
const PlayerSettingsMediaHelper = {}

-- Local Functions --
const function IsMusicInstance(Target: Instance): boolean
	const Category = Target:GetAttribute("AudioCategory")
	if type(Category) == "string" then
		return string.lower(Category) == "music"
	end
	if Target:GetAttribute("Music") == true then
		return true
	end
	const LowerName = string.lower(Target.Name)
	return string.find(LowerName, "music", 1, true) ~= nil
		or string.find(LowerName, "bgm", 1, true) ~= nil
		or string.find(LowerName, "soundtrack", 1, true) ~= nil
end

-- Functions --

-- ============================================================================
-- 1. AUDIO ROUTING & PET VISIBILITY WATCHERS
-- ============================================================================

--[=[
	Creates SoundGroup mixers and binds workspace/SoundService/PlayerGui watchers for audio and pet visibility.
	@param playerGui Target PlayerGui container.
	@param cleanup Owning Janitor.
	@param state Charm settings atoms.
	@return MediaContext holding tracked channels, sounds, groups, and pet records.
]=]
function PlayerSettingsMediaHelper.mountMedia(
	playerGui: PlayerGui,
	cleanup: any,
	state: SettingsAtoms
): MediaContext
	const MusicGroup = Instance.new("SoundGroup")
	MusicGroup.Name, MusicGroup.Volume, MusicGroup.Parent = "PlayerSettingsMusic", state.music(), SoundService

	const SfxGroup = Instance.new("SoundGroup")
	SfxGroup.Name, SfxGroup.Volume, SfxGroup.Parent = "PlayerSettingsSFX", state.sfx(), SoundService

	cleanup:Add(
		Charm.subscribe(state.music, function(Volume: number)
			MusicGroup.Volume = Volume
		end),
		true
	)
	cleanup:Add(
		Charm.subscribe(state.sfx, function(Volume: number)
			SfxGroup.Volume = Volume
		end),
		true
	)

	const Channels: SoundChannels = { music = MusicGroup, sfx = SfxGroup }
	const OriginalGroups = {} :: { [SoundGroup]: GroupRecord }
	const Sounds = {} :: { [Sound]: SoundRecord }
	const Pets, BindPet, RemovePet = PlayerSettingsPetHelper.createPetFilter(cleanup, state.ownPets, state.otherPets)

	const function RemoveSound(Target: Instance)
		if not Target:IsA("Sound") then
			return
		end
		const Record = Sounds[Target]
		if not Record then
			return
		end
		Sounds[Target] = nil
		cleanup:Remove(Target)
		if Target.SoundGroup == Channels.music or Target.SoundGroup == Channels.sfx then
			Target.SoundGroup = Record.group
		end
	end

	const function RouteSound(TargetSound: Sound)
		local Group = TargetSound.SoundGroup
		if Group == Channels.music or Group == Channels.sfx then
			return
		end
		if not Group then
			TargetSound.SoundGroup = if IsMusicInstance(TargetSound) then Channels.music else Channels.sfx
			return
		end
		while Group.Parent and Group.Parent:IsA("SoundGroup") do
			if Group.Parent == Channels.music or Group.Parent == Channels.sfx then
				return
			end
			Group = Group.Parent :: SoundGroup
		end
		const RootGroup = Group
		if not OriginalGroups[RootGroup] then
			OriginalGroups[RootGroup] = { parent = RootGroup.Parent }
			cleanup:Add(RootGroup.Destroying:Connect(function()
				OriginalGroups[RootGroup] = nil
			end))
			RootGroup.Parent = if IsMusicInstance(RootGroup) then Channels.music else Channels.sfx
		end
	end

	const function BindSound(Candidate: Instance)
		if not Candidate:IsA("Sound") or Sounds[Candidate] then
			return
		end
		const Owned = Janitor.new()
		const Record: SoundRecord = { group = Candidate.SoundGroup, owned = Owned }
		Sounds[Candidate] = Record
		cleanup:Add(Owned, "Destroy", Candidate)
		Owned:Add(Candidate:GetPropertyChangedSignal("SoundGroup"):Connect(function()
			if Candidate.SoundGroup ~= Channels.music and Candidate.SoundGroup ~= Channels.sfx then
				Record.group = Candidate.SoundGroup
				RouteSound(Candidate)
			end
		end))
		Owned:Add(Candidate.Destroying:Connect(function()
			RemoveSound(Candidate)
		end))
		RouteSound(Candidate)
	end

	const Roots = { Workspace :: Instance, SoundService :: Instance, playerGui :: Instance }
	for _, Root: Instance in ipairs(Roots) do
		const IsWorkspace = Root == Workspace
		for _, Descendant: Instance in ipairs(Root:GetDescendants()) do
			BindSound(Descendant)
			if IsWorkspace then
				BindPet(Descendant)
			end
		end
		cleanup:Add(Root.DescendantAdded:Connect(function(Added: Instance)
			BindSound(Added)
			if IsWorkspace then
				BindPet(Added)
			end
		end))
		cleanup:Add(Root.DescendantRemoving:Connect(function(Removed: Instance)
			RemoveSound(Removed)
			if IsWorkspace then
				RemovePet(Removed)
			end
		end))
	end

	return {
		channels = Channels,
		originalGroups = OriginalGroups,
		sounds = Sounds,
		pets = Pets,
	}
end

--[=[
	Restores all routed SoundGroups, Pet local transparencies, and destroys settings mixer channels.
	@param context MediaContext returned by mountMedia.
]=]
function PlayerSettingsMediaHelper.teardownMedia(context: MediaContext)
	for TargetSound, Record: SoundRecord in pairs(context.sounds) do
		if TargetSound.SoundGroup == context.channels.music or TargetSound.SoundGroup == context.channels.sfx then
			TargetSound.SoundGroup = Record.group
		end
	end
	for Group, Record: GroupRecord in pairs(context.originalGroups) do
		if Group.Parent == context.channels.music or Group.Parent == context.channels.sfx then
			Group.Parent = Record.parent
		end
	end
	for PetModel, Record: PetRecord in pairs(context.pets) do
		PetModel:SetAttribute("PetVisualHidden", nil)
		PlayerSettingsPetHelper.restorePetVisuals(Record)
	end
	context.channels.music:Destroy()
	context.channels.sfx:Destroy()
end

return PlayerSettingsMediaHelper
