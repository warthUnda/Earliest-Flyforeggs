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
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const NestGuidanceContourHelper = require(script.Parent.NestGuidanceContourHelper)
const NestGuidanceGeometryHelper = require(script.Parent.NestGuidanceGeometryHelper)

-- Configs --
const RECONCILE_SECONDS = 8
const DEFAULT_PREVIEW_RADIUS = 450
const DEFAULT_CAPTURE_RADIUS = NestGuidanceGeometryHelper.DEFAULT_CAPTURE_RADIUS

-- Tables --
const NestGuidanceWorkerHelper = {}

-- Functions --
-- ============================================================================
-- 1. PRIORITY CONTOUR REBUILD WORKER
-- ============================================================================

--[=[
	Spawns the background priority worker rebuilding dirty or unbuilt nest capture contour rings.
	@param GuidesFolder Folder -- LocalNestCaptureRings container folder.
	@param VisibleGuides { [Model]: NestGuidanceGeometryHelper.Guide } -- Active nest guide map.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
	@return thread -- Spawned background worker thread.
]=]
function NestGuidanceWorkerHelper.SpawnWorker(
	GuidesFolder: Folder,
	VisibleGuides: { [Model]: NestGuidanceGeometryHelper.Guide },
	IsStopped: () -> boolean
): thread
	return task.spawn(function()
		while not IsStopped() do
			const Character = LocalPlayer.Character
			const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
			const NestsFolder = Workspace:FindFirstChild("SpawnedNests")
			local NearestNest: Model? = nil
			local NearestGuide: NestGuidanceGeometryHelper.Guide? = nil
			local NearestDistance = math.huge
			local NearestPriority = math.huge

			if Root and Root:IsA("BasePart") and NestsFolder then
				const PreviewAttr = NestsFolder:GetAttribute("PreviewRadius")
				const PreviewRadius = if type(PreviewAttr) == "number" then PreviewAttr else DEFAULT_PREVIEW_RADIUS
				const Now = os.clock()

				for NestModel: Model, GuideEntry: NestGuidanceGeometryHelper.Guide in VisibleGuides do
					const BuildAge = Now - GuideEntry.builtAt
					const Changed = GuideEntry.builtRevision ~= GuideEntry.revision
					const UnbuiltReady = not GuideEntry.ring and Changed and BuildAge >= 0.5
					const BuiltDirty = GuideEntry.ring ~= nil and Changed
					const ReconcileDue = BuildAge >= RECONCILE_SECONDS
					const Eligible = Now - GuideEntry.geometryChangedAt >= 0.2
						and (UnbuiltReady or BuiltDirty or ReconcileDue)

					if Eligible then
						const Distance = (Root.Position - GuideEntry.center).Magnitude
						const Priority = if not GuideEntry.ring
							then (if Distance < PreviewRadius then 0 else 1)
							else (if Distance < PreviewRadius then 2 else 3)
						if Priority < NearestPriority or (Priority == NearestPriority and Distance < NearestDistance) then
							NearestNest = NestModel
							NearestGuide = GuideEntry
							NearestDistance = Distance
							NearestPriority = Priority
						end
					end
				end
			end

			if NearestNest and NearestGuide and NestsFolder then
				const BuildRevision = NearestGuide.revision
				const StartedAt = os.clock()
				const PreviewAttr = NestsFolder:GetAttribute("PreviewRadius")
				const PreviewRadius = if type(PreviewAttr) == "number" then PreviewAttr else DEFAULT_PREVIEW_RADIUS

				if RunTrace.enabled() then
					RunTrace.write(LocalPlayer, "indicator.build_begin", {
						locationId = NearestNest:GetAttribute("NestLocationId"),
						distance = NearestDistance,
						priority = NearestPriority,
						previewRadius = PreviewAttr,
						prepareRadius = if Root and Root:IsA("BasePart")
							then NestGuidanceGeometryHelper.PreparationRadius(Root, PreviewRadius)
							else nil,
						revision = BuildRevision,
					})
				end

				const CaptureAttr = NestsFolder:GetAttribute("CaptureRadius")
				const CaptureRadius = if type(CaptureAttr) == "number" then CaptureAttr else DEFAULT_CAPTURE_RADIUS
				const Segments, RayCount = NestGuidanceContourHelper.BuildContour(
					NearestNest,
					NearestGuide,
					CaptureRadius,
					GuidesFolder,
					VisibleGuides,
					IsStopped
				)
				local Canceled = Segments == nil

				if
					Segments
					and NestGuidanceContourHelper.IsCurrent(
						NearestNest,
						NearestGuide,
						BuildRevision,
						VisibleGuides,
						IsStopped
					)
				then
					const OldRing = NearestGuide.ring
					if #Segments > 0 then
						const NewRing = NestGuidanceContourHelper.MakeOutline(
							NearestNest,
							NearestGuide,
							BuildRevision,
							Segments,
							GuidesFolder,
							VisibleGuides,
							IsStopped
						)
						Canceled = NewRing == nil
						if NewRing then
							NearestGuide.ring = NewRing
							NewRing:SetAttribute("BuildRaycastCount", RayCount)
							NewRing:SetAttribute("BuildSeconds", os.clock() - StartedAt)
							if OldRing then
								OldRing:Destroy()
							end
						end
					elseif OldRing then
						OldRing:Destroy()
						NearestGuide.ring = nil
					end
					if not Canceled then
						NearestGuide.builtRevision = BuildRevision
						NearestGuide.builtAt = os.clock()
					end
				else
					Canceled = true
				end

				if RunTrace.enabled() then
					RunTrace.write(LocalPlayer, "indicator.build_end", {
						locationId = NearestNest:GetAttribute("NestLocationId"),
						seconds = os.clock() - StartedAt,
						raycasts = RayCount,
						segments = if Segments then #Segments else 0,
						published = NearestGuide.builtRevision == BuildRevision and NearestGuide.ring ~= nil,
						canceled = Canceled,
						currentRevision = NearestGuide.revision,
					})
				end
			end
			task.wait(0.03)
		end
	end)
end

return NestGuidanceWorkerHelper
