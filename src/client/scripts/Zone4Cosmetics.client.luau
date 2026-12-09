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

-- Configs --
const MAX_ACTIVE_DISTANCE = 3000
const NEAR_UPDATE_DISTANCE = 1000
const NEAR_UPDATE_INTERVAL = 1 / 30
const FAR_UPDATE_INTERVAL = 1 / 8
const ANGULAR_SPEED = 0.9

type WindmillRecord = {
	Pivot: CFrame,
	NextUpdate: number,
}

-- Variables --
const StartedAt = os.clock()

-- Tables --
const Cleanup = Janitor.new()
const Records = {} :: { [Model]: WindmillRecord }

-- Local Functions --
const function WatchInstance(Target: Instance)
	if not Target:IsA("Model") then
		return
	end
	if not Target:GetAttribute("Zone4WindmillCosmetic") or Records[Target] then
		return
	end
	Records[Target] = {
		Pivot = Target:GetPivot(),
		NextUpdate = 0,
	}
end

-- ============================================================================
-- 1. WINDMILL COSMETIC ANIMATION LOOP
-- ============================================================================

Cleanup:Add(Workspace.DescendantAdded:Connect(WatchInstance))
Cleanup:Add(Workspace.DescendantRemoving:Connect(function(Target: Instance)
	if Target:IsA("Model") then
		Records[Target] = nil
	end
end))

for _, Descendant: Instance in Workspace:GetDescendants() do
	WatchInstance(Descendant)
end

Cleanup:Add(
	task.spawn(function()
		while true do
			const Character = LocalPlayer.Character
			const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
			if Root and Root:IsA("BasePart") then
				const Now = os.clock()
				const RootPosition = Root.Position
				const Rotation = CFrame.Angles(0, -(Now - StartedAt) * ANGULAR_SPEED, 0)
				for WindmillModel: Model, Record: WindmillRecord in Records do
					const Offset = Record.Pivot.Position - RootPosition
					const HorizontalDistance = math.sqrt(Offset.X * Offset.X + Offset.Z * Offset.Z)
					if HorizontalDistance <= MAX_ACTIVE_DISTANCE and Now >= Record.NextUpdate then
						WindmillModel:PivotTo(Record.Pivot * Rotation)
						const Step = if HorizontalDistance <= NEAR_UPDATE_DISTANCE
							then NEAR_UPDATE_INTERVAL
							else FAR_UPDATE_INTERVAL
						Record.NextUpdate = Now + Step
					end
				end
			end
			task.wait(NEAR_UPDATE_INTERVAL)
		end
	end),
	true
)

Cleanup:Add(function()
	for WindmillModel: Model, Record: WindmillRecord in Records do
		if WindmillModel:IsDescendantOf(Workspace) then
			WindmillModel:PivotTo(Record.Pivot)
		end
	end
	table.clear(Records)
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
