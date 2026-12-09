--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Ripple = require(ReplicatedStorage.Packages.Ripple)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsObstacleHelper = require(script.Parent.EggPetsObstacleHelper)
const EggPetsModeHelper = require(script.Parent.EggPetsModeHelper)

-- Configs --
const ORBIT_SPIN_SECONDS = 1.6

-- Tables --
const EggPetsGreetingHelper = {
	ClearGreeting = EggPetsModeHelper.ClearGreeting,
	ClearHeldPose = EggPetsModeHelper.ClearHeldPose,
	SetPenMode = EggPetsModeHelper.SetPenMode,
}

-- Local Functions --
const function SmoothStep(Alpha: number): number
	return Ripple.easing.sineInOut(math.clamp(Alpha, 0, 1))
end

const function BuildGreetingBillboards(
	Pet: EggPetsStateHelper.PetVisual
): (BillboardGui, BillboardGui, { TextLabel })
	const BubbleGui = Instance.new("BillboardGui")
	BubbleGui.Name, BubbleGui.Adornee = "PetGreeting", Pet.nameplate.Adornee
	BubbleGui.Size, BubbleGui.MaxDistance, BubbleGui.LightInfluence = UDim2.fromOffset(140, 280), 90, 0
	BubbleGui.SizeOffset = Vector2.new(0, 0.5)
	BubbleGui.StudsOffsetWorldSpace = Pet.nameplate.StudsOffsetWorldSpace

	const BubbleFrame = Instance.new("Frame")
	BubbleFrame.Name, BubbleFrame.Size, BubbleFrame.Position = "Bubble", UDim2.fromOffset(84, 44), UDim2.fromOffset(28, 102)
	BubbleFrame.BackgroundColor3, BubbleFrame.BorderSizePixel = Color3.fromRGB(222, 222, 222), 0

	const BubbleCorner = Instance.new("UICorner")
	BubbleCorner.CornerRadius, BubbleCorner.Parent = UDim.new(0, 22), BubbleFrame

	const TailFrame = Instance.new("Frame")
	TailFrame.Size, TailFrame.Position, TailFrame.Rotation = UDim2.fromOffset(12, 12), UDim2.fromOffset(64, 140), 45
	TailFrame.BackgroundColor3, TailFrame.BorderSizePixel, TailFrame.Parent = BubbleFrame.BackgroundColor3, 0, BubbleGui

	const EmojiLabel = Instance.new("TextLabel")
	EmojiLabel.Size, EmojiLabel.BackgroundTransparency = UDim2.fromScale(1, 1), 1
	EmojiLabel.Text, EmojiLabel.TextSize = utf8.char(0x1F60A), 28
	EmojiLabel.Parent, BubbleFrame.Parent = BubbleFrame, BubbleGui

	const HeartGui = Instance.new("BillboardGui")
	HeartGui.Name, HeartGui.Adornee = "PetGreetingHearts", Pet.nameplate.Adornee
	HeartGui.Size, HeartGui.SizeOffset = UDim2.fromOffset(140, 160), Vector2.zero
	HeartGui.MaxDistance, HeartGui.LightInfluence = 90, 0
	HeartGui.StudsOffsetWorldSpace = Pet.nameplate.StudsOffsetWorldSpace - Vector3.new(0, Pet.height * 0.5 + 2, 0)

	const HeartLabels = {} :: { TextLabel }
	for HeartIndex = 1, 4 do
		const Heart = Instance.new("TextLabel")
		Heart.Name, Heart.Text, Heart.TextSize = "Heart" .. HeartIndex, utf8.char(0x2665), 20
		Heart.Size, Heart.BackgroundTransparency = UDim2.fromOffset(26, 26), 1
		Heart.TextColor3, Heart.Parent = Color3.fromRGB(255, 142, 174), HeartGui
		table.insert(HeartLabels, Heart)
	end

	BubbleGui.Parent, HeartGui.Parent = Pet.model, Pet.model
	return BubbleGui, HeartGui, HeartLabels
end

-- Functions --
-- ============================================================================
-- 1. AFFECTIONATE GREETING TRAJECTORY & VFX
-- ============================================================================

--[=[
	Resolves the pet owner's plate-local grounded position when standing inside the pet's roam area.

	@param Pet Station pet visual record.
	@return Plate-local owner position, or `nil` when off-station/airborne/mounted.
]=]
function EggPetsGreetingHelper.ResolveOwnerPosition(Pet: EggPetsStateHelper.StationPetVisual): Vector3?
	const OwnerId = Pet.record:GetAttribute("OwnerUserId")
	const OwnerPlayer = if type(OwnerId) == "number" then Players:GetPlayerByUserId(OwnerId) else nil
	const Character = OwnerPlayer and OwnerPlayer.Character
	const RootPart = Character and Character:FindFirstChild("HumanoidRootPart")
	const HumanoidInstance = Character and Character:FindFirstChildOfClass("Humanoid")
	if
		not RootPart
		or not RootPart:IsA("BasePart")
		or RootPart:FindFirstChild("SledRiderWeld") ~= nil
		or not HumanoidInstance
		or HumanoidInstance.Health <= 0
		or HumanoidInstance.FloorMaterial == Enum.Material.Air
	then
		return nil
	end

	const PlateLocal = Pet.plate.CFrame:PointToObjectSpace(RootPart.Position)
	const AreaPart = EggPetsStateHelper.RoamArea(Pet)
	const AreaLocal = AreaPart.CFrame:PointToObjectSpace(RootPart.Position)
	if
		math.abs(AreaLocal.X) > AreaPart.Size.X * 0.5
		or math.abs(AreaLocal.Z) > AreaPart.Size.Z * 0.5
		or math.abs(PlateLocal.Y - Pet.plate.Size.Y * 0.5) > 8
		or (PlateLocal - Pet.position).Magnitude > 65
	then
		return nil
	end
	return PlateLocal
end

--[=[
	Evaluates the analytical greeting trajectory (`Turn` -> `Surprise` -> `Approach` -> `Orbit` -> `Settle`).

	@param ActiveGreeting Greeting state record.
	@param ServerNow Current synchronized server timestamp.
	@return Plate-local position, yaw angle, pitch lean angle, and active `GreetingPhase` (`nil` when finished).
]=]
function EggPetsGreetingHelper.EvaluateGreetingPose(
	ActiveGreeting: EggPetsStateHelper.Greeting,
	ServerNow: number
): (Vector3, number, number, EggPetsStateHelper.GreetingPhase?)
	local Elapsed = math.max(0, ServerNow - ActiveGreeting.started)
	const FacingOwner = math.atan2(
		ActiveGreeting.from.X - ActiveGreeting.center.X,
		ActiveGreeting.from.Z - ActiveGreeting.center.Z
	)
	const TurnDelta = math.atan2(
		math.sin(FacingOwner - ActiveGreeting.yaw),
		math.cos(FacingOwner - ActiveGreeting.yaw)
	)

	if Elapsed < 0.35 then
		return ActiveGreeting.from, ActiveGreeting.yaw + TurnDelta * SmoothStep(Elapsed / 0.35), 0, "Turn"
	elseif Elapsed < 0.8 then
		const HopWave = math.sin(math.clamp((Elapsed - 0.35) / 0.35, 0, 1) * math.pi) ^ 2
		const Bounce = Ripple.easing.sineInOut(HopWave)
		return ActiveGreeting.from + Vector3.new(0, Bounce * 0.5, 0), FacingOwner, Bounce * math.rad(10), "Surprise"
	end

	const EntryOffset = Vector3.new(
		math.cos(ActiveGreeting.entryAngle) * ActiveGreeting.radius,
		ActiveGreeting.from.Y - ActiveGreeting.center.Y,
		math.sin(ActiveGreeting.entryAngle) * ActiveGreeting.radius
	)
	const EntryPoint = ActiveGreeting.center + EntryOffset
	Elapsed -= 0.8

	if Elapsed < ActiveGreeting.approachSeconds then
		const Progress = Elapsed / ActiveGreeting.approachSeconds
		const BlendedPos = ActiveGreeting.from:Lerp(EntryPoint, SmoothStep(Progress))
		const ApproachYaw = FacingOwner + math.pi * 0.5 * SmoothStep((Progress - 0.65) / 0.35)
		return BlendedPos, ApproachYaw, 0, "Approach"
	end

	Elapsed -= ActiveGreeting.approachSeconds
	const OrbitAlpha = math.clamp(Elapsed / ORBIT_SPIN_SECONDS, 0, 1)
	const OrbitAngle = ActiveGreeting.entryAngle + math.pi * 2 * Ripple.easing.quintInOut(OrbitAlpha)
	const OrbitBounce = Ripple.easing.sineInOut(math.sin(2 * math.pi * OrbitAlpha) ^ 2)
	const OrbitPosition = ActiveGreeting.center
		+ Vector3.new(
			math.cos(OrbitAngle) * ActiveGreeting.radius,
			ActiveGreeting.from.Y - ActiveGreeting.center.Y + OrbitBounce * 0.75,
			math.sin(OrbitAngle) * ActiveGreeting.radius
		)

	if Elapsed < ORBIT_SPIN_SECONDS then
		const OrbitYaw = -OrbitAngle - math.pi - math.pi * 0.5 * SmoothStep((OrbitAlpha - 0.8) / 0.2)
		return OrbitPosition, OrbitYaw, OrbitBounce * math.rad(6), "Orbit"
	elseif Elapsed < ORBIT_SPIN_SECONDS + 0.5 then
		return EntryPoint, -ActiveGreeting.entryAngle - math.pi * 1.5, 0, "Settle"
	end

	return EntryPoint, -ActiveGreeting.entryAngle - math.pi * 1.5, 0, nil
end

--[=[
	Creates and animates local-owner emoji speech bubble and floating heart billboards during a greeting.

	@param Pet Active `PetVisual` record.
	@param ActiveGreeting Greeting state record.
	@param ServerNow Current synchronized server timestamp.
]=]
function EggPetsGreetingHelper.UpdateGreetingEffects(
	Pet: EggPetsStateHelper.PetVisual,
	ActiveGreeting: EggPetsStateHelper.Greeting,
	ServerNow: number
)
	if Pet.record:GetAttribute("OwnerUserId") ~= Players.LocalPlayer.UserId then
		return
	end

	if ActiveGreeting.phase ~= "Turn" and not ActiveGreeting.vfx then
		const BubbleGui, HeartGui, HeartLabels = BuildGreetingBillboards(Pet)
		ActiveGreeting.vfx = BubbleGui
		ActiveGreeting.heartVfx = HeartGui
		ActiveGreeting.hearts = HeartLabels
	end

	if ActiveGreeting.vfx and ActiveGreeting.hearts then
		for HeartIndex, HeartLabel: TextLabel in ipairs(ActiveGreeting.hearts) do
			const Progress = ((ServerNow - ActiveGreeting.started - 0.35) / 1.6 + (HeartIndex - 1) / 4) % 1
			const PosX = 30 + HeartIndex * 15 + math.sin(Progress * math.pi) * 8
			const PosY = 95 - Progress * 85
			HeartLabel.Position = UDim2.fromOffset(PosX, PosY)
			HeartLabel.TextTransparency = math.clamp(math.abs(Progress - 0.5) * 2, 0, 1)
		end
	end
end

--[=[
	Look-ahead checks 4 upcoming greeting trajectory samples against roam bounds and station obstacles.

	@param Pet Station pet visual record.
	@param ActiveGreeting Greeting state record.
	@param ServerNow Current synchronized server timestamp.
	@param IsFlying Whether flight lift is active.
	@return True when the upcoming greeting segment is unobstructed.
]=]
function EggPetsGreetingHelper.IsGreetingPathClear(
	Pet: EggPetsStateHelper.StationPetVisual,
	ActiveGreeting: EggPetsStateHelper.Greeting,
	ServerNow: number,
	IsFlying: boolean
): boolean
	local PrevPosition = Pet.position
	local PrevYaw = Pet.yaw
	const _, _, InitialLean = EggPetsGreetingHelper.EvaluateGreetingPose(ActiveGreeting, ServerNow)
	local PrevLean = InitialLean
	const ClearanceRadius = EggPetsStateHelper.TurnClearance(Pet) - 0.25
	const AreaPart = EggPetsStateHelper.RoamArea(Pet)

	for SampleIndex = 1, 4 do
		const NextPos, NextYaw, NextLean =
			EggPetsGreetingHelper.EvaluateGreetingPose(ActiveGreeting, ServerNow + SampleIndex * 0.05)
		const AreaLocal = AreaPart.CFrame:PointToObjectSpace(Pet.plate.CFrame:PointToWorldSpace(NextPos))
		if
			math.abs(AreaLocal.X) + ClearanceRadius + 0.25 > AreaPart.Size.X * 0.5
			or math.abs(AreaLocal.Z) + ClearanceRadius + 0.25 > AreaPart.Size.Z * 0.5
		then
			return false
		end

		const FromBox = EggPetsObstacleHelper.NavigationBox(Pet, PrevPosition, PrevYaw, IsFlying, PrevLean)
		const TargetBox = EggPetsObstacleHelper.NavigationBox(Pet, NextPos, NextYaw, IsFlying, NextLean)
		if EggPetsObstacleHelper.HasObstacle(Pet, TargetBox) then
			return false
		end

		const WorldDelta = TargetBox.Position - FromBox.Position
		if WorldDelta.Magnitude > 0.001 and Workspace:Blockcast(FromBox, Pet.boxSize, WorldDelta, Pet.moveQuery) then
			return false
		end

		PrevPosition, PrevYaw, PrevLean = NextPos, NextYaw, NextLean
	end
	return true
end

return EggPetsGreetingHelper
