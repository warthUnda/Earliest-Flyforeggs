--!strict
--!native
--!optimize 2

-- Services --
const GuiService = game:GetService("GuiService") :: GuiService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const EggPetPools = require(ReplicatedStorage.Shared.Utilities.EggsPets.info.EggPetPools)
const NumberFormat = require(ReplicatedStorage.Shared.Utilities.Economy.Core.NumberFormat)
const FlightCompanion = require(script.Parent.Parent.Parent.Flight.Controller.FlightCompanion)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsNameplateHelper = require(script.Parent.EggPetsNameplateHelper)
const EggPetsRigHelper = require(script.Parent.EggPetsRigHelper)
const EggPetsGreetingHelper = require(script.Parent.EggPetsGreetingHelper)
const EggPetsPoseHelper = require(script.Parent.EggPetsPoseHelper)
const EggPetsDiscoveryHelper = require(script.Parent.EggPetsDiscoveryHelper)
const EggPetsEggUpdateHelper = require(script.Parent.EggPetsEggUpdateHelper)

-- Tables --
const EggPetsRenderHelper = {}

-- Local Functions --
const function EvaluateRoamingSuspension(
	Pet: EggPetsStateHelper.PetVisual,
	ActiveCamera: Camera?,
	CompanionFrame: CFrame?,
	CompanionScale: number
): (boolean, number)
	local IsSuspended = Pet.model:GetAttribute("PetVisualHidden") == true or ActiveCamera == nil
	local ThrottleInterval = 0

	if ActiveCamera and not IsSuspended then
		const WorldPosition = if CompanionFrame then CompanionFrame.Position else Pet.model:GetPivot().Position
		const CameraDistance = (ActiveCamera.CFrame.Position - WorldPosition).Magnitude
		if CameraDistance > 90 then
			const ViewportPoint = ActiveCamera:WorldToViewportPoint(WorldPosition)
			const BoundingRadius = math.max(Pet.radius, Pet.height) * CompanionScale
			const ScreenPadding = BoundingRadius
				* ActiveCamera.ViewportSize.Y
				/ (2 * math.max(ViewportPoint.Z, 0.01) * math.tan(math.rad(ActiveCamera.FieldOfView * 0.5)))

			IsSuspended = ViewportPoint.Z <= 0
				or ViewportPoint.X < -ScreenPadding
				or ViewportPoint.X > ActiveCamera.ViewportSize.X + ScreenPadding
				or ViewportPoint.Y < -ScreenPadding
				or ViewportPoint.Y > ActiveCamera.ViewportSize.Y + ScreenPadding
			ThrottleInterval = if CompanionFrame then 0 elseif CameraDistance > 300 then 1 / 5 else 1 / 15
		end
	end

	return IsSuspended, ThrottleInterval
end

const function UpdateDiamondGleam(Pet: EggPetsStateHelper.PetVisual, ActiveCamera: Camera?)
	const GleamEmitter = Pet.gleam
	if not GleamEmitter then
		return
	end
	const ShouldEnable = ActiveCamera ~= nil
		and Pet.model:GetAttribute("PetVisualHidden") ~= true
		and (ActiveCamera.CFrame.Position - Pet.model:GetPivot().Position).Magnitude <= 300
		and Pet.model:GetAttribute("CosmeticSuspended") ~= true

	if GleamEmitter.Enabled ~= ShouldEnable then
		GleamEmitter.Enabled = ShouldEnable
		if not ShouldEnable then
			GleamEmitter:Clear()
		end
	end
end

const function UpdateWeightHoverTooltip(ActiveCamera: Camera?)
	const WeightLabel = EggPetsStateHelper.WeightLabel
	WeightLabel.Visible = false
	if next(EggPetsStateHelper.Pets) == nil then
		return
	end

	const LocalPlayer = Players.LocalPlayer
	const TouchState = EggPetsStateHelper.TouchWeight
	const IsTouch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	if
		not ActiveCamera
		or (IsTouch and (not TouchState or os.clock() >= TouchState.expires))
		or (not IsTouch and UserInputService.PreferredInput ~= Enum.PreferredInput.KeyboardAndMouse)
		or GuiService.MenuIsOpen
		or UserInputService:GetFocusedTextBox() ~= nil
	then
		return
	end

	const Pointer = if IsTouch and TouchState then TouchState.position else UserInputService:GetMouseLocation()
	const PlayerGui = LocalPlayer:FindFirstChildWhichIsA("PlayerGui")
	if not PlayerGui then
		return
	end

	for _, GuiHit: GuiObject in ipairs(PlayerGui:GetGuiObjectsAtPosition(Pointer.X, Pointer.Y)) do
		const IsBlockingImage = (GuiHit:IsA("ImageLabel") or GuiHit:IsA("ImageButton"))
			and GuiHit.ImageTransparency < 1
		if GuiHit ~= WeightLabel and (GuiHit.Active or GuiHit.BackgroundTransparency < 1 or IsBlockingImage) then
			return
		end
	end

	EggPetsStateHelper.HoverQuery.FilterDescendantsInstances = if LocalPlayer.Character
		then { LocalPlayer.Character }
		else {}
	const HoverRay = ActiveCamera:ViewportPointToRay(Pointer.X, Pointer.Y)
	const HitResult = Workspace:Raycast(HoverRay.Origin, HoverRay.Direction * 90, EggPetsStateHelper.HoverQuery)
	local Candidate: Instance? = if HitResult then HitResult.Instance else nil

	while Candidate and Candidate ~= Workspace do
		const PetId = Candidate:GetAttribute("PetId")
		const OwnerId = Candidate:GetAttribute("OwnerUserId")
		const HoveredPet = if type(PetId) == "string" and type(OwnerId) == "number"
			then EggPetsStateHelper.Pets[`{OwnerId}_{PetId}`]
			else nil

		if HoveredPet and HoveredPet.model == Candidate and (HoveredPet.mode == "Roaming" or HoveredPet.mode == "Held") then
			const WeightKg = HoveredPet.record:GetAttribute("WeightKg")
			if type(WeightKg) == "number" then
				WeightLabel.Text = NumberFormat(WeightKg, 2) .. "Kg"
				const TextBounds = WeightLabel.TextBounds
				WeightLabel.Position = UDim2.fromOffset(
					math.clamp(Pointer.X + 16, 8, math.max(8, ActiveCamera.ViewportSize.X - TextBounds.X - 8)),
					math.clamp(Pointer.Y + 18, 8, math.max(8, ActiveCamera.ViewportSize.Y - TextBounds.Y - 8))
				)
				WeightLabel.Visible = true
			end
			break
		end
		Candidate = Candidate.Parent
	end
end

-- Functions --
-- ============================================================================
-- 1. RENDERSTEP VISUAL & ANIMATION LOOP
-- ============================================================================

--[=[
	Executes one `EggPetVisuals` RenderStep frame across station discovery, egg growth, pet poses, and weight hover UI.

	@param DeltaTime Frame delta time in seconds.
]=]
function EggPetsRenderHelper.StepRenderFrame(DeltaTime: number)
	if EggPetsStateHelper.Stopped then
		return
	end

	const ActiveCamera = Workspace.CurrentCamera
	const ViewportSize = ActiveCamera and ActiveCamera.ViewportSize
	const NextLabelScale = if ViewportSize
		then math.clamp(math.min(ViewportSize.X, ViewportSize.Y) / 600, 0.72, 1)
		else 1
	const LabelScaleChanged = EggPetsStateHelper.PetLabelScale ~= NextLabelScale
	EggPetsStateHelper.PetLabelScale = NextLabelScale

	const ServerNow = Workspace:GetServerTimeNow()
	EggPetsStateHelper.PreparationBudget = 2
	EggPetsStateHelper.Elapsed += DeltaTime
	if EggPetsStateHelper.Elapsed >= 0.25 then
		EggPetsStateHelper.Elapsed = 0
		EggPetsDiscoveryHelper.DiscoverWorldState()
	end

	EggPetsEggUpdateHelper.StepEggs(ServerNow)

	for Key, Pet in EggPetsStateHelper.Pets do
		if LabelScaleChanged then
			EggPetsNameplateHelper.FitPetNameplate(Pet.nameplate)
		end

		const Record = Pet.record
		const OwnerId = Record:GetAttribute("OwnerUserId")
		const CompanionOwner = if type(OwnerId) == "number" and EggPetsStateHelper.Companions[OwnerId] == Pet
			then Players:GetPlayerByUserId(OwnerId)
			else nil

		local CompanionFrame: CFrame? = nil
		local CompanionScale = 1
		if CompanionOwner and Record:GetAttribute("Active") == true then
			CompanionFrame, CompanionScale = FlightCompanion.frame(
				Pet.model,
				CompanionOwner,
				Pet.minimum,
				Pet.maximum,
				Pet.rotation,
				ServerNow,
				DeltaTime
			)
		end

		const HomePlate = Pet.plate
		const IsHomeReady = HomePlate ~= nil
			and HomePlate:IsDescendantOf(Workspace)
			and Pet.patch ~= nil
			and Pet.patch.Parent == HomePlate

		if not Record:IsDescendantOf(game) or (not CompanionFrame and Pet.mode ~= "Held" and not IsHomeReady) then
			EggPetsGreetingHelper.ClearHeldPose(Pet)
			FlightCompanion.forget(Pet.model)
			Pet.model:Destroy()
			EggPetsStateHelper.Pets[Key] = nil
			continue
		end

		const TargetVisualMode = if CompanionFrame then "Companion" else Pet.mode
		if Pet.model:GetAttribute("VisualMode") ~= TargetVisualMode then
			Pet.model:SetAttribute("VisualMode", TargetVisualMode)
		end

		if CompanionFrame then
			if not Pet.companion then
				EggPetsGreetingHelper.ClearGreeting(Pet)
				Pet.model.Parent = Workspace
				Pet.companion = true
			end
			Pet.nameplate.Enabled = false
			if Pet.model:GetScale() ~= Pet.ratio * CompanionScale then
				Pet.model:ScaleTo(Pet.ratio * CompanionScale)
			end
		elseif Pet.companion then
			FlightCompanion.forget(Pet.model)
			Pet.companion = nil
			Pet.model.Parent = if Pet.mode == "Held" then Workspace else HomePlate
			Pet.nameplate.Enabled = Pet.mode == "Roaming" and Pet.model:GetAttribute("PetVisualHidden") ~= true
		end

		UpdateDiamondGleam(Pet, ActiveCamera)

		local UpdateInterval = 0
		if Pet.mode == "Roaming" then
			const IsSuspended, ResolvedInterval =
				EvaluateRoamingSuspension(Pet, ActiveCamera, CompanionFrame, CompanionScale)
			UpdateInterval = ResolvedInterval
			if Pet.model:GetAttribute("CosmeticSuspended") ~= IsSuspended then
				Pet.model:SetAttribute("CosmeticSuspended", IsSuspended)
			end
			if IsSuspended then
				if Pet.greeting then
					EggPetsGreetingHelper.ClearGreeting(Pet)
				end
				Pet.updateTime = 0
				continue
			end
		elseif Pet.model:GetAttribute("CosmeticSuspended") == true then
			Pet.model:SetAttribute("CosmeticSuspended", false)
		end

		Pet.updateTime += DeltaTime
		if Pet.updateTime < UpdateInterval then
			continue
		end

		const VisualDt = Pet.updateTime
		Pet.updateTime = 0
		const PetName = Record:GetAttribute("PetName") :: string
		const IsFlyingSpecies = not EggPetPools.pets[PetName].walk

		local WorldFrame = CompanionFrame
		local RevealScale = CompanionScale
		local IsFinished = false
		if not CompanionFrame then
			WorldFrame, RevealScale, IsFinished =
				EggPetsPoseHelper.EvaluatePetFrame(Pet, ServerNow, VisualDt, IsFlyingSpecies)
		end

		if IsFinished then
			FlightCompanion.forget(Pet.model)
			Pet.model:Destroy()
			EggPetsStateHelper.Pets[Key] = nil
			continue
		end

		if WorldFrame then
			Pet.model:PivotTo(WorldFrame)
		end

		EggPetsRigHelper.SampleAnimationPose(Pet, PetName, CompanionFrame ~= nil, RevealScale, ServerNow)
	end

	UpdateWeightHoverTooltip(ActiveCamera)
end

return EggPetsRenderHelper
