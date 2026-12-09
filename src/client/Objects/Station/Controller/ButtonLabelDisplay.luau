--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const GLOW_STRENGTH = 0.67
const MAX_GUI_DISTANCE = 180
const CLEANUP_SUFFIXES = { "Label", "LabelAnchor" }

-- Tables --
const ButtonLabelDisplay = {}

-- Local Functions --
const function ClearExistingLabels(ModelInstance: Model, ButtonPart: BasePart, Prefix: string)
	const Parents = { ModelInstance :: Instance, ButtonPart :: Instance }
	for _, ParentInstance: Instance in ipairs(Parents) do
		for _, Suffix: string in ipairs(CLEANUP_SUFFIXES) do
			const Existing = ParentInstance:FindFirstChild(Prefix .. Suffix)
			if Existing then
				Existing:Destroy()
			end
		end
	end
end

const function ResolveAnchorMetrics(
	ModelInstance: Model,
	ButtonPart: BasePart,
	IsLaunchButton: boolean
): (Vector3, number, number)
	const ButtonCenter = ButtonPart.Position
	const DefaultRadius = math.max(ButtonPart.Size.X, ButtonPart.Size.Z) * 0.5 + 0.15
	const DefaultHeight = ButtonCenter.Y + ButtonPart.Size.Y * 0.5 + 1.65
	if not IsLaunchButton then
		return ButtonCenter, DefaultRadius, DefaultHeight
	end

	const BaseCandidate = ModelInstance:FindFirstChild("Bezel") or ModelInstance:FindFirstChild("Base")
	if BaseCandidate and BaseCandidate:IsA("BasePart") then
		const BaseCenter = BaseCandidate.Position
		const BaseHeight = BaseCenter.Y - BaseCandidate.Size.Y * 0.5 + 0.75
		const BaseRadius = math.max(BaseCandidate.Size.X, BaseCandidate.Size.Z) * 0.5 + 0.08
		return BaseCenter, BaseRadius, BaseHeight
	end

	return ButtonCenter, DefaultRadius, ButtonCenter.Y - ButtonPart.Size.Y * 0.5 + 0.75
end

const function ResolveViewerPosition(IsLaunchButton: boolean, ActiveCamera: Camera?): Vector3?
	if IsLaunchButton and RunService:IsClient() then
		const Character = Players.LocalPlayer.Character
		const RootPart = Character and Character:FindFirstChild("HumanoidRootPart")
		if RootPart and RootPart:IsA("BasePart") then
			return RootPart.Position
		end
	end
	return if ActiveCamera then ActiveCamera.CFrame.Position else nil
end

-- Functions --
-- ============================================================================
-- 1. PUBLIC MOUNT API
-- ============================================================================

--[=[
	Mounts a camera/player-facing `SurfaceGui` upgrade or launch label onto a station button.

	@param ModelInstance The target button `Model` containing a `Button` `BasePart`.
	@param TextContent Initial RichText string displayed on the label.
	@return The mounted `TextLabel` and a cleanup closure that tears down the anchor and `SurfaceGui`.
]=]
function ButtonLabelDisplay.mount(ModelInstance: Model, TextContent: string): (TextLabel, () -> ())
	const ButtonPart = ModelInstance:FindFirstChild("Button") :: BasePart
	const IsLaunchButton = ModelInstance.Name == "GoButton"
	const EffectiveGlow = if IsLaunchButton then GLOW_STRENGTH else GLOW_STRENGTH * 0.5
	const Prefix = if ModelInstance.Name == "SledButton" then "SledUpgrade" else "Button"
	const AnchorWidth = if ModelInstance.Name == "SledButton" then 12 else 8

	ClearExistingLabels(ModelInstance, ButtonPart, Prefix)
	const CenterPosition, OrbitRadius, AnchorHeight = ResolveAnchorMetrics(ModelInstance, ButtonPart, IsLaunchButton)
	const BaseAnchorOrigin = Vector3.new(CenterPosition.X, AnchorHeight, CenterPosition.Z)

	const AnchorPart = Instance.new("Part")
	AnchorPart.Name = Prefix .. "LabelAnchor"
	AnchorPart.Size = Vector3.new(AnchorWidth, 1.5, 0.05)
	AnchorPart.Position = BaseAnchorOrigin
	AnchorPart.Transparency = 1
	AnchorPart.Anchored = true
	AnchorPart.CanCollide = false
	AnchorPart.CanTouch = false
	AnchorPart.CanQuery = false
	AnchorPart.Parent = ModelInstance

	const LabelGui = Instance.new("SurfaceGui")
	LabelGui.Name = Prefix .. "Label"
	LabelGui.Adornee = AnchorPart
	LabelGui.Face = Enum.NormalId.Front
	LabelGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	LabelGui.CanvasSize = Vector2.new(math.round(AnchorWidth * 1024 / 12), 128)
	LabelGui.MaxDistance = MAX_GUI_DISTANCE
	LabelGui.LightInfluence = 0
	LabelGui.Brightness = 2 + EffectiveGlow * 0.01875
	LabelGui.ClipsDescendants = false
	LabelGui.AlwaysOnTop = false
	LabelGui.ZOffset = 1
	LabelGui.Parent = ButtonPart

	const UpgradeLabel = Instance.new("TextLabel")
	UpgradeLabel.Name = "UpgradeText"
	UpgradeLabel.Size = UDim2.fromScale(1, 1)
	UpgradeLabel.BackgroundTransparency = 1
	UpgradeLabel.FontFace = Font.fromName("BuilderSans", Enum.FontWeight.ExtraBold)
	UpgradeLabel.TextColor3 = Color3.new(1, 1, 1)
	UpgradeLabel.TextStrokeTransparency = 1
	UpgradeLabel.TextScaled = true
	UpgradeLabel.RichText = true
	UpgradeLabel.ZIndex = 3
	UpgradeLabel.Text = TextContent
	UpgradeLabel.Parent = LabelGui

	const OutlineStroke = Instance.new("UIStroke")
	OutlineStroke.Name = "UIStroke"
	OutlineStroke.Color = Color3.new(0, 0, 0)
	OutlineStroke.Thickness = 8
	OutlineStroke.ZIndex = 3
	OutlineStroke.Parent = UpgradeLabel

	const function UpdatePose()
		const PlateInstance = ModelInstance.Parent
		const IsClientRuntime = RunService:IsClient()
		LabelGui.Enabled = not IsClientRuntime
			or (
				PlateInstance ~= nil
				and PlateInstance:GetAttribute("StationDetailVisible") == true
				and ButtonPart.LocalTransparencyModifier < 1
			)
		if not LabelGui.Enabled then
			return
		end

		const ActiveCamera = Workspace.CurrentCamera
		if
			ActiveCamera
			and (ActiveCamera.CFrame.Position - BaseAnchorOrigin).Magnitude > LabelGui.MaxDistance + OrbitRadius
		then
			return
		end

		const ViewerPosition = ResolveViewerPosition(IsLaunchButton, ActiveCamera)
		if not ViewerPosition then
			return
		end

		const FlatDirection = (ViewerPosition - CenterPosition) * Vector3.new(1, 0, 1)
		if FlatDirection.Magnitude > 0.001 then
			local TargetPosition = BaseAnchorOrigin
			if IsLaunchButton then
				TargetPosition += FlatDirection.Unit * OrbitRadius
			end
			AnchorPart.CFrame = CFrame.lookAt(TargetPosition, TargetPosition + FlatDirection)
		end

		if ActiveCamera and UpgradeLabel.TextBounds.Y > 0 and ActiveCamera.ViewportSize.Y > 0 then
			const CameraDistance = math.max((ActiveCamera.CFrame.Position - AnchorPart.Position).Magnitude, 1)
			const HalfFovTangent = math.tan(math.rad(ActiveCamera.FieldOfView * 0.5))
			const ProjectedPixels = (math.max(UpgradeLabel.TextBounds.Y, 1) / LabelGui.CanvasSize.Y)
				* AnchorPart.Size.Y
				* math.max(ActiveCamera.ViewportSize.Y, 1)
				/ (2 * CameraDistance * HalfFovTangent)
			const DistanceStrength = 0.125 + 0.375 * math.clamp((36 - ProjectedPixels) / 12, 0, 1)
			const ClampedFalloff = math.clamp(DistanceStrength * (36 / math.max(ProjectedPixels, 1)) ^ 2, 0.01875, 8)
			LabelGui.Brightness = 2 + EffectiveGlow * ClampedFalloff
		end
	end

	UpdatePose()
	const RenderConnection = if RunService:IsClient() then RunService.RenderStepped:Connect(UpdatePose) else nil

	return UpgradeLabel,
		function()
			if RenderConnection then
				RenderConnection:Disconnect()
			end
			LabelGui:Destroy()
			AnchorPart:Destroy()
		end
end

return ButtonLabelDisplay
