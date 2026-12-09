--!strict
--!native
--!optimize 2

-- Services --
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const OUTLINE_COLOR = Color3.fromRGB(25, 22, 30)
const RING_SEGMENTS = 64
const OUTLINE_THICKNESS = 3
const MAX_RENDER_DISTANCE = 512
const TARGET_PART_NAMES = { "Button", "Bezel", "Base" }
const RING_SIGNS = { -1, 1 }
const OUTLINE_SUFFIXES = { "", "Sides" }

type OutlineRecord = {
	Part: BasePart,
	Mesh: CylinderMesh,
	Rings: WireframeHandleAdornment,
	Sides: WireframeHandleAdornment,
	Frame: CFrame?,
	Size: Vector3?,
	Offset: Vector3?,
	View: Vector3?,
}

-- Variables --
local StepConnection: RBXScriptConnection? = nil

-- Tables --
const ActiveRecords = {} :: { [WireframeHandleAdornment]: OutlineRecord }
const ButtonOutline = {}

-- Local Functions --
const function RebuildRingPaths(Rings: WireframeHandleAdornment, Frame: CFrame, Size: Vector3, Offset: Vector3)
	Rings:Clear()
	const RingPoints = table.create(RING_SEGMENTS) :: { Vector3 }
	const HalfX = Size.X * 0.5
	const HalfY = Size.Y * 0.5
	const HalfZ = Size.Z * 0.5
	const AngleStep = (math.pi * 2) / RING_SEGMENTS

	for _, VerticalSign: number in ipairs(RING_SIGNS) do
		for Index = 1, RING_SEGMENTS do
			const Angle = (Index - 1) * AngleStep
			const LocalPoint = Offset + Vector3.new(math.cos(Angle) * HalfX, VerticalSign * HalfY, math.sin(Angle) * HalfZ)
			RingPoints[Index] = Frame:PointToWorldSpace(LocalPoint)
		end
		Rings:AddPath(RingPoints, true)
	end
end

const function RebuildSilhouetteSides(
	Sides: WireframeHandleAdornment,
	Frame: CFrame,
	Size: Vector3,
	Offset: Vector3,
	ViewPosition: Vector3
)
	Sides:Clear()
	const RelativeView = Frame:PointToObjectSpace(ViewPosition) - Offset
	const HalfX = Size.X * 0.5
	const HalfY = Size.Y * 0.5
	const HalfZ = Size.Z * 0.5
	const NormalizedX = RelativeView.X / HalfX
	const NormalizedZ = RelativeView.Z / HalfZ
	const NormalizedDistance = math.sqrt(NormalizedX * NormalizedX + NormalizedZ * NormalizedZ)
	if NormalizedDistance <= 1 then
		return
	end

	const CenterAngle = math.atan2(NormalizedZ, NormalizedX)
	const TangentAngle = math.acos(1 / NormalizedDistance)
	const VerticalOffset = Vector3.yAxis * HalfY

	for _, Theta: number in ipairs({ CenterAngle - TangentAngle, CenterAngle + TangentAngle }) do
		const EdgeCenter = Offset + Vector3.new(math.cos(Theta) * HalfX, 0, math.sin(Theta) * HalfZ)
		Sides:AddLine(
			Frame:PointToWorldSpace(EdgeCenter - VerticalOffset),
			Frame:PointToWorldSpace(EdgeCenter + VerticalOffset)
		)
	end
end

const function StepOutlines()
	const ActiveCamera = Workspace.CurrentCamera
	if not ActiveCamera then
		return
	end

	const ViewPosition = ActiveCamera.CFrame.Position
	for _, Record in ActiveRecords do
		const Part = Record.Part
		const Mesh = Record.Mesh
		const Rings = Record.Rings
		const Sides = Record.Sides

		const IsCulled = not Rings.Visible
			or Part.LocalTransparencyModifier >= 1
			or not Part:IsDescendantOf(Workspace)
			or (Part.Position - ViewPosition).Magnitude > MAX_RENDER_DISTANCE

		if IsCulled then
			if Record.View then
				Sides:Clear()
				Record.View = nil
			end
			continue
		end

		const CurrentFrame = Part.CFrame
		const CurrentSize = Part.Size * Mesh.Scale
		const CurrentOffset = Mesh.Offset
		const GeometryChanged = CurrentFrame ~= Record.Frame
			or CurrentSize ~= Record.Size
			or CurrentOffset ~= Record.Offset

		if GeometryChanged then
			RebuildRingPaths(Rings, CurrentFrame, CurrentSize, CurrentOffset)
			Record.Frame = CurrentFrame
			Record.Size = CurrentSize
			Record.Offset = CurrentOffset
		end

		if not GeometryChanged and Record.View == ViewPosition then
			continue
		end

		Record.View = ViewPosition
		RebuildSilhouetteSides(Sides, CurrentFrame, CurrentSize, CurrentOffset, ViewPosition)
	end
end

-- Functions --
-- ============================================================================
-- 1. PUBLIC MOUNT API
-- ============================================================================

--[=[
	Mounts cylinder ring and silhouette wireframe outlines onto a station button model.

	@param ModelInstance The button `Model` containing `Button`, `Bezel`, or `Base` cylinder parts.
	@return A cleanup function that destroys owned wireframe adornments and unbinds stepping when idle.
]=]
function ButtonOutline.mount(ModelInstance: Model): () -> ()
	const OwnedAdornments = {} :: { WireframeHandleAdornment }

	for _, PartName: string in ipairs(TARGET_PART_NAMES) do
		const CandidatePart = ModelInstance:FindFirstChild(PartName)
		const Mesh = CandidatePart and CandidatePart:FindFirstChildOfClass("CylinderMesh")
		if not CandidatePart or not CandidatePart:IsA("BasePart") or not Mesh then
			continue
		end

		const Pair = {} :: { WireframeHandleAdornment }
		for _, Suffix: string in ipairs(OUTLINE_SUFFIXES) do
			const Outline = Instance.new("WireframeHandleAdornment")
			Outline.Name = "ButtonOutline" .. Suffix
			-- World-space Terrain adornee avoids thick-line CFrame transform artifacts.
			Outline.Adornee = Workspace.Terrain
			Outline.AlwaysOnTop = false
			Outline.ZIndex = -1
			Outline.Color3 = OUTLINE_COLOR
			Outline.Thickness = OUTLINE_THICKNESS
			Outline.Parent = CandidatePart
			table.insert(OwnedAdornments, Outline)
			table.insert(Pair, Outline)
		end

		ActiveRecords[Pair[1]] = {
			Part = CandidatePart,
			Mesh = Mesh,
			Rings = Pair[1],
			Sides = Pair[2],
		}
	end

	if not StepConnection and next(ActiveRecords) ~= nil then
		StepConnection = RunService.RenderStepped:Connect(StepOutlines)
	end
	StepOutlines()

	return function()
		for _, Outline: WireframeHandleAdornment in ipairs(OwnedAdornments) do
			ActiveRecords[Outline] = nil
			Outline:Destroy()
		end
		if next(ActiveRecords) == nil and StepConnection then
			StepConnection:Disconnect()
			StepConnection = nil
		end
	end
end

return ButtonOutline
