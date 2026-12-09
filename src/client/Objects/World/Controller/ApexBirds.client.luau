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
const ApexBirdAnimations = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdAnimations)
const ApexBirdRoute = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdRoute)
const ApexBirdRules = require(ReplicatedStorage.Shared.Utilities.ApexBirds.Core.ApexBirdRules)
const ApexBirdsRecordHelper = require(script.Parent.ApexBirdsRecordHelper)
const ApexBirdsVisualHelper = require(script.Parent.ApexBirdsVisualHelper)

-- Configs --
const BIRD_SCALE = ApexBirdsVisualHelper.SCALE
const VISIBILITY_RANGE = ApexBirdsVisualHelper.RANGE
const TALON_BONES = { "Leg_L", "Leg_R" }

-- Variables --
local Stopped = false
local Prepared = false
local TutorialEnabled = LocalPlayer:GetAttribute("HasReturnedApexEgg") == false
local SourceFolder: Instance? = nil
local SourceLifetime: any = nil
local TemplatesBank: Instance? = nil
local NextVisibilityAt = 0

-- Tables --
const Cleanup = Janitor.new()
const Records = {} :: { [Instance]: ApexBirdsVisualHelper.Record }
const Routes = {} :: { [number]: ApexBirdRoute.Route }

const BirdsFolder = Instance.new("Folder")
BirdsFolder.Name = "LocalApexBirds"
BirdsFolder.Parent = Workspace
Cleanup:Add(BirdsFolder)

-- Local Functions --
const function IsStopped(): boolean
	return Stopped
end

const function BindSourceFolder(Candidate: Instance)
	if
		Stopped
		or Candidate.Parent ~= ReplicatedStorage
		or Candidate.Name ~= "ApexBirds"
		or not Candidate:IsA("Folder")
		or SourceFolder == Candidate
	then
		return
	end

	Cleanup:Remove("SourceFolder")
	const Scope = Janitor.new()
	SourceFolder = Candidate
	SourceLifetime = Scope
	Cleanup:Add(Scope, "Destroy", "SourceFolder")
	Scope:Add(function()
		if SourceFolder == Candidate then
			SourceFolder = nil
			SourceLifetime = nil
		end
	end, true)

	const function AddChild(Source: Instance)
		ApexBirdsRecordHelper.AddSourceRecord(Source, SourceFolder, SourceLifetime, Records, Routes, IsStopped)
	end

	Scope:Add(Candidate.ChildAdded:Connect(AddChild), "Disconnect")
	Scope:Add(
		Candidate.ChildRemoved:Connect(function(Source: Instance)
			Scope:Remove(Source)
		end),
		"Disconnect"
	)
	for _, Source: Instance in Candidate:GetChildren() do
		AddChild(Source)
	end
end

-- ============================================================================
-- 1. LIFECYCLE, TEMPLATE PRELOAD & APEX BIRD FLIGHT RENDER LOOP
-- ============================================================================

Cleanup:Add(function()
	Stopped = true
end, true)

Cleanup:Add(
	LocalPlayer:GetAttributeChangedSignal("HasReturnedApexEgg"):Connect(function()
		TutorialEnabled = LocalPlayer:GetAttribute("HasReturnedApexEgg") == false
		if not TutorialEnabled then
			for _, BirdRecord: ApexBirdsVisualHelper.Record in Records do
				const CurrentVisual = BirdRecord.visual
				if CurrentVisual and CurrentVisual.tutorial then
					CurrentVisual.tutorial.gui:Destroy()
					CurrentVisual.tutorial = nil
				end
			end
		end
	end),
	"Disconnect"
)

Cleanup:Add(
	task.defer(function()
		ApexBirdsRecordHelper.WarmTemplates(function(ResolvedBank: Instance)
			TemplatesBank = ResolvedBank
		end, IsStopped)
	end),
	true
)

Cleanup:Add(
	task.defer(function()
		ApexBirdsRecordHelper.PrepareAnimations(IsStopped, function()
			Prepared = true
		end)
	end),
	true
)

Cleanup:Add(ReplicatedStorage.ChildAdded:Connect(BindSourceFolder), "Disconnect")
Cleanup:Add(
	ReplicatedStorage.ChildRemoved:Connect(function(Candidate: Instance)
		if Candidate == SourceFolder then
			Cleanup:Remove("SourceFolder")
		end
	end),
	"Disconnect"
)

const ExistingSourceFolder = ReplicatedStorage:FindFirstChild("ApexBirds")
if ExistingSourceFolder then
	BindSourceFolder(ExistingSourceFolder)
end

Cleanup:Add(
	RunService.RenderStepped:Connect(function()
		if not Prepared then
			return
		end
		const Now = Workspace:GetServerTimeNow()
		const CurrentCamera = Workspace.CurrentCamera
		if not CurrentCamera then
			return
		end

		const VisibilityDue = Now >= NextVisibilityAt
		if VisibilityDue then
			NextVisibilityAt = Now + 0.2
		end

		const TutorialWidth = math.min(300, CurrentCamera.ViewportSize.X * 0.7)
		const TutorialBounce = -8 - (math.sin(Now * 4.5) + 1) * 5
		const RunPhase = LocalPlayer:GetAttribute("UiRunPhase")
		const TutorialVisible = TutorialEnabled
			and (RunPhase == "readied" or RunPhase == "sliding" or RunPhase == "gliding")
		local CreatedThisFrame = false

		for _, BirdRecord: ApexBirdsVisualHelper.Record in Records do
			if BirdRecord.dirty then
				ApexBirdsRecordHelper.RefreshRecord(BirdRecord)
			end

			const Elapsed = Now - BirdRecord.startedAt
			const IsActive = BirdRecord.state == "Active"
			const CaughtAge = if BirdRecord.caughtAt then Now - BirdRecord.caughtAt else math.huge
			const IsPresent = IsActive or (BirdRecord.state == "Claimed" and CaughtAge < 2.8)
			if not IsPresent then
				BirdRecord.cleanup:Remove("Visual")
				BirdRecord.visual = nil
				continue
			end

			const RouteElapsed = Elapsed + BirdRecord.routeOffsetSeconds
			const Position = ApexBirdRoute.position(BirdRecord.route, RouteElapsed)
			const Offset = Position - CurrentCamera.CFrame.Position
			const Distance = math.sqrt(Offset.X * Offset.X + Offset.Z * Offset.Z)

			if VisibilityDue and Distance > VISIBILITY_RANGE then
				BirdRecord.cleanup:Remove("Visual")
				BirdRecord.visual = nil
			end
			if Distance <= VISIBILITY_RANGE and not BirdRecord.visual and not CreatedThisFrame then
				BirdRecord.visual = ApexBirdsVisualHelper.CreateVisual(BirdRecord, BirdsFolder, TemplatesBank)
				CreatedThisFrame = BirdRecord.visual ~= nil
			end

			const CurrentVisual = BirdRecord.visual
			if not CurrentVisual then
				continue
			end

			if TutorialVisible and IsActive and Distance <= VISIBILITY_RANGE then
				const TutorialObj = CurrentVisual.tutorial or ApexBirdsVisualHelper.CreateTutorial(CurrentVisual.carrier)
				CurrentVisual.tutorial = TutorialObj
				if TutorialObj.gui.Size.X.Offset ~= TutorialWidth then
					TutorialObj.gui.Size = UDim2.fromOffset(TutorialWidth, TutorialWidth / 2)
				end
				TutorialObj.arrow.Position = UDim2.new(0.5, 0, 1, TutorialBounce)
			elseif CurrentVisual.tutorial then
				CurrentVisual.tutorial.gui:Destroy()
				CurrentVisual.tutorial = nil
			end

			const SpeciesName = ApexBirdRules.Zones[BirdRecord.zone].bird
			const AnimData = ApexBirdAnimations[SpeciesName]
			local BirdFrame = ApexBirdRoute.frame(BirdRecord.route, RouteElapsed)
			ApexBirdsVisualHelper.ApplyPose(CurrentVisual, AnimData, "CarryFlight", Elapsed * 2.5, 1)

			if IsActive then
				const Glance = Elapsed % 12 - 8
				const LookBackDuration: number = AnimData.clips.LookBack.duration
				if Glance >= 0 and Glance <= LookBackDuration then
					const Blend = math.clamp(math.min(Glance, LookBackDuration - Glance) / 0.12, 0, 1)
					ApexBirdsVisualHelper.ApplyPose(CurrentVisual, AnimData, "LookBack", Glance, Blend)
				end
			else
				ApexBirdsVisualHelper.TriggerEggRelease(CurrentVisual, CaughtAge)
				if CaughtAge <= 1.25 then
					ApexBirdsVisualHelper.ApplyPose(
						CurrentVisual,
						AnimData,
						"ReleaseSurprise",
						CaughtAge,
						math.clamp(CaughtAge / 0.12, 0, 1)
					)
				else
					const DepartureElapsed = CaughtAge - 1.25
					ApexBirdsVisualHelper.ApplyPose(
						CurrentVisual,
						AnimData,
						"Departure",
						DepartureElapsed,
						math.clamp(DepartureElapsed / 0.12, 0, 1)
					)
					BirdFrame += Vector3.new(0, DepartureElapsed * DepartureElapsed * 28, 0)
				end
			end

			CurrentVisual.bird:PivotTo(BirdFrame * AnimData.facingCorrection)
			CurrentVisual.carrier.CFrame = CFrame.new(Position) * CFrame.Angles(0, Elapsed * 0.16, 0)

			if IsActive then
				local FeetCenter = Vector3.zero
				for _, LegName: string in TALON_BONES do
					const TalonOffset = Vector3.new(table.unpack(AnimData.talonOffsets[LegName])) * BIRD_SCALE
					FeetCenter += CurrentVisual.bones[LegName].TransformedWorldCFrame:PointToWorldSpace(TalonOffset) / 2
				end
				const Heading = Vector3.new(BirdFrame.LookVector.X, 0, BirdFrame.LookVector.Z).Unit
				const EggCenter = FeetCenter - Vector3.new(0, CurrentVisual.eggSize.Y / 2 + 0.15, 0)
				CurrentVisual.egg:PivotTo(CFrame.lookAt(EggCenter, EggCenter + Heading))
			end

			const DistanceFade = math.clamp((Distance - VISIBILITY_RANGE + 700) / 700, 0, 1)
			const DepartureFade = if IsActive then 0 else math.clamp((CaughtAge - 2.1) / 0.7, 0, 1)
			const Fade = math.max(DistanceFade, DepartureFade)
			if not CurrentVisual.lastFade or math.abs(Fade - CurrentVisual.lastFade) > 0.015 then
				for _, Part: BasePart in CurrentVisual.parts do
					Part.LocalTransparencyModifier = Fade
				end
				CurrentVisual.lastFade = Fade
			end

			const BeamFade = math.max(Fade, math.clamp((Distance - 600) / 1400, 0, 1) * 0.8)
			if not CurrentVisual.lastBeamFade or math.abs(BeamFade - CurrentVisual.lastBeamFade) > 0.015 then
				for _, WindBeam: Beam in CurrentVisual.beams do
					WindBeam.LocalTransparencyModifier = BeamFade
				end
				CurrentVisual.lastBeamFade = BeamFade
			end
		end
	end),
	"Disconnect"
)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
