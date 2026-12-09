--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const ApexCargoDisplayHelper = require(script.Parent.ApexCargoDisplayHelper)

-- Configs --
const VALID_MUTATIONS = ApexCargoDisplayHelper.VALID_MUTATIONS
const RIDER_ATTRIBUTES = {
	"ApexEggId",
	"ApexEggZone",
	"ApexEggRarity",
	"ApexEggMutation",
	"ApexEggBirdId",
	"ApexEggClaimAt",
	"ApexEggClaimPosition",
	"UiRunPhase",
}

-- Tables --
const ApexCargoRiderHelper = {}

-- Functions --
-- ============================================================================
-- 1. RIDER CARGO RECONCILIATION & LANDING HANDOFF
-- ============================================================================

--[=[
	Finalizes and clears any active landing interpolation on a rider state.
	@param RiderState ApexCargoDisplayHelper.Rider -- Target rider cargo state.
]=]
function ApexCargoRiderHelper.ClearLanding(RiderState: ApexCargoDisplayHelper.Rider)
	const LandingState = RiderState.landing
	if LandingState and LandingState.model.Parent and not LandingState.done then
		LandingState.model:ScaleTo(LandingState.scale)
		LandingState.model:PivotTo(LandingState.target)
	end
	RiderState.landing, RiderState.dirty = nil, true
end

--[=[
	Snapshots the last cargo bounding box for landing handoff and destroys the slung display model.
	@param RiderState ApexCargoDisplayHelper.Rider -- Target rider cargo state.
]=]
function ApexCargoRiderHelper.ClearDisplay(RiderState: ApexCargoDisplayHelper.Rider)
	const ActiveDisplay = RiderState.display
	if not ActiveDisplay then
		return
	end
	const Egg = ActiveDisplay.model:FindFirstChild("Egg")
	if Egg and Egg:IsA("Model") and RiderState.cargo then
		const BoxFrame: CFrame, BoxSize: Vector3 = Egg:GetBoundingBox()
		RiderState.lastCargo = {
			id = RiderState.cargo.id,
			frame = BoxFrame,
			extent = math.max(BoxSize.X, BoxSize.Y, BoxSize.Z),
			at = Workspace:GetServerTimeNow(),
		}
	end
	RiderState.cleanup:Remove("Display")
	RiderState.display = nil
end

--[=[
	Reconciles replicated player attributes and glider mount attachments onto a rider cargo state.
	@param RiderState ApexCargoDisplayHelper.Rider -- Target rider cargo state.
]=]
function ApexCargoRiderHelper.ReconcileRider(RiderState: ApexCargoDisplayHelper.Rider)
	RiderState.dirty = false
	const TargetPlayer, Character = RiderState.player, RiderState.character
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const HumanoidObj = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const Glider = if Character then Character:FindFirstChild("EquippedGlider") else nil
	const MountInst = if Glider then Glider:FindFirstChild("ApexCargoMount", true) else nil

	RiderState.root = if Root and Root:IsA("BasePart") then Root else nil
	RiderState.humanoid, RiderState.glider = HumanoidObj, Glider
	const ValidMount = MountInst ~= nil
		and MountInst:IsA("Attachment")
		and MountInst.Parent ~= nil
		and MountInst.Parent:IsA("BasePart")
	RiderState.mount = if ValidMount then MountInst :: Attachment else nil

	const EggId = TargetPlayer:GetAttribute("ApexEggId")
	const Zone = TargetPlayer:GetAttribute("ApexEggZone")
	const Mutation = TargetPlayer:GetAttribute("ApexEggMutation")
	const Rarity = TargetPlayer:GetAttribute("ApexEggRarity")
	const ClaimAt = TargetPlayer:GetAttribute("ApexEggClaimAt")

	if type(ClaimAt) == "number" and ClaimAt ~= RiderState.claimAt then
		RiderState.claimAt, RiderState.newClaim, RiderState.claimOrigin = ClaimAt, true, nil
	end

	const ActiveDisplay = RiderState.display
	const IsTransferring = ActiveDisplay ~= nil
		and ActiveDisplay.claimAt == RiderState.claimAt
		and ActiveDisplay.origin ~= nil

	if RiderState.newClaim or IsTransferring then
		const BirdsFolder = Workspace:FindFirstChild("LocalApexBirds")
		const BirdId = TargetPlayer:GetAttribute("ApexEggBirdId")
		const LookupName = if type(BirdId) == "string" and BirdId ~= ""
			then BirdId
			else if type(Zone) == "number" then tostring(Zone) else nil
		const BirdModel = if BirdsFolder and LookupName then BirdsFolder:FindFirstChild(LookupName) else nil
		const BirdEgg = if BirdModel then BirdModel:FindFirstChild("Egg") else nil
		const ClaimPos = TargetPlayer:GetAttribute("ApexEggClaimPosition")

		RiderState.claimOrigin = if BirdEgg and BirdEgg:IsA("Model")
			then BirdEgg:GetPivot().Position
			else if typeof(ClaimPos) == "Vector3" then ClaimPos else nil

		if IsTransferring and ActiveDisplay then
			ActiveDisplay.origin = RiderState.claimOrigin
			if not RiderState.claimOrigin then
				ActiveDisplay.model:ScaleTo(1)
			end
			RiderState.newClaim = RiderState.claimOrigin == nil
		end
	end

	const IsValidCargo = type(EggId) == "string"
		and EggId ~= ""
		and type(Zone) == "number"
		and Zone % 1 == 0
		and Zone >= 1
		and Zone <= 4
		and (Rarity == "Epic" or Rarity == "Legendary")
		and type(Mutation) == "string"
		and VALID_MUTATIONS[Mutation] == true

	const Carrying = Character ~= nil and Character:FindFirstChild("CarriedEgg") ~= nil
	const Gliding = TargetPlayer:GetAttribute("UiRunPhase") == "gliding"
		and Root ~= nil
		and Root:FindFirstChild("GlideSession") ~= nil

	const NextCargo: ApexCargoDisplayHelper.Cargo? = if IsValidCargo
			and Gliding
			and not RiderState.landing
			and not Carrying
			and HumanoidObj
			and HumanoidObj.Health > 0
		then { id = EggId :: string, zone = Zone :: number, rarity = Rarity :: string, mutation = Mutation :: string }
		else nil

	const Previous = RiderState.cargo
	const MountParent = if RiderState.mount then RiderState.mount.Parent else nil
	const TieInst = if MountParent then MountParent:FindFirstChild("ApexCargoTie") else nil
	if
		ActiveDisplay
		and (
			not NextCargo
			or not Previous
			or Previous.id ~= NextCargo.id
			or Previous.zone ~= NextCargo.zone
			or Previous.rarity ~= NextCargo.rarity
			or Previous.mutation ~= NextCargo.mutation
			or ActiveDisplay.mount ~= RiderState.mount
			or ActiveDisplay.tie ~= TieInst
		)
	then
		ApexCargoRiderHelper.ClearDisplay(RiderState)
	end
	RiderState.cargo = NextCargo
end

--[=[
	Registers character and attribute listeners for a Player into the active riders map.
	@param TargetPlayer Player -- Player to bind.
	@param RootCleanup any -- Root ApexCargo Janitor.
	@param Riders { [Player]: ApexCargoDisplayHelper.Rider } -- Active riders map.
]=]
function ApexCargoRiderHelper.BindPlayer(
	TargetPlayer: Player,
	RootCleanup: any,
	Riders: { [Player]: ApexCargoDisplayHelper.Rider }
)
	const Life = Janitor.new()
	const InitialClaim = TargetPlayer:GetAttribute("ApexEggClaimAt")
	const RiderState: ApexCargoDisplayHelper.Rider = {
		player = TargetPlayer,
		cleanup = Life,
		character = nil,
		root = nil,
		humanoid = nil,
		glider = nil,
		mount = nil,
		cargo = nil,
		display = nil,
		lastCargo = nil,
		landing = nil,
		dirty = true,
		claimAt = if type(InitialClaim) == "number" then InitialClaim else nil,
		claimOrigin = nil,
		newClaim = false,
	}
	Riders[TargetPlayer] = RiderState
	RootCleanup:Add(Life, "Destroy", TargetPlayer)
	Life:Add(function()
		ApexCargoRiderHelper.ClearLanding(RiderState)
		Riders[TargetPlayer] = nil
	end, true)

	const function MarkDirty()
		RiderState.dirty = true
	end

	const function BindCharacter(Character: Model)
		ApexCargoRiderHelper.ClearLanding(RiderState)
		ApexCargoRiderHelper.ClearDisplay(RiderState)
		RiderState.lastCargo = nil
		const CharacterLife = Janitor.new()
		Life:Add(CharacterLife, "Destroy", "Character")
		RiderState.character, RiderState.dirty = Character, true

		const function OnDescendantChanged(Item: Instance)
			const Name = Item.Name
			if
				Name == "HumanoidRootPart"
				or Name == "GlideSession"
				or Name == "EquippedGlider"
				or Name == "ApexCargoMount"
				or Name == "ApexCargoTie"
				or Name == "CarriedEgg"
				or Item:IsA("Humanoid")
			then
				MarkDirty()
			end
		end
		CharacterLife:Add(Character.DescendantAdded:Connect(OnDescendantChanged))
		CharacterLife:Add(Character.DescendantRemoving:Connect(OnDescendantChanged))
	end

	Life:Add(TargetPlayer.CharacterAdded:Connect(BindCharacter))
	Life:Add(TargetPlayer.CharacterRemoving:Connect(function()
		Life:Remove("Character")
		ApexCargoRiderHelper.ClearLanding(RiderState)
		ApexCargoRiderHelper.ClearDisplay(RiderState)
		RiderState.lastCargo, RiderState.character, RiderState.dirty = nil, nil, true
	end))

	for _, AttrName: string in RIDER_ATTRIBUTES do
		Life:Add(TargetPlayer:GetAttributeChangedSignal(AttrName):Connect(MarkDirty))
	end
	if TargetPlayer.Character then
		BindCharacter(TargetPlayer.Character)
	end
end

--[=[
	Initializes landing arc interpolation when a server-spawned ApexLandingEgg arrives in Workspace.
	@param LandingModel Model -- Replicated ApexLandingEgg model.
	@param Riders { [Player]: ApexCargoDisplayHelper.Rider } -- Active riders map.
]=]
function ApexCargoRiderHelper.HandleLandingAdded(
	LandingModel: Model,
	Riders: { [Player]: ApexCargoDisplayHelper.Rider }
)
	const OwnerId = LandingModel:GetAttribute("OwnerUserId")
	const OwnerPlayer = if type(OwnerId) == "number" then Players:GetPlayerByUserId(OwnerId) else nil
	const RiderState = if OwnerPlayer then Riders[OwnerPlayer] else nil
	if not RiderState then
		return
	end

	ApexCargoRiderHelper.ClearLanding(RiderState)
	ApexCargoRiderHelper.ClearDisplay(RiderState)

	const Last = RiderState.lastCargo
	const TargetFrame = LandingModel:GetPivot()
	const _InitialBounds: CFrame, Size: Vector3 = LandingModel:GetBoundingBox()
	const BaseScale = LandingModel:GetScale()
	local FromFrame, ScaleRatio, IsRecent = TargetFrame, 1, false

	if Last and Last.id == LandingModel:GetAttribute("EggId") and Workspace:GetServerTimeNow() - Last.at < 1.5 then
		IsRecent = true
		ScaleRatio = Last.extent / math.max(Size.X, Size.Y, Size.Z)
		LandingModel:ScaleTo(BaseScale * ScaleRatio)
		const ScaledBounds: CFrame = LandingModel:GetBoundingBox()
		FromFrame = Last.frame * ScaledBounds:Inverse() * LandingModel:GetPivot()
		LandingModel:PivotTo(FromFrame)
	end

	RiderState.landing = {
		model = LandingModel,
		from = FromFrame,
		target = TargetFrame,
		scale = BaseScale,
		ratio = ScaleRatio,
		started = Workspace:GetServerTimeNow(),
		done = not IsRecent,
	}
end

return ApexCargoRiderHelper
