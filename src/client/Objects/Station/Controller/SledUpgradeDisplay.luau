--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const NumberFormat = require(ReplicatedStorage.Shared.Utilities.Economy.Core.NumberFormat)
const ButtonLabelDisplay = require(script.Parent.ButtonLabelDisplay)

-- Configs --
const PREVIEW_INCLINE = math.rad(32.5)
const PREVIEW_MAX_DISTANCE = 180
const PREVIEW_SPIN_SPEED = math.rad(18)
const RETRY_INTERVAL_SECONDS = 0.2

-- Tables --
const SledUpgradeDisplay = {}

-- Local Functions --
const function IsTemplateWarmed(TemplateModel: Model): boolean
	const ExpectedCount = TemplateModel:GetAttribute("FlightWarmupDescendantCount")
	return type(ExpectedCount) == "number" and #TemplateModel:GetDescendants() >= ExpectedCount
end

const function SanitizePreviewDescendant(Item: Instance)
	if
		Item:IsA("LuaSourceContainer")
		or Item:IsA("JointInstance")
		or Item:IsA("Constraint")
		or Item:IsA("BodyMover")
		or Item:IsA("ClickDetector")
		or Item:IsA("ProximityPrompt")
	then
		Item:Destroy()
		return
	end

	if Item:IsA("ParticleEmitter") or Item:IsA("Trail") or Item:IsA("Beam") then
		Item.Enabled = false
		return
	end

	if not Item:IsA("BasePart") then
		return
	end

	Item.Anchored = true
	if Item.Transparency < 1 then
		Item.Transparency = 0.23
	end
	Item.CanCollide = false
	Item.CanTouch = false
	Item.CanQuery = false
	if Item:IsA("Seat") or Item:IsA("VehicleSeat") then
		Item.Disabled = true
	end
end

const function BuildNormalizedPreview(SourceModel: Model, TargetLength: number): (Model, Vector3)
	const PreviewClone = SourceModel:Clone()
	PreviewClone.Name = "SledUpgradePreview"
	for _, Descendant: Instance in ipairs(PreviewClone:GetDescendants()) do
		SanitizePreviewDescendant(Descendant)
	end

	const CollisionMount = PreviewClone:FindFirstChild("CollisionMount", true) :: Attachment
	const NormalizeTransform = CFrame.Angles(math.pi, 0, 0) * CollisionMount.WorldCFrame:Inverse()
	for _, Descendant: Instance in ipairs(PreviewClone:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Descendant.CFrame = NormalizeTransform * Descendant.CFrame
		end
	end

	PreviewClone.PrimaryPart = nil
	PreviewClone.WorldPivot = CFrame.identity
	const _, UnscaledSize = PreviewClone:GetBoundingBox()
	PreviewClone:ScaleTo(PreviewClone:GetScale() * TargetLength / math.max(UnscaledSize.X, UnscaledSize.Y, UnscaledSize.Z))
	const ScaledBounds, ScaledSize = PreviewClone:GetBoundingBox()
	PreviewClone.WorldPivot = CFrame.new(ScaledBounds.Position)
	return PreviewClone, ScaledSize
end

-- Functions --
-- ============================================================================
-- 1. PUBLIC MOUNT API
-- ============================================================================

--[=[
	Mounts the rotating 3D sled hologram preview and price label onto a station `SledButton`.

	@param ModelInstance The `SledButton` `Model` instance.
	@return A cleanup closure disconnecting all attribute/render observers and destroying the preview.
]=]
function SledUpgradeDisplay.mount(ModelInstance: Model): () -> ()
	const PlateInstance = ModelInstance.Parent
	const ButtonPart = ModelInstance:FindFirstChild("Button") :: BasePart
	const ExistingPreview = ModelInstance:FindFirstChild("SledUpgradePreview")
	if ExistingPreview then
		ExistingPreview:Destroy()
	end

	const RestingPosition = ButtonPart.Position
	const ButtonHalfHeight = ButtonPart.Size.Y * 0.5
	const UpgradeLabel, RemoveLabel = ButtonLabelDisplay.mount(ModelInstance, "")

	local ActivePreview: Model? = nil
	local PreviewHeight = 0 :: number
	local SpinAngle = 0 :: number
	local IsPending = false :: boolean
	local RetryElapsed = 0 :: number

	const function ApplyPreviewPose()
		if not ActivePreview then
			return
		end
		ActivePreview:PivotTo(
			CFrame.new(RestingPosition + Vector3.new(0, PreviewHeight, 0))
				* CFrame.Angles(0, SpinAngle, 0)
				* CFrame.Angles(PREVIEW_INCLINE, 0, 0)
		)
	end

	const function RefreshLabel()
		const UpgradeCost = ModelInstance:GetAttribute("UpgradeCost")
		const FormattedCost = NumberFormat(if type(UpgradeCost) == "number" then UpgradeCost else 1)
		UpgradeLabel.Text = if ModelInstance:GetAttribute("Maxed") == true
			then "Upgrade Sled  MAX"
			else `Upgrade Sled  <font color="#55FF55">${FormattedCost}</font>`
	end

	const function RefreshPreview()
		IsPending = false
		RetryElapsed = 0
		if ActivePreview then
			ActivePreview:Destroy()
			ActivePreview = nil
		end
		if RunService:IsClient() and (not PlateInstance or PlateInstance:GetAttribute("StationDetailVisible") ~= true) then
			return
		end

		const SledId = ModelInstance:GetAttribute("PreviewSledId") or "OldSled"
		const SledBank = ReplicatedStorage:FindFirstChild("RideSleds")
		const PlankTemplate = SledBank and SledBank:FindFirstChild("Plank")
		const SourceTemplate = if SledBank and type(SledId) == "string" then SledBank:FindFirstChild(SledId) else nil
		if
			not PlankTemplate
			or not PlankTemplate:IsA("Model")
			or not SourceTemplate
			or not SourceTemplate:IsA("Model")
			or not IsTemplateWarmed(PlankTemplate)
			or not IsTemplateWarmed(SourceTemplate)
		then
			IsPending = true
			return
		end

		const SourceMount = SourceTemplate:FindFirstChild("CollisionMount", true)
		const _, PlankSize = PlankTemplate:GetBoundingBox()
		const _, SourceSize = SourceTemplate:GetBoundingBox()
		const TargetLength = math.max(PlankSize.X, PlankSize.Y, PlankSize.Z) * 0.7
		if
			not SourceMount
			or not SourceMount:IsA("Attachment")
			or TargetLength <= 0
			or math.max(SourceSize.X, SourceSize.Y, SourceSize.Z) <= 0
		then
			IsPending = true
			return
		end

		const PreviewClone, ScaledSize = BuildNormalizedPreview(SourceTemplate, TargetLength)
		const InclinedExtent = ScaledSize.Y * math.cos(PREVIEW_INCLINE) + ScaledSize.Z * math.sin(PREVIEW_INCLINE)
		PreviewHeight = ButtonHalfHeight + 2.75 + InclinedExtent * 0.5
		ActivePreview = PreviewClone
		ApplyPreviewPose()
		PreviewClone.Parent = ModelInstance
	end

	RefreshLabel()
	RefreshPreview()

	const Connections: { RBXScriptConnection } = {
		ModelInstance:GetAttributeChangedSignal("PreviewSledId"):Connect(RefreshPreview),
		ModelInstance:GetAttributeChangedSignal("Maxed"):Connect(RefreshLabel),
		ModelInstance:GetAttributeChangedSignal("UpgradeCost"):Connect(RefreshLabel),
	}
	if PlateInstance then
		table.insert(Connections, PlateInstance:GetAttributeChangedSignal("StationDetailVisible"):Connect(RefreshPreview))
	end
	if RunService:IsClient() then
		table.insert(
			Connections,
			RunService.RenderStepped:Connect(function(DeltaTime: number)
				if IsPending then
					RetryElapsed += DeltaTime
					if RetryElapsed >= RETRY_INTERVAL_SECONDS then
						RefreshPreview()
					end
				end
				if not ActivePreview then
					return
				end
				SpinAngle = (SpinAngle + DeltaTime * PREVIEW_SPIN_SPEED) % (2 * math.pi)
				const ActiveCamera = Workspace.CurrentCamera
				const PreviewCenter = RestingPosition + Vector3.new(0, PreviewHeight, 0)
				if not ActiveCamera or (ActiveCamera.CFrame.Position - PreviewCenter).Magnitude > PREVIEW_MAX_DISTANCE then
					return
				end
				ApplyPreviewPose()
			end)
		)
	end

	return function()
		for _, Connection: RBXScriptConnection in ipairs(Connections) do
			Connection:Disconnect()
		end
		if ActivePreview then
			ActivePreview:Destroy()
		end
		RemoveLabel()
	end
end

return SledUpgradeDisplay
