--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const NestGuidanceGeometryHelper = require(script.Parent.NestGuidanceGeometryHelper)
const NestGuidanceWorkerHelper = require(script.Parent.NestGuidanceWorkerHelper)

-- Configs --
const DEFAULT_PREVIEW_RADIUS = 450

-- Variables --
local Stopped = false

-- Tables --
const Cleanup = Janitor.new()
const VisibleGuides = {} :: { [Model]: NestGuidanceGeometryHelper.Guide }
const WatchedGeometryMap = {} :: { [BasePart]: NestGuidanceGeometryHelper.WatchedGeometry }
const HumanoidModels = {} :: { [Model]: NestGuidanceGeometryHelper.HumanoidClassification }

const GuidesFolder = Instance.new("Folder")
GuidesFolder.Name = "LocalNestCaptureRings"
GuidesFolder.Parent = Workspace

-- Local Functions --
const function IsStopped(): boolean
	return Stopped
end

const function OnGeometryChanged(Target: Instance)
	if Stopped or next(VisibleGuides) == nil then
		return
	end
	if
		Target:IsA("BasePart")
		and Target.CanCollide
		and not NestGuidanceGeometryHelper.IsIgnored(Target, GuidesFolder, HumanoidModels)
	then
		NestGuidanceGeometryHelper.InvalidateGeometry(Target.CFrame, Target.Size, Target, VisibleGuides)
	end
end

-- ============================================================================
-- 1. LIFECYCLE, CONTOUR WORKER & VISIBILITY RECONCILIATION
-- ============================================================================

Cleanup:Add(function()
	Stopped = true
	table.clear(VisibleGuides)
	for _, State: NestGuidanceGeometryHelper.WatchedGeometry in WatchedGeometryMap do
		for _, Connection: RBXScriptConnection in State.connections do
			Connection:Disconnect()
		end
	end
	for _, State: NestGuidanceGeometryHelper.HumanoidClassification in HumanoidModels do
		for _, Connection: RBXScriptConnection in State.connections do
			Connection:Disconnect()
		end
	end
	table.clear(WatchedGeometryMap)
	table.clear(HumanoidModels)
	GuidesFolder:Destroy()
end, true)

Cleanup:Add(Workspace.DescendantAdded:Connect(OnGeometryChanged), "Disconnect")
Cleanup:Add(Workspace.DescendantRemoving:Connect(OnGeometryChanged), "Disconnect")
Cleanup:Add(NestGuidanceWorkerHelper.SpawnWorker(GuidesFolder, VisibleGuides, IsStopped), true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

while not Stopped do
	const Character = LocalPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const NestsFolder = Workspace:FindFirstChild("SpawnedNests")
	const Keep = {} :: { [Model]: boolean }

	if Root and Root:IsA("BasePart") and NestsFolder then
		const PreviewAttr = NestsFolder:GetAttribute("PreviewRadius")
		const PreviewRadius = if type(PreviewAttr) == "number" then PreviewAttr else DEFAULT_PREVIEW_RADIUS
		const PrepareRadius = NestGuidanceGeometryHelper.PreparationRadius(Root, PreviewRadius)

		for _, Child: Instance in NestsFolder:GetChildren() do
			if
				not Child:IsA("Model")
				or Child:GetAttribute("Claimed") == true
				or Child:GetAttribute("Reserved") == true
			then
				continue
			end
			const Center = Child:GetAttribute("CaptureCenter")
			if typeof(Center) ~= "Vector3" then
				continue
			end
			const Distance = (Root.Position - Center).Magnitude
			if Distance >= PrepareRadius then
				continue
			end

			Keep[Child] = true
			local PendingGuide = VisibleGuides[Child]
			if PendingGuide and PendingGuide.center ~= Center then
				if PendingGuide.ring then
					PendingGuide.ring:Destroy()
				end
				PendingGuide = nil
			end
			if not PendingGuide then
				const CreatedGuide: NestGuidanceGeometryHelper.Guide = {
					ring = nil,
					center = Center,
					builtAt = 0,
					revision = 0,
					builtRevision = -1,
					shown = false,
					geometryChangedAt = 0,
					invalidationQueued = false,
					fadeRing = nil,
					fade = nil,
				}
				PendingGuide = CreatedGuide
				VisibleGuides[Child] = CreatedGuide
			end

			const ActiveGuide = PendingGuide :: NestGuidanceGeometryHelper.Guide
			const Fade = math.clamp((Distance - PreviewRadius + 60) / 60, 0, 1)
			const Shown = ActiveGuide.ring ~= nil and Distance < PreviewRadius
			if ActiveGuide.shown ~= Shown then
				ActiveGuide.shown = Shown
				if RunTrace.enabled() then
					const EventName = if Shown then "indicator.visible" else "indicator.hidden"
					RunTrace.write(LocalPlayer, EventName, {
						locationId = Child:GetAttribute("NestLocationId"),
						center = Center,
						distance = Distance,
						previewRadius = PreviewRadius,
						buildSeconds = if ActiveGuide.ring then ActiveGuide.ring:GetAttribute("BuildSeconds") else nil,
					})
				end
			end

			const ActiveRing = ActiveGuide.ring
			if ActiveRing and (ActiveGuide.fadeRing ~= ActiveRing or ActiveGuide.fade ~= Fade) then
				ActiveGuide.fadeRing = ActiveRing
				ActiveGuide.fade = Fade
				for _, LinePart: Instance in ActiveRing:GetChildren() do
					if LinePart:IsA("BasePart") then
						const FullAlpha = LinePart:GetAttribute("FullAlpha") :: number
						LinePart.Transparency = FullAlpha + (1 - FullAlpha) * Fade
					end
				end
			end
		end
	end

	for NestModel: Model, GuideEntry: NestGuidanceGeometryHelper.Guide in VisibleGuides do
		if not Keep[NestModel] then
			if RunTrace.enabled() then
				const RemovalReason = if not Root
					then "character_unavailable"
					elseif not NestsFolder or NestModel.Parent ~= NestsFolder then "nest_unavailable"
					elseif NestModel:GetAttribute("Claimed") == true then "claimed"
					elseif NestModel:GetAttribute("Reserved") == true then "reserved"
					else "outside_preparation_range"
				RunTrace.write(LocalPlayer, "indicator.removed", {
					locationId = NestModel:GetAttribute("NestLocationId"),
					center = GuideEntry.center,
					shown = GuideEntry.shown,
					reason = RemovalReason,
				})
			end
			if GuideEntry.ring then
				GuideEntry.ring:Destroy()
			end
			VisibleGuides[NestModel] = nil
		end
	end

	NestGuidanceGeometryHelper.RefreshObservers(
		NestsFolder,
		GuidesFolder,
		VisibleGuides,
		WatchedGeometryMap,
		HumanoidModels,
		OnGeometryChanged
	)
	task.wait(0.2)
end
