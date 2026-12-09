--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const SystemsConfigs = require(ReplicatedStorage.Shared.SystemsConfigs)
const DistantEggsHelper = require(script.Parent.DistantEggsHelper)

-- Configs --
const BOSSES_ENABLED = SystemsConfigs.CourseLayout.BossesEnabled
const MAX_VISIBLE = 30
const MAX_NEW_PER_FRAME = 2
const UPDATE_SECONDS = 0.2

-- Variables --
local Stopped = false

-- Tables --
const Cleanup = Janitor.new()
const ActivePreviews = {} :: { [string]: DistantEggsHelper.Preview }
const ActiveHalos = {} :: { [string]: DistantEggsHelper.Halo }

const PreviewsFolder = Instance.new("Folder")
PreviewsFolder.Name = "LocalDistantEggs"
PreviewsFolder.Parent = Workspace

-- ============================================================================
-- 1. DISTANT EGG HALO & PREVIEW RECONCILIATION LOOP
-- ============================================================================

Cleanup:Add(function()
	Stopped = true
	for _, HaloEntry: DistantEggsHelper.Halo in ActiveHalos do
		HaloEntry.anchor:Destroy()
	end
	table.clear(ActiveHalos)
	table.clear(ActivePreviews)
	PreviewsFolder:Destroy()
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

while not Stopped do
	if BOSSES_ENABLED then
		DistantEggsHelper.RefreshLockedGates()
	end

	const CurrentCamera = Workspace.CurrentCamera
	const Wanted = {} :: { [string]: DistantEggsHelper.Candidate }
	const WantedHalos = {} :: { [string]: DistantEggsHelper.Candidate }
	const WantedOrder = {} :: { DistantEggsHelper.Candidate }
	local WorldEggs = {} :: { [string]: DistantEggsHelper.WorldEgg }

	if CurrentCamera and LocalPlayer.Character then
		const Candidates = {} :: { DistantEggsHelper.Candidate }
		for _, Record: Instance in DistantEggsHelper.DistantRecordsFolder:GetChildren() do
			const CandidateEntry = DistantEggsHelper.CandidateFor(Record, CurrentCamera)
			if CandidateEntry then
				WantedHalos[Record.Name] = CandidateEntry
			end
		end
		if next(WantedHalos) ~= nil then
			WorldEggs = DistantEggsHelper.CompleteWorldEggs(WantedHalos)
			for _, CandidateEntry: DistantEggsHelper.Candidate in WantedHalos do
				if not DistantEggsHelper.HasWorldEgg(CandidateEntry, WorldEggs) then
					table.insert(Candidates, CandidateEntry)
				end
			end
		end
		table.sort(Candidates, function(Left: DistantEggsHelper.Candidate, Right: DistantEggsHelper.Candidate): boolean
			return Left.distance < Right.distance
		end)
		for Index = 1, math.min(MAX_VISIBLE, #Candidates) do
			const Selected = Candidates[Index]
			Wanted[Selected.record.Name] = Selected
			table.insert(WantedOrder, Selected)
		end
	end

	for Id: string, HaloEntry: DistantEggsHelper.Halo in ActiveHalos do
		const CandidateEntry = WantedHalos[Id]
		if not CandidateEntry or CandidateEntry.record ~= HaloEntry.record or CandidateEntry.generation ~= HaloEntry.generation then
			HaloEntry.anchor:Destroy()
			ActiveHalos[Id] = nil
		end
	end

	for Id: string, CandidateEntry: DistantEggsHelper.Candidate in WantedHalos do
		const ExistingHalo = ActiveHalos[Id]
		if ExistingHalo then
			if ExistingHalo.anchor.WorldCFrame ~= CandidateEntry.frame then
				ExistingHalo.anchor.WorldCFrame = CandidateEntry.frame
			end
		else
			ActiveHalos[Id] = {
				anchor = DistantEggsHelper.CreateHalo(CandidateEntry),
				record = CandidateEntry.record,
				generation = CandidateEntry.generation,
			}
		end
	end

	for Id: string, PreviewEntry: DistantEggsHelper.Preview in ActivePreviews do
		const CandidateEntry = Wanted[Id]
		if not CandidateEntry or CandidateEntry.record ~= PreviewEntry.record or CandidateEntry.generation ~= PreviewEntry.generation then
			PreviewEntry.model:Destroy()
			ActivePreviews[Id] = nil
		end
	end

	local CreatedThisSlice = 0
	for _, CandidateEntry: DistantEggsHelper.Candidate in WantedOrder do
		if CreatedThisSlice >= MAX_NEW_PER_FRAME then
			RunService.RenderStepped:Wait()
			if Stopped then
				break
			end
			CreatedThisSlice = 0
			WorldEggs = DistantEggsHelper.CompleteWorldEggs(WantedHalos)
			for Id: string, PreviewEntry: DistantEggsHelper.Preview in ActivePreviews do
				const Current = DistantEggsHelper.CandidateFor(PreviewEntry.record, Workspace.CurrentCamera)
				if not Current or Current.generation ~= PreviewEntry.generation or DistantEggsHelper.HasWorldEgg(Current, WorldEggs) then
					PreviewEntry.model:Destroy()
					ActivePreviews[Id] = nil
				end
			end
			for Id: string, HaloEntry: DistantEggsHelper.Halo in ActiveHalos do
				const Current = DistantEggsHelper.CandidateFor(HaloEntry.record, Workspace.CurrentCamera)
				if not Current or Current.generation ~= HaloEntry.generation then
					HaloEntry.anchor:Destroy()
					ActiveHalos[Id] = nil
				elseif HaloEntry.anchor.WorldCFrame ~= Current.frame then
					HaloEntry.anchor.WorldCFrame = Current.frame
				end
			end
		end

		const Id = CandidateEntry.record.Name
		const Current = DistantEggsHelper.CandidateFor(CandidateEntry.record, Workspace.CurrentCamera)
		if not Current or Current.generation ~= CandidateEntry.generation or DistantEggsHelper.HasWorldEgg(Current, WorldEggs) then
			const ExistingPreview = ActivePreviews[Id]
			if ExistingPreview then
				ExistingPreview.model:Destroy()
				ActivePreviews[Id] = nil
			end
			continue
		end

		if not ActivePreviews[Id] then
			const PreviewModel = DistantEggsHelper.CreatePreview(Current, PreviewsFolder)
			ActivePreviews[Id] = {
				model = PreviewModel,
				record = Current.record,
				generation = Current.generation,
				rainbowTargets = nil,
			}
			CreatedThisSlice += 1
		end

		const ActiveEntry = ActivePreviews[Id]
		if ActiveEntry then
			DistantEggsHelper.StepRainbowPreview(ActiveEntry)
		end
	end

	task.wait(UPDATE_SECONDS)
end
