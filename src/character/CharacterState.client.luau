--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const Character = (script.Parent and script.Parent.Parent) :: Model?
if not Character or not Character:IsA("Model") then
	return
end

const Humanoid = (Character:FindFirstChildOfClass("Humanoid") or Character:WaitForChild("Humanoid", 10)) :: Humanoid?
if not Humanoid then
	return
end

-- Variables --
const InitialClimbingEnabled = Humanoid:GetStateEnabled(Enum.HumanoidStateType.Climbing)
local SavedSwimmingEnabled: boolean? = nil
local Alive = true

-- Local Functions --
const function SyncHumanoidStates()
	if not Alive or LocalPlayer.Character ~= Character or not Humanoid.Parent then
		return
	end
	const IsWalking = LocalPlayer:GetAttribute("NestCaptureState") == "Walking"
	const IsWaterWalking = IsWalking and LocalPlayer:GetAttribute("NestWaterWalking") == true

	if not IsWaterWalking and SavedSwimmingEnabled ~= nil then
		Humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, SavedSwimmingEnabled)
		SavedSwimmingEnabled = nil
	elseif IsWaterWalking and SavedSwimmingEnabled == nil then
		SavedSwimmingEnabled = Humanoid:GetStateEnabled(Enum.HumanoidStateType.Swimming)
		Humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	end

	Humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, IsWalking and not IsWaterWalking)
end

-- Functions --
-- ============================================================================
-- 1. CHARACTER LIFETIME BINDINGS
-- ============================================================================
const CaptureStateConnection = LocalPlayer:GetAttributeChangedSignal("NestCaptureState"):Connect(SyncHumanoidStates)
const WaterWalkConnection = LocalPlayer:GetAttributeChangedSignal("NestWaterWalking"):Connect(SyncHumanoidStates)

script.Destroying:Connect(function()
	Alive = false
	CaptureStateConnection:Disconnect()
	WaterWalkConnection:Disconnect()
	if Humanoid.Parent then
		Humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, InitialClimbingEnabled)
		if SavedSwimmingEnabled ~= nil then
			Humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, SavedSwimmingEnabled)
		end
	end
	SavedSwimmingEnabled = nil
end)

SyncHumanoidStates()
