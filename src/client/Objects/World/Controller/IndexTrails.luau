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
const IndexTrailsHelper = require(script.Parent.IndexTrailsHelper)

-- Configs --
const PIECES = IndexTrailsHelper.PIECES
const EMITTER_OFFSET = Vector3.new(0, -0.8, 1.1)

-- Functions --
-- ============================================================================
-- 1. INDEX COMPLETION TRAIL CONTROLLER
-- ============================================================================

--[=[
	Starts the multi-segment Bezier wake trail controller for players with EquippedIndexTrail active.
	@return () -> () -- Teardown callback destroying all bound trail attachments, beams, and connections.
]=]
const function Start(): () -> ()
	const Cleanup = Janitor.new()
	const ActiveWakes = {} :: { [Player]: IndexTrailsHelper.Wake }

	const function BindPlayer(TargetPlayer: Player)
		const Session = Janitor.new()
		Cleanup:Add(Session, "Destroy", TargetPlayer)
		const CharacterCleanup = Janitor.new()
		const TrailCleanup = Janitor.new()
		Session:Add(CharacterCleanup, "Destroy")
		Session:Add(TrailCleanup, "Destroy")

		local CurrentCharacter: Model? = nil

		const function RebuildTrail()
			TrailCleanup:Cleanup()
			const Zone = TargetPlayer:GetAttribute("EquippedIndexTrail")
			const CharacterModel = CurrentCharacter
			if
				type(Zone) ~= "number"
				or not IndexTrailsHelper.TrailColors[Zone]
				or not CharacterModel
				or not CharacterModel:IsDescendantOf(Workspace)
			then
				return
			end

			const Root = CharacterModel:FindFirstChild("HumanoidRootPart")
			const HumanoidObj = CharacterModel:FindFirstChildOfClass("Humanoid")
			if not Root or not Root:IsA("BasePart") or not HumanoidObj or HumanoidObj.Health <= 0 then
				return
			end

			const Knots = {} :: { Attachment }
			for Knot = 1, PIECES + 1 do
				const KnotAtt = Instance.new("Attachment")
				KnotAtt.Name = if Knot == 1
					then "IndexTrailHead"
					elseif Knot == PIECES + 1 then "IndexTrailTail"
					else `IndexTrailKnot{Knot - 1}`
				KnotAtt.Parent = Root
				TrailCleanup:Add(KnotAtt)
				Knots[Knot] = KnotAtt
			end

			const Beams = {} :: { { Beam } }
			for LayerIndex, Layer: IndexTrailsHelper.LayerDefinition in IndexTrailsHelper.Layers do
				const Row = {} :: { Beam }
				for Piece = 1, PIECES do
					const TrailBeam = Instance.new("Beam")
					TrailBeam.Name = Layer.name
					TrailBeam.Attachment0 = Knots[Piece]
					TrailBeam.Attachment1 = Knots[Piece + 1]
					TrailBeam.Color = IndexTrailsHelper.Palettes[Zone][Piece]
					TrailBeam.Texture = Layer.texture
					TrailBeam.TextureMode = if Layer.flow then Enum.TextureMode.Wrap else Enum.TextureMode.Stretch
					TrailBeam.TextureLength = if Layer.flow then 12 else 1 / PIECES
					TrailBeam.TextureSpeed = 0
					TrailBeam:SetTextureOffset(-(Piece - 1) / PIECES)
					TrailBeam.Width0 = Layer.width * (1 - (Piece - 1) / PIECES)
					TrailBeam.Width1 = Layer.width * (1 - Piece / PIECES)
					TrailBeam.Segments = 4
					TrailBeam.FaceCamera = true
					TrailBeam.LightEmission = 1
					TrailBeam.LightInfluence = 0
					TrailBeam.Transparency = IndexTrailsHelper.Fades[LayerIndex][Piece]
					TrailBeam.LocalTransparencyModifier = 1
					TrailBeam.Enabled = false
					TrailBeam:SetAttribute("RewardZone", Zone)
					TrailBeam:SetAttribute("PathPiece", Piece)
					TrailBeam.Parent = Root
					TrailCleanup:Add(TrailBeam)
					Row[Piece] = TrailBeam
				end
				Beams[LayerIndex] = Row
			end

			const WakeState: IndexTrailsHelper.Wake = {
				root = Root,
				humanoid = HumanoidObj,
				knots = Knots,
				beams = Beams,
				path = IndexTrailsHelper.NewPath(Root.CFrame:PointToWorldSpace(EMITTER_OFFSET), os.clock()),
				position = Root.Position,
				resumeAt = 0,
				riding = false,
			}
			ActiveWakes[TargetPlayer] = WakeState
			TrailCleanup:Add(function()
				if ActiveWakes[TargetPlayer] == WakeState then
					ActiveWakes[TargetPlayer] = nil
				end
			end, true)

			const function ClearTransition()
				const Now = os.clock()
				WakeState.resumeAt = Now + 0.1
				WakeState.position = Root.Position
				IndexTrailsHelper.ClearPath(WakeState.path, Root.CFrame:PointToWorldSpace(EMITTER_OFFSET), Now)
				for _, Row: { Beam } in Beams do
					for _, TrailBeam: Beam in Row do
						TrailBeam.Enabled = false
						TrailBeam.LocalTransparencyModifier = 1
					end
				end
			end

			TrailCleanup:Add(HumanoidObj.Died:Connect(ClearTransition))

			const function UpdatePhase()
				const Phase = TargetPlayer:GetAttribute("UiRunPhase")
				WakeState.riding = (Phase == "gliding" or Phase == "sliding")
					and TargetPlayer:GetAttribute("UiAtStation") ~= true
				if not WakeState.riding then
					ClearTransition()
				end
			end

			TrailCleanup:Add(TargetPlayer:GetAttributeChangedSignal("UiAtStation"):Connect(UpdatePhase))
			TrailCleanup:Add(TargetPlayer:GetAttributeChangedSignal("UiRunPhase"):Connect(UpdatePhase))
			UpdatePhase()
		end

		const function BindCharacter(CharacterModel: Model?)
			CharacterCleanup:Cleanup()
			CurrentCharacter = CharacterModel
			if CharacterModel then
				CharacterCleanup:Add(CharacterModel.ChildAdded:Connect(function(Child: Instance)
					if Child.Name == "HumanoidRootPart" or Child:IsA("Humanoid") then
						RebuildTrail()
					end
				end))
				CharacterCleanup:Add(CharacterModel.ChildRemoved:Connect(function(Child: Instance)
					if Child.Name == "HumanoidRootPart" or Child:IsA("Humanoid") then
						RebuildTrail()
					end
				end))
				CharacterCleanup:Add(CharacterModel.AncestryChanged:Connect(RebuildTrail))
			end
			RebuildTrail()
		end

		Session:Add(TargetPlayer.CharacterAdded:Connect(BindCharacter))
		Session:Add(TargetPlayer.CharacterRemoving:Connect(function()
			BindCharacter(nil)
		end))
		Session:Add(TargetPlayer:GetAttributeChangedSignal("EquippedIndexTrail"):Connect(RebuildTrail))
		BindCharacter(TargetPlayer.Character)
	end

	Cleanup:Add(Players.PlayerAdded:Connect(BindPlayer))
	Cleanup:Add(Players.PlayerRemoving:Connect(function(TargetPlayer: Player)
		Cleanup:Remove(TargetPlayer)
	end))
	for _, TargetPlayer: Player in Players:GetPlayers() do
		BindPlayer(TargetPlayer)
	end

	Cleanup:Add(RunService.RenderStepped:Connect(function(Dt: number)
		if Dt <= 0 then
			return
		end
		const Now = os.clock()
		for _, WakeState: IndexTrailsHelper.Wake in ActiveWakes do
			const Root = WakeState.root
			const Displacement = Root.Position - WakeState.position
			WakeState.position = Root.Position
			if not WakeState.riding then
				continue
			end

			local Velocity = Root.AssemblyLinearVelocity
			if Velocity.Magnitude < 1 then
				Velocity = Displacement / Dt
			end
			const Speed = Velocity.Magnitude
			const CanMove = WakeState.humanoid.Health > 0 and Now >= WakeState.resumeAt
			const Origin = Root.CFrame:PointToWorldSpace(EMITTER_OFFSET)
			const WakePath = WakeState.path
			const StepDistance = Displacement.Magnitude

			if not CanMove or StepDistance > math.max(150, Root.AssemblyLinearVelocity.Magnitude * Dt * 3) then
				IndexTrailsHelper.ClearPath(WakePath, Origin, Now)
			else
				IndexTrailsHelper.UpdatePath(WakePath, Origin, Now, Dt, Speed)
			end

			const IsVisible = WakePath.fade > 0 and WakePath.length > 0.1 and WakePath.count > 1
			if IsVisible then
				IndexTrailsHelper.SamplePath(WakePath)
				for Knot, KnotAtt: Attachment in WakeState.knots do
					const WorldKnot = IndexTrailsHelper.KnotFrame(WakePath.knots[Knot], WakePath.tangents[Knot])
					KnotAtt.CFrame = Root.CFrame:ToObjectSpace(WorldKnot)
				end
			end

			for LayerIndex, Row: { Beam } in WakeState.beams do
				const IsFlowLayer = IndexTrailsHelper.Layers[LayerIndex].flow
				for Piece, TrailBeam: Beam in Row do
					TrailBeam.Enabled = IsVisible
					if IsVisible then
						TrailBeam.LocalTransparencyModifier = 1 - WakePath.fade
						TrailBeam.CurveSize0 = WakePath.handles[Piece]
						TrailBeam.CurveSize1 = WakePath.handles[Piece + 1]
						if IsFlowLayer then
							TrailBeam:SetTextureOffset((Now * 1.2 - WakePath.length * (Piece - 1) / PIECES / 12) % 1)
						end
					end
				end
			end
		end
	end))

	return function()
		Cleanup:Destroy()
	end
end

return {
	start = Start,
}
