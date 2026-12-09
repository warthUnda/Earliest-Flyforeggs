--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)

-- Configs --
const SCROLL_SPEED_STUDS_PER_SECOND = 3

-- Tables --
const Cleanup = Janitor.new()
const TrackedTextures = {} :: { [Texture]: boolean }

-- Local Functions --
const function WatchInstance(Target: Instance)
	if not Target:IsA("Texture") then
		return
	end

	const DashPart = Target.Parent
	const PanelModel = if DashPart then DashPart.Parent else nil
	if DashPart and DashPart.Name == "Dash" and PanelModel and PanelModel.Name:match("^Dash Panel[1-3]$") then
		TrackedTextures[Target] = true
	end
end

-- ============================================================================
-- 1. LIFECYCLE & TEXTURE SCROLLING
-- ============================================================================

Cleanup:Add(Workspace.DescendantAdded:Connect(WatchInstance))
Cleanup:Add(Workspace.DescendantRemoving:Connect(function(Target: Instance)
	if Target:IsA("Texture") then
		TrackedTextures[Target] = nil
	end
end))

for _, Descendant: Instance in Workspace:GetDescendants() do
	WatchInstance(Descendant)
end

Cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
	const ScrollStep = SCROLL_SPEED_STUDS_PER_SECOND * DeltaTime
	for DashTexture: Texture in TrackedTextures do
		DashTexture.OffsetStudsV -= ScrollStep
	end
end))

Cleanup:Add(function()
	table.clear(TrackedTextures)
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
