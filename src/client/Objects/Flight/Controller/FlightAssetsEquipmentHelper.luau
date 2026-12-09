--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder

-- Configs --
export type EquipmentSlot = {
	attribute: string,
	folder: string,
}

export type SelectedItem = {
	id: string,
	folder: string,
}

const EQUIPMENT_SLOTS: { EquipmentSlot } = {
	{ attribute = "EquippedSledId", folder = "RideSleds" },
	{ attribute = "EquippedGliderId", folder = "Gliders" },
	{ attribute = "EquippedBoosterId", folder = "BoosterTemplates" },
}

-- Local Functions --
const function ResolveTemplateFolder(FolderName: string): Instance?
	if FolderName == "ApexBirdTemplates" then
		return SharedFolder:FindFirstChild("ApexBirdTemplates")
	end
	return ReplicatedStorage:FindFirstChild(FolderName)
end

const function SanitizeClonePart(ClonedPart: BasePart)
	for _, Child: Instance in ClonedPart:GetDescendants() do
		if
			Child:IsA("LuaSourceContainer")
			or Child:IsA("BasePart")
			or Child:IsA("JointInstance")
			or Child:IsA("Constraint")
			or Child:IsA("BodyMover")
		then
			Child:Destroy()
		elseif Child:IsA("ParticleEmitter") or Child:IsA("Trail") or Child:IsA("Beam") then
			Child.Enabled = false
		end
	end
	ClonedPart.Anchored = true
	ClonedPart.CanCollide = false
	ClonedPart.CanTouch = false
	ClonedPart.CanQuery = false
	ClonedPart.CastShadow = false
end

-- Tables --
const FlightAssetsEquipmentHelper = {
	EQUIPMENT_SLOTS = EQUIPMENT_SLOTS,
	ResolveTemplateFolder = ResolveTemplateFolder,
}

-- Functions --
-- ============================================================================
-- 1. VIEWPORT EQUIPMENT WARMUP
-- ============================================================================

--[=[
	Waits for an equipped template's full descendant tree, renders it in a 1x1 ViewportFrame, and preloads its assets.
	@param Item SelectedItem -- Equipment template identifier and container name.
	@param Index number -- 1-based warmup index for viewport offset and progress attributes.
	@param ViewsGui ScreenGui -- Hidden warmup ScreenGui container.
	@param TargetPlayerGui PlayerGui -- PlayerGui attribute target.
	@param Fetched { [string]: boolean } -- Deduplicated asset ID set across items.
	@param Counters { loaded: number, failures: number } -- Mutable warmup asset counters.
	@param IsActive () -> boolean -- Predicate verifying this warmup generation is still current.
]=]
function FlightAssetsEquipmentHelper.WarmEquipmentItem(
	Item: SelectedItem,
	Index: number,
	ViewsGui: ScreenGui,
	TargetPlayerGui: PlayerGui,
	Fetched: { [string]: boolean },
	Counters: { loaded: number, failures: number },
	IsActive: () -> boolean
)
	local Source: Instance? = nil
	local Parts: { Instance } = {}
	repeat
		const FolderInst = ResolveTemplateFolder(Item.folder)
		Source = if FolderInst then FolderInst:FindFirstChild(Item.id) else nil
		const Expected = if Source then Source:GetAttribute("FlightWarmupDescendantCount") else nil
		const Descendants = if Source then Source:GetDescendants() else nil
		if type(Expected) == "number" and Descendants and #Descendants == Expected then
			Parts = Descendants
		else
			Source = nil
			task.wait(0.1)
		end
	until Source ~= nil

	const ValidSource = Source :: Instance
	const Viewport = Instance.new("ViewportFrame")
	Viewport.Name = Item.id
	Viewport.BackgroundTransparency, Viewport.ImageTransparency = 1, 0
	Viewport.Size = UDim2.fromOffset(1, 1)
	Viewport.Position = UDim2.fromOffset(Index - 1, 0)
	Viewport.Ambient = Color3.new(1, 1, 1)
	Viewport.Parent = ViewsGui

	const World = Instance.new("WorldModel")
	World.Parent = Viewport
	const WarmModel = Instance.new("Model")
	WarmModel.Name = Item.id
	WarmModel.Parent = World
	if ValidSource:IsA("BasePart") then
		table.insert(Parts, ValidSource)
	end

	local PartCount = 0
	for _, Original: Instance in Parts do
		if Original:IsA("BasePart") then
			const ClonedPart = Original:Clone()
			SanitizeClonePart(ClonedPart)
			ClonedPart.Parent = WarmModel
			PartCount += 1
			if PartCount % 8 == 0 then
				RunService.Heartbeat:Wait()
			end
		end
	end

	if PartCount > 0 then
		const BoxFrame: CFrame, BoxSize: Vector3 = WarmModel:GetBoundingBox()
		const ViewCamera = Instance.new("Camera")
		ViewCamera.FieldOfView = 45
		ViewCamera.CFrame = CFrame.lookAt(
			BoxFrame.Position + Vector3.new(0, 0, math.max(BoxSize.Magnitude, 1) * 1.4),
			BoxFrame.Position
		)
		ViewCamera.Parent = Viewport
		Viewport.CurrentCamera = ViewCamera

		const Ok = pcall(function()
			ContentProvider:PreloadAsync({ WarmModel }, function(AssetId: string, Status: Enum.AssetFetchStatus)
				if not IsActive() or Fetched[AssetId] then
					return
				end
				Fetched[AssetId] = true
				Counters.loaded += 1
				Counters.failures += if Status == Enum.AssetFetchStatus.Success then 0 else 1
				TargetPlayerGui:SetAttribute("FlightWarmupAssets", Counters.loaded)
				TargetPlayerGui:SetAttribute("FlightWarmupFailures", Counters.failures)
			end)
		end)
		if not Ok then
			Counters.failures += 1
		end
	else
		Counters.failures += 1
	end

	TargetPlayerGui:SetAttribute("FlightWarmupFailures", Counters.failures)
	TargetPlayerGui:SetAttribute("FlightWarmupCompleted", Index)
end

return FlightAssetsEquipmentHelper
