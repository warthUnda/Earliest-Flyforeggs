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
const ApexCargoDisplayHelper = require(script.Parent.ApexCargoDisplayHelper)
const ApexCargoRiderHelper = require(script.Parent.ApexCargoRiderHelper)

-- Configs --
const VISIBILITY_RANGE = ApexCargoDisplayHelper.RANGE
const EGG_EXTENT = ApexCargoDisplayHelper.EGG_EXTENT
const TRANSFER_SECONDS = ApexCargoDisplayHelper.TRANSFER_SECONDS
const RENDER_STEP_KEY = "FlyForeverApexCargo"

-- Functions --
-- ============================================================================
-- 1. APEX CARGO PRESENTATION CONTROLLER
-- ============================================================================

--[=[
	Starts the client-side slung apex cargo and landing-arc presentation controller across all players.
	@return any -- Janitor instance managing all cargo visuals and RenderStep bindings.
]=]
const function Start(): any
	const Cleanup = Janitor.new()
	const CargoFolder = Instance.new("Folder")
	CargoFolder.Name = "LocalApexCargo"
	CargoFolder.Parent = Workspace
	Cleanup:Add(CargoFolder)

	const Riders = {} :: { [Player]: ApexCargoDisplayHelper.Rider }
	const PendingLandings = {} :: { [Model]: boolean }

	const function AddPlayer(TargetPlayer: Player)
		ApexCargoRiderHelper.BindPlayer(TargetPlayer, Cleanup, Riders)
	end

	Cleanup:Add(Players.PlayerAdded:Connect(AddPlayer))
	Cleanup:Add(Players.PlayerRemoving:Connect(function(TargetPlayer: Player)
		Cleanup:Remove(TargetPlayer)
	end))
	for _, TargetPlayer: Player in Players:GetPlayers() do
		AddPlayer(TargetPlayer)
	end

	const function QueueLanding(Candidate: Instance)
		if Candidate:IsA("Model") and Candidate.Name == "ApexLandingEgg" then
			PendingLandings[Candidate] = true
		end
	end
	Cleanup:Add(Workspace.ChildAdded:Connect(QueueLanding))
	for _, Child: Instance in Workspace:GetChildren() do
		QueueLanding(Child)
	end

	Cleanup:Add(ReplicatedStorage.DescendantAdded:Connect(function(Descendant: Instance)
		const ParentInst = Descendant.Parent
		const IsEggAsset = Descendant.Name == "Eggs"
			or Descendant.Name == "Epic Eggs"
			or Descendant.Name == "Legendary Eggs"
			or (ParentInst ~= nil and (ParentInst.Name == "Epic Eggs" or ParentInst.Name == "Legendary Eggs"))
		if IsEggAsset then
			for _, RiderState: ApexCargoDisplayHelper.Rider in Riders do
				RiderState.dirty = true
			end
		end
	end))

	local NextVisibilityAt = 0
	RunService:BindToRenderStep(RENDER_STEP_KEY, Enum.RenderPriority.Last.Value, function()
		const Now = Workspace:GetServerTimeNow()
		for LandingModel: Model in PendingLandings do
			if not LandingModel.Parent then
				PendingLandings[LandingModel] = nil
			elseif
				LandingModel.PrimaryPart
				and type(LandingModel:GetAttribute("OwnerUserId")) == "number"
				and type(LandingModel:GetAttribute("EggId")) == "string"
			then
				PendingLandings[LandingModel] = nil
				ApexCargoRiderHelper.HandleLandingAdded(LandingModel, Riders)
			end
		end

		const VisibilityDue = Now >= NextVisibilityAt
		if VisibilityDue then
			NextVisibilityAt = Now + 0.2
		end

		local CreatedThisFrame = 0
		for _, RiderState: ApexCargoDisplayHelper.Rider in Riders do
			const WasDirty = RiderState.dirty
			if WasDirty then
				ApexCargoRiderHelper.ReconcileRider(RiderState)
			end

			const MountAtt = RiderState.mount
			const CargoInfo = RiderState.cargo
			const IsRiderAlive = RiderState.humanoid ~= nil and RiderState.humanoid.Health > 0
			const LandingState = RiderState.landing

			if LandingState then
				if not IsRiderAlive or not LandingState.model.Parent then
					ApexCargoRiderHelper.ClearLanding(RiderState)
				else
					if not LandingState.done then
						const T = math.clamp((Now - LandingState.started) / TRANSFER_SECONDS, 0, 1)
						const Eased = T * T * (3 - 2 * T)
						if math.abs(LandingState.ratio - 1) > 0.001 then
							const CurrentRatio = LandingState.ratio + (1 - LandingState.ratio) * Eased
							LandingState.model:ScaleTo(LandingState.scale * CurrentRatio)
						end
						const ArcOffset = Vector3.yAxis * math.sin(T * math.pi)
						LandingState.model:PivotTo(LandingState.from:Lerp(LandingState.target, Eased) + ArcOffset)
						LandingState.done = T == 1
						if LandingState.done then
							LandingState.model:ScaleTo(LandingState.scale)
							LandingState.model:PivotTo(LandingState.target)
						end
					end
					continue
				end
			end

			if
				not IsRiderAlive
				or not MountAtt
				or not MountAtt.Parent
				or not RiderState.glider
				or not RiderState.glider.Parent
				or not MountAtt:IsDescendantOf(RiderState.glider)
				or not RiderState.root
				or not RiderState.root.Parent
				or not RiderState.root:IsDescendantOf(Workspace)
			then
				ApexCargoRiderHelper.ClearDisplay(RiderState)
				continue
			end

			if VisibilityDue or WasDirty then
				const CurrentCamera = Workspace.CurrentCamera
				const IsNearby = RiderState.player == Players.LocalPlayer
					or (CurrentCamera ~= nil and (RiderState.root.Position - CurrentCamera.CFrame.Position).Magnitude <= VISIBILITY_RANGE)
				if not IsNearby or not CargoInfo then
					ApexCargoRiderHelper.ClearDisplay(RiderState)
				elseif not RiderState.display and CreatedThisFrame < 2 then
					const CreatedDisplay = ApexCargoDisplayHelper.CreateDisplay(CargoInfo, MountAtt)
					if CreatedDisplay then
						CreatedThisFrame += 1
						const DisplayModel = CreatedDisplay.model
						DisplayModel.Name = tostring(RiderState.player.UserId)
						RiderState.display = CreatedDisplay
						RiderState.cleanup:Add(DisplayModel, "Destroy", "Display")
						DisplayModel:PivotTo(MountAtt.WorldCFrame)
						DisplayModel.Parent = CargoFolder
					end
				end
			end

			const ActiveDisplay = RiderState.display
			if ActiveDisplay then
				if RiderState.newClaim then
					const ClaimOrigin = RiderState.claimOrigin
					const ClaimAge = if RiderState.claimAt then Now - RiderState.claimAt else math.huge
					if ClaimAge >= TRANSFER_SECONDS then
						RiderState.newClaim = false
					elseif ClaimAge >= 0 and typeof(ClaimOrigin) == "Vector3" then
						ActiveDisplay.origin = ClaimOrigin
						ActiveDisplay.claimAt = RiderState.claimAt
						RiderState.newClaim = false
					end
				end

				local TargetFrame = MountAtt.WorldCFrame
				if ActiveDisplay.origin and ActiveDisplay.claimAt then
					const T = math.clamp((Now - ActiveDisplay.claimAt) / TRANSFER_SECONDS, 0, 1)
					const Eased = T * T * (3 - 2 * T)
					ActiveDisplay.model:ScaleTo(1 + (12.5 / EGG_EXTENT - 1) * (1 - Eased))
					const ArcPosition = ActiveDisplay.origin:Lerp(TargetFrame.Position, Eased)
						+ Vector3.yAxis * (math.sin(T * math.pi) * 1.5)
					TargetFrame = CFrame.new(ArcPosition) * TargetFrame.Rotation
					if T == 1 then
						ActiveDisplay.origin = nil
						ActiveDisplay.claimAt = nil
					end
				end

				ActiveDisplay.model:PivotTo(TargetFrame)
				const StrapsEnabled = not ActiveDisplay.origin and not RiderState.newClaim
				if StrapsEnabled ~= ActiveDisplay.strapsEnabled then
					ActiveDisplay.strapsEnabled = StrapsEnabled
					for _, StrapBeam: Beam in ActiveDisplay.beams do
						StrapBeam.Enabled = StrapsEnabled
					end
				end
			end
		end
	end)

	Cleanup:Add(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_KEY)
	end, true)
	return Cleanup
end

return {
	start = Start,
}
