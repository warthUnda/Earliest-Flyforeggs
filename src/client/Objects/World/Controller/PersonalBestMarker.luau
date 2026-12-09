--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const SystemsConfigs = require(ReplicatedStorage.Shared.SystemsConfigs)
const PersonalBestMarkerHelper = require(script.Parent.PersonalBestMarkerHelper)

-- Configs --
const COURSE_DIRECTION = SystemsConfigs.CourseLayout.Direction
const VISIBILITY_RANGE = PersonalBestMarkerHelper.RANGE

-- Functions --
-- ============================================================================
-- 1. PERSONAL BEST MARKER MOUNTING & SESSION WATCHER
-- ============================================================================

--[=[
	Mounts a personal best horizon gate and crossing toast tracker for an active GlideSession.
	@param TargetPlayer Player -- Player executing the glide run.
	@param Root BasePart -- Rider HumanoidRootPart.
	@param Session Instance -- Replicated GlideSession folder carrying RecordOrigin and RecordDistance.
	@return any -- Janitor instance managing the marker model, toast, and RenderStepped loop.
]=]
const function Mount(TargetPlayer: Player, Root: BasePart, Session: Instance): any
	const Cleanup = Janitor.new()
	const Origin = Session:GetAttribute("RecordOrigin")
	const RecordDistance = Session:GetAttribute("RecordDistance")
	if
		typeof(Origin) ~= "Vector3"
		or type(RecordDistance) ~= "number"
		or not (RecordDistance > 0 and RecordDistance < math.huge)
	then
		return Cleanup
	end

	const Visual = PersonalBestMarkerHelper.BuildGate(RecordDistance, Origin)
	Cleanup:Add(Visual.model)

	const TargetPlane = Origin + COURSE_DIRECTION * RecordDistance
	local CrossedAt: number? = nil
	local FadeLevel = -1
	local BadgeWidth = 136
	local Toast: ScreenGui? = nil
	const CharacterParent = Root.Parent
	const HumanoidObj = if CharacterParent then CharacterParent:FindFirstChildOfClass("Humanoid") else nil

	Cleanup:Add(RunService.RenderStepped:Connect(function()
		if Session.Parent ~= Root or not Root.Parent or not HumanoidObj or HumanoidObj.Health <= 0 then
			Visual.model.Parent = nil
			return
		end

		const Progress = (Root.Position - Origin):Dot(COURSE_DIRECTION)
		const Remaining = RecordDistance - Progress
		if Remaining < 0 and not CrossedAt then
			CrossedAt = os.clock()
			Visual.model:SetAttribute("Crossed", true)
			Toast = PersonalBestMarkerHelper.SpawnToast(TargetPlayer, RecordDistance, Cleanup)
		end

		const Elapsed = if CrossedAt then os.clock() - CrossedAt else 0
		if Toast and Elapsed > 1.8 then
			const Holder = Toast:FindFirstChildOfClass("Frame")
			if Holder then
				Holder.Position = UDim2.fromScale(0.5, 0.15 - math.min((Elapsed - 1.8) / 0.35, 1) * 0.4)
			end
			if Elapsed > 2.15 then
				Toast:Destroy()
				Toast = nil
			end
		end

		if Remaining > VISIBILITY_RANGE or Remaining < -160 or Elapsed > 0.65 then
			Visual.model.Parent = nil
			return
		end

		const ApproachOpacity = math.clamp((VISIBILITY_RANGE - Remaining) / 700, 0, 1)
		const PostCrossOpacity = 1 - math.clamp(Elapsed / 0.65, 0, 1)
		const Opacity = math.min(ApproachOpacity, PostCrossOpacity)

		const Proximity = 1 - math.clamp(math.abs(Remaining) / 1500, 0, 1)
		local Width = 136 + 64 * Proximity * Proximity * (3 - 2 * Proximity)
		const CurrentCamera = Workspace.CurrentCamera
		if CurrentCamera and CurrentCamera.ViewportSize.X > 0 then
			Width = math.min(Width, CurrentCamera.ViewportSize.X * 0.34)
		end
		Width = math.floor(Width + 0.5)
		if Width ~= BadgeWidth then
			BadgeWidth = Width
			Visual.gui.Size = UDim2.fromOffset(Width, math.floor(Width * 0.34 + 0.5))
		end

		const Level = math.floor(Opacity * 32)
		if Level ~= FadeLevel then
			FadeLevel = Level
			const Alpha = Level / 32
			for Index, PartItem: BasePart in Visual.parts do
				PartItem.Transparency = 1 - (1 - Visual.baseTransparency[Index]) * Alpha
			end
			Visual.panel.BackgroundTransparency = 1 - Alpha
			Visual.heading.TextTransparency = 1 - Alpha
			Visual.distanceLabel.TextTransparency = 1 - Alpha
			for _, StrokeItem: UIStroke in Visual.strokes do
				StrokeItem.Transparency = 1 - Alpha
			end
			Visual.gui.Enabled = Level > 4
		end

		const Offset = Root.Position - TargetPlane
		const Center = TargetPlane + Offset - COURSE_DIRECTION * Offset:Dot(COURSE_DIRECTION)
		Visual.model:PivotTo(CFrame.lookAt(Center, Center + COURSE_DIRECTION))

		if CurrentCamera then
			const PlaneDistance = (Center - CurrentCamera.CFrame.Position):Dot(COURSE_DIRECTION)
			const LabelDepth = math.max(PlaneDistance, 600)
			Visual.anchor.Position = Center
				+ COURSE_DIRECTION * (LabelDepth - PlaneDistance)
				+ Vector3.yAxis * (CurrentCamera.CFrame.Position.Y - Center.Y + LabelDepth * 0.22)
		end
		Visual.model.Parent = Workspace
	end))

	return Cleanup
end

--[=[
	Starts watching LocalPlayer character spawns and GlideSession attributes to automatically mount personal best markers.
	@return any -- Root Janitor instance managing character and ride marker lifecycles.
]=]
const function Start(): any
	const Cleanup = Janitor.new()
	const RideCleanup = Janitor.new()
	const CharacterCleanup = Janitor.new()
	Cleanup:Add(RideCleanup, "Destroy")
	Cleanup:Add(CharacterCleanup, "Destroy")

	const LocalPlayer = Players.LocalPlayer :: Player
	local ActiveSession: Instance? = nil

	const function BindCharacter(Character: Model)
		CharacterCleanup:Cleanup()
		RideCleanup:Cleanup()
		ActiveSession = nil

		const function RefreshSession()
			const Root = Character:FindFirstChild("HumanoidRootPart")
			const Session = if Root then Root:FindFirstChild("GlideSession") else nil
			if Session == ActiveSession then
				return
			end
			RideCleanup:Cleanup()
			ActiveSession = Session

			if Root and Root:IsA("BasePart") and Session then
				local Mounted = false
				const function TryAttach()
					if
						not Mounted
						and typeof(Session:GetAttribute("RecordOrigin")) == "Vector3"
						and type(Session:GetAttribute("RecordDistance")) == "number"
					then
						Mounted = true
						RideCleanup:Add(Mount(LocalPlayer, Root, Session), "Destroy")
					end
				end
				RideCleanup:Add(Session:GetAttributeChangedSignal("RecordOrigin"):Connect(TryAttach))
				RideCleanup:Add(Session:GetAttributeChangedSignal("RecordDistance"):Connect(TryAttach))
				TryAttach()
			end
		end

		CharacterCleanup:Add(Character.DescendantAdded:Connect(function(Item: Instance)
			if Item.Name == "GlideSession" or Item.Name == "HumanoidRootPart" then
				RefreshSession()
			end
		end))
		CharacterCleanup:Add(Character.DescendantRemoving:Connect(function(Item: Instance)
			if Item == ActiveSession then
				RideCleanup:Cleanup()
				ActiveSession = nil
			end
		end))
		RefreshSession()
	end

	Cleanup:Add(LocalPlayer.CharacterAdded:Connect(BindCharacter))
	Cleanup:Add(LocalPlayer.CharacterRemoving:Connect(function()
		CharacterCleanup:Cleanup()
		RideCleanup:Cleanup()
		ActiveSession = nil
	end))
	if LocalPlayer.Character then
		BindCharacter(LocalPlayer.Character)
	end

	return Cleanup
end

return {
	start = Start,
	mount = Mount,
}
