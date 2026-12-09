--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Libraries --
const PetLabelStyle = require(ReplicatedStorage.Shared.Utilities.UI.Core.PetLabelStyle)

-- Configs --
const RAYS_TEXTURE = "rbxassetid://1084975295"
const GLOW_TEXTURE = "rbxassetid://448862775"
const STARS_TEXTURE = "rbxassetid://1053546634"
const RING_TEXTURE = "rbxassetid://129236289375437"
const CRYSTAL_TEXTURE = "rbxassetid://125592482642209"
const EMITTER_NAMES = { "Rays", "Halo", "Accents" }

const FADE_SEQUENCE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.08, 0.15),
	NumberSequenceKeypoint.new(0.5, 0.35),
	NumberSequenceKeypoint.new(1, 1),
})

export type Style = {
	name: string,
	color: ColorSequence,
	rays: string,
	count: number,
	spin: number,
	squash: number,
	detail: string,
	detailCount: number,
	detailSpeed: number,
}

-- Local Functions --
const function BuildBaseStyle(StyleName: string, BaseColor: Color3, RayBurstCount: number): Style
	return {
		name = StyleName,
		color = ColorSequence.new(BaseColor),
		rays = RAYS_TEXTURE,
		count = RayBurstCount,
		spin = 32,
		squash = 0,
		detail = STARS_TEXTURE,
		detailCount = 16,
		detailSpeed = 2.5,
	}
end

-- Tables --
const RarityColors = PetLabelStyle.RarityColors
const RarityStyles: { [string]: Style } = {
	Epic = BuildBaseStyle("Epic", RarityColors.Epic, 3),
	Legendary = BuildBaseStyle("Legendary", RarityColors.Legendary, 4),
	Mythic = BuildBaseStyle("Mythic", RarityColors.Mythic, 5),
	Divine = BuildBaseStyle("Divine", RarityColors.Divine, 6),
}

const MutationStyles: { [string]: Style } = {
	Silver = BuildBaseStyle("Silver", Color3.fromRGB(210, 235, 255), 2),
	Golden = BuildBaseStyle("Golden", Color3.fromRGB(255, 193, 50), 4),
	Diamond = BuildBaseStyle("Diamond", Color3.fromRGB(110, 225, 255), 1),
	Rainbow = BuildBaseStyle("Rainbow", Color3.new(1, 1, 1), 3),
}

MutationStyles.Silver.rays = RING_TEXTURE
MutationStyles.Silver.squash = 0.7
MutationStyles.Silver.spin = 75

MutationStyles.Diamond.rays = STARS_TEXTURE
MutationStyles.Diamond.detail = CRYSTAL_TEXTURE
MutationStyles.Diamond.detailSpeed = 5
MutationStyles.Diamond.detailCount = 18

MutationStyles.Golden.detailCount = 20

MutationStyles.Rainbow.detail = RING_TEXTURE
MutationStyles.Rainbow.detailCount = 3
MutationStyles.Rainbow.detailSpeed = 0
MutationStyles.Rainbow.color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 90, 155)),
	ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 205, 70)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(90, 255, 155)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(90, 190, 255)),
	ColorSequenceKeypoint.new(0.8, Color3.fromRGB(190, 100, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 90, 195)),
})

const HatchRevealEffects = {}

-- Functions --
-- ============================================================================
-- 1. REVEAL PARTICLE PREPARATION & PLAYBACK
-- ============================================================================

--[=[
	Resolves the reveal particle preset for a hatched pet's mutation or rarity tier.

	@param RarityName Pet rarity tier name.
	@param MutationName Pet mutation tier name.
	@return Matching `Style` preset, or `nil` for unstyled common hatches.
]=]
function HatchRevealEffects.styleFor(RarityName: string, MutationName: string): Style?
	return MutationStyles[MutationName] or RarityStyles[RarityName]
end

--[=[
	Prepares and attaches disabled `Rays`, `Halo`, and `Accents` burst emitters onto a pet reveal model.

	@param TargetModel The pet reveal `Model`.
	@param RarityName Pet rarity tier name.
	@param MutationName Pet mutation tier name.
	@param BoundsMinimum Minimum world/model AABB corner.
	@param BoundsMaximum Maximum world/model AABB corner.
	@return The created `HatchRevealAdornments` `Attachment`, or `nil` if unstyled.
]=]
function HatchRevealEffects.prepare(
	TargetModel: Model,
	RarityName: string,
	MutationName: string,
	BoundsMinimum: Vector3,
	BoundsMaximum: Vector3
): Attachment?
	const SelectedStyle = HatchRevealEffects.styleFor(RarityName, MutationName)
	if not SelectedStyle then
		return nil
	end

	const HostPart = TargetModel.PrimaryPart or TargetModel:FindFirstChildWhichIsA("BasePart", true)
	if not HostPart then
		return nil
	end

	const AnchorAttachment = Instance.new("Attachment")
	AnchorAttachment.Name = "HatchRevealAdornments"
	AnchorAttachment:SetAttribute("Style", SelectedStyle.name)
	AnchorAttachment.Position = HostPart.CFrame:PointToObjectSpace((BoundsMinimum + BoundsMaximum) * 0.5)

	const Diameter = math.clamp((BoundsMaximum - BoundsMinimum).Magnitude, 6, 16)
	const Textures = { SelectedStyle.rays, GLOW_TEXTURE, SelectedStyle.detail }

	for LayerIndex, TextureId: string in ipairs(Textures) do
		const Emitter = Instance.new("ParticleEmitter")
		Emitter.Name = EMITTER_NAMES[LayerIndex]
		Emitter.Enabled = false
		Emitter.Rate = 0
		Emitter.Texture = TextureId
		Emitter.Color = SelectedStyle.color
		Emitter.LightEmission = 1
		Emitter.LightInfluence = 0
		Emitter.LockedToPart = true
		Emitter.ZOffset = if LayerIndex == 1 then -1.5 elseif LayerIndex == 2 then -2 else 0
		Emitter.SpreadAngle = Vector2.new(180, 180)
		Emitter.Rotation = NumberRange.new(0, 360)
		Emitter.RotSpeed = NumberRange.new(-SelectedStyle.spin, SelectedStyle.spin)
		Emitter.Transparency = FADE_SEQUENCE
		Emitter.Lifetime = NumberRange.new(1.7, 2.25)
		Emitter.Speed = NumberRange.new(0)

		local PeakSize = Diameter * (if LayerIndex == 1 then 1.65 else 1.15)
		if LayerIndex == 3 then
			const IsRingDetail = SelectedStyle.detail == RING_TEXTURE
			PeakSize = if IsRingDetail then Diameter * 1.9 else math.clamp(Diameter * 0.1, 0.5, 1.3)
			Emitter.Speed = NumberRange.new(SelectedStyle.detailSpeed * 0.5, SelectedStyle.detailSpeed)
			Emitter.Lifetime = if IsRingDetail then NumberRange.new(1.2, 2.1) else NumberRange.new(0.7, 1.5)
		end

		Emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.18, PeakSize * 0.7),
			NumberSequenceKeypoint.new(0.6, PeakSize),
			NumberSequenceKeypoint.new(1, if TextureId == RING_TEXTURE then PeakSize * 1.2 else 0),
		})
		if LayerIndex == 1 then
			Emitter.Squash = NumberSequence.new(SelectedStyle.squash)
		end

		const BurstCount = if LayerIndex == 1
			then SelectedStyle.count
			elseif LayerIndex == 2 then 1
			else SelectedStyle.detailCount
		Emitter:SetAttribute("BurstCount", BurstCount)
		Emitter.Parent = AnchorAttachment
	end

	AnchorAttachment.Parent = HostPart
	return AnchorAttachment
end

--[=[
	Emits the one-shot reveal particle burst on a prepared `HatchRevealAdornments` attachment.

	@param AnchorAttachment Optional prepared `Attachment`.
]=]
function HatchRevealEffects.play(AnchorAttachment: Attachment?)
	if not AnchorAttachment or not AnchorAttachment.Parent or AnchorAttachment:GetAttribute("Played") then
		return
	end
	AnchorAttachment:SetAttribute("Played", true)
	for _, ChildInstance: Instance in ipairs(AnchorAttachment:GetChildren()) do
		if ChildInstance:IsA("ParticleEmitter") then
			ChildInstance:Emit(ChildInstance:GetAttribute("BurstCount") :: number)
		end
	end
end

return HatchRevealEffects
