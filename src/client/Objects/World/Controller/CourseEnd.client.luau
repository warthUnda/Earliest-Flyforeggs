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

-- Configs --
const COURSE_FINISH = SystemsConfigs.CourseLayout.Finish
const CHECK_INTERVAL = 0.05
const VISIBILITY_DISTANCE = 1500
const EXTENSION_SIDES = { -1, 1 }

-- Variables --
local Elapsed = 0

-- Tables --
const Cleanup = Janitor.new()

-- ============================================================================
-- 1. COURSE END VISUAL GATE CONSTRUCTION & PROXIMITY CULLING
-- ============================================================================

const GateModel = Instance.new("Model")
GateModel.Name = "CourseEndVisual"
Cleanup:Add(GateModel)

for Index = 0, 1 do
	const Panel = Instance.new("Part")
	Panel.Name = "Wall"
	Panel.Anchored = true
	Panel.CanCollide = false
	Panel.CanTouch = false
	Panel.CanQuery = false
	Panel.CastShadow = false
	Panel.Material = Enum.Material.SmoothPlastic
	Panel.Color = Color3.fromRGB(35, 61, 81)
	Panel.Size = Vector3.new(24, 2048, 1884)
	Panel.Position = Vector3.new(COURSE_FINISH.X - 12, 1028 + 2048 * Index, COURSE_FINISH.Z)
	Panel.Parent = GateModel

	for _, Side: number in EXTENSION_SIDES do
		const Extension = Panel:Clone()
		Extension.Size = Vector3.new(24, 2048, 600)
		Extension.Position += Vector3.new(0, 0, Side * 1224)
		Extension.Parent = GateModel
	end

	if Index == 0 then
		const Surface = Instance.new("SurfaceGui")
		Surface.Face = Enum.NormalId.Right
		Surface.CanvasSize = Vector2.new(1884, 2048)
		Surface.LightInfluence = 0
		Surface.Parent = Panel

		const TitleLabel = Instance.new("TextLabel")
		TitleLabel.BackgroundTransparency = 1
		TitleLabel.Position = UDim2.fromScale(0.08, 0.52)
		TitleLabel.Size = UDim2.fromScale(0.84, 0.2)
		TitleLabel.Text = "The End"
		TitleLabel.Font = Enum.Font.GothamBlack
		TitleLabel.TextScaled = true
		TitleLabel.TextColor3 = Color3.fromRGB(255, 240, 186)
		TitleLabel.TextStrokeColor3 = Color3.fromRGB(12, 24, 35)
		TitleLabel.TextStrokeTransparency = 0
		TitleLabel.Parent = Surface
	end
end

Cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
	Elapsed += DeltaTime
	if Elapsed < CHECK_INTERVAL then
		return
	end
	Elapsed = 0

	const Character = LocalPlayer.Character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	local IsVisible = false
	if Root and Root:IsA("BasePart") then
		const Position = Root.Position
		const Nearest = Vector3.new(
			COURSE_FINISH.X,
			math.clamp(Position.Y, 4, 4100),
			math.clamp(Position.Z, COURSE_FINISH.Z - 1524, COURSE_FINISH.Z + 1524)
		)
		IsVisible = (Position - Nearest).Magnitude <= VISIBILITY_DISTANCE
	end

	const DesiredParent = if IsVisible then Workspace else nil
	if GateModel.Parent ~= DesiredParent then
		GateModel.Parent = DesiredParent
	end
end))

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
