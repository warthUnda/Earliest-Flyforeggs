--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const GlideMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GlideMath)
const RusticAssets = require(ReplicatedStorage.Shared.Utilities.UI.Core.RusticAssets)

-- Configs --
const FOV_RATE = GlideMath.Tuning.FovRate
const BURST_DURATION = 0.45
const HIGH_SPEED_THRESHOLD = 500
const FOV_BOOST_DEGREES = 14
const FRAME_CYCLE_SECONDS = 0.15
const FRAME_STEP_SECONDS = 0.05

export type Controller = {
	burst: () -> (),
	reset: () -> (),
	update: (deltaTime: number, root: BasePart?, sled: BasePart?, gliding: boolean, speed: number) -> (),
	destroy: () -> (),
}

-- Functions --
-- ============================================================================
-- 1. SPEED LINES OVERLAY & FOV CONTROLLER
-- ============================================================================

--[=[
	Mounts the full-screen speed-lines overlay and dynamic FOV controller in PlayerGui.
	@param TargetPlayerGui PlayerGui -- Local player's PlayerGui container.
	@return Controller -- Mounted speed-lines controller handle.
]=]
const function Mount(TargetPlayerGui: PlayerGui): Controller
	const Gui = Instance.new("ScreenGui")
	Gui.Name = "SpeedLinesGui"
	Gui.ResetOnSpawn = false
	Gui.DisplayOrder = 5
	Gui.ScreenInsets = Enum.ScreenInsets.None
	Gui.Enabled = false

	const Frames = {} :: { ImageLabel }
	for Index: number, ImageAsset: string in RusticAssets.SpeedLines do
		const FrameLabel = Instance.new("ImageLabel")
		FrameLabel.Name = `Frame{Index}`
		FrameLabel.Size = UDim2.fromScale(1, 1)
		FrameLabel.BackgroundTransparency = 1
		FrameLabel.ImageTransparency = 1
		FrameLabel.Image = ImageAsset
		FrameLabel.ScaleType = Enum.ScaleType.Stretch
		FrameLabel.Active = false
		FrameLabel.Selectable = false
		FrameLabel.Visible = false
		FrameLabel.Parent = Gui
		Frames[Index] = FrameLabel
	end
	Gui.Parent = TargetPlayerGui

	local Owner: BasePart? = nil
	local SeenSled: BasePart? = nil
	local RampHeld = false
	local BurstLeft = 0
	local Alpha = 0
	local AnimationTime = 0
	local VisibleFrame = 0
	local PendingFrame = 0
	local BoundCamera: Camera? = nil
	local SavedFov: number? = nil

	const function RestoreFov()
		if BoundCamera and SavedFov then
			BoundCamera.FieldOfView = SavedFov
		end
		BoundCamera = nil
		SavedFov = nil
	end

	const function Reset()
		RestoreFov()
		Owner = nil
		SeenSled = nil
		RampHeld = false
		BurstLeft = 0
		Alpha = 0
		AnimationTime = 0
		Gui.Enabled = false
		if VisibleFrame > 0 then
			Frames[VisibleFrame].Visible = false
		end
		if PendingFrame > 0 then
			Frames[PendingFrame].Visible = false
		end
		VisibleFrame = 0
		PendingFrame = 0
	end

	const function Update(DeltaTime: number, Root: BasePart?, Sled: BasePart?, Gliding: boolean, Speed: number)
		if not Root then
			if Owner or Alpha > 0 or BurstLeft > 0 then
				Reset()
			end
			return
		end
		if Owner and Owner ~= Root then
			Reset()
		end
		Owner = Root

		if Sled and Sled ~= SeenSled then
			SeenSled = Sled
			RampHeld = false
		end
		if Sled and not RampHeld then
			const Multiplier = Sled:GetAttribute("BoosterMult")
			RampHeld = type(Multiplier) == "number" and Multiplier > 1
		end
		if Gliding then
			RampHeld = false
		end

		const Dt = math.clamp(DeltaTime, 0, 0.1)
		const Active = RampHeld or BurstLeft > 0 or Speed > HIGH_SPEED_THRESHOLD
		BurstLeft = math.max(0, BurstLeft - Dt)
		Alpha = math.clamp(Alpha + (if Active then Dt / 0.08 else -Dt / 0.2), 0, 1)

		const CurrentCamera = Workspace.CurrentCamera
		if BoundCamera ~= CurrentCamera then
			RestoreFov()
			BoundCamera = CurrentCamera
			SavedFov = if CurrentCamera then CurrentCamera.FieldOfView else nil
		end
		if BoundCamera and SavedFov then
			const BaseFov = if Gliding then GlideMath.fov(Speed) else SavedFov
			const TargetFov = BaseFov + FOV_BOOST_DEGREES * Alpha
			BoundCamera.FieldOfView += (TargetFov - BoundCamera.FieldOfView) * (1 - math.exp(-FOV_RATE * Dt))
		end
		if Alpha == 0 then
			Gui.Enabled = false
			return
		end

		AnimationTime = (AnimationTime + Dt) % FRAME_CYCLE_SECONDS
		const NextIndex = math.min(#Frames, math.floor(AnimationTime / FRAME_STEP_SECONDS) + 1)
		const Transparency = 1 - Alpha
		if PendingFrame > 0 and PendingFrame ~= NextIndex then
			Frames[PendingFrame].Visible = false
			PendingFrame = 0
		end
		if NextIndex ~= VisibleFrame then
			const CandidateFrame = Frames[NextIndex]
			CandidateFrame.Visible = true
			CandidateFrame.ImageTransparency = Transparency
			if CandidateFrame.IsLoaded then
				if VisibleFrame > 0 then
					Frames[VisibleFrame].Visible = false
				end
				VisibleFrame = NextIndex
				PendingFrame = 0
			else
				PendingFrame = NextIndex
			end
		end
		if VisibleFrame > 0 and Frames[VisibleFrame].ImageTransparency ~= Transparency then
			Frames[VisibleFrame].ImageTransparency = Transparency
		end
		Gui.Enabled = true
	end

	return {
		burst = function()
			BurstLeft = BURST_DURATION
		end,
		reset = Reset,
		update = Update,
		destroy = function()
			Reset()
			Gui:Destroy()
		end,
	}
end

return {
	mount = Mount,
}
