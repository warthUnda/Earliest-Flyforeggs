--!strict
--!native
--!optimize 2

-- Configs --
const FENCE_NAME = "Fence"
const THICKNESS = 2
const HEIGHT = 48

export type Side = {
	offsetX: number,
	offsetZ: number,
	sizeX: number,
	sizeZ: number,
}

-- Tables --
const PlateFence = {
	FENCE_NAME = FENCE_NAME,
	THICKNESS = THICKNESS,
	HEIGHT = HEIGHT,
}

-- Functions --
-- ============================================================================
-- 1. BOUNDARY WALL GEOMETRY & CONSTRUCTION
-- ============================================================================

--[=[
	Computes the four invisible perimeter wall footprints in the plate's local coordinate frame.
	@param SizeX number -- Plate X dimension in studs.
	@param SizeZ number -- Plate Z dimension in studs.
	@param WallThickness number -- Thickness of each collision wall in studs.
	@return { Side } -- Four perimeter wall descriptors surrounding the walkable footprint.
]=]
function PlateFence.sides(SizeX: number, SizeZ: number, WallThickness: number): { Side }
	const HalfX = SizeX * 0.5
	const HalfZ = SizeZ * 0.5
	const Inset = WallThickness * 0.5

	return {
		{ offsetX = HalfX + Inset, offsetZ = 0, sizeX = WallThickness, sizeZ = SizeZ + WallThickness * 2 },
		{ offsetX = -HalfX - Inset, offsetZ = 0, sizeX = WallThickness, sizeZ = SizeZ + WallThickness * 2 },
		{ offsetX = 0, offsetZ = HalfZ + Inset, sizeX = SizeX, sizeZ = WallThickness },
		{ offsetX = 0, offsetZ = -HalfZ - Inset, sizeX = SizeX, sizeZ = WallThickness },
	}
end

--[=[
	Idempotently constructs invisible collision walls around a station plate if none exist.
	@param Plate BasePart -- Station base plate to enclose.
]=]
function PlateFence.build(Plate: BasePart)
	if Plate:FindFirstChild(FENCE_NAME) then
		return
	end

	const FenceFolder = Instance.new("Folder")
	FenceFolder.Name = FENCE_NAME

	for _, WallSide: Side in ipairs(PlateFence.sides(Plate.Size.X, Plate.Size.Z, THICKNESS)) do
		const WallPart = Instance.new("Part")
		WallPart.Name = "Wall"
		WallPart.Anchored = true
		WallPart.CanCollide = true
		WallPart.CanQuery = false
		WallPart.CanTouch = false
		WallPart.Transparency = 1
		WallPart.Size = Vector3.new(WallSide.sizeX, HEIGHT, WallSide.sizeZ)
		WallPart.CFrame = Plate.CFrame * CFrame.new(WallSide.offsetX, 0, WallSide.offsetZ)
		WallPart.Parent = FenceFolder
	end

	FenceFolder.Parent = Plate
end

return table.freeze(PlateFence)
