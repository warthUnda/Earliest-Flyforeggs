--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const ByteNet = require(PackagesFolder:WaitForChild("ByteNet"))

-- Configs --
const NAMESPACE_NAME = "GliderNetwork"

export type ActionResponse = {
	ok: boolean,
	message: string,
}

export type Packet<T> = {
	sendToAll: (data: T) -> (),
	sendTo: (data: T, target: Player) -> (),
	sendToList: (data: T, targets: { Player }) -> (),
	wait: () -> T,
	send: (data: T, target: Player?) -> (),
	listen: (callback: (data: T, player: Player?) -> ()) -> () -> (),
	listenOnce: (callback: (data: T, player: Player?) -> ()) -> () -> (),
	disconnectAll: () -> (),
}

export type Query<RequestType, ResponseType> = {
	invoke: (request: RequestType, target: Player?) -> ResponseType,
	listen: (callback: (request: RequestType, player: Player?) -> ResponseType) -> () -> (),
	listenOnce: (callback: (request: RequestType, player: Player?) -> ResponseType) -> () -> (),
	disconnectAll: () -> (),
}

export type PurchaseOfferRequest = {
	key: string,
	gift: boolean,
}

export type PurchaseGiftRequest = {
	key: string,
	targetId: number,
}

export type SendGiftRequest = {
	creditId: string,
	targetId: number,
}

export type InstantGrowthRequest = {
	eggId: string,
	redeemOnly: boolean,
}

export type GliderNetworkContract = {
	packets: {
		OpenGearShop: Packet<string?>,
		OpenStationBrowser: Packet<number>,
		StationNotice: Packet<string>,
		EquipGlider: Packet<string>,
		EquipSled: Packet<string>,
		EquipBooster: Packet<string>,
		BuyGlider: Packet<string>,
		BuyBooster: Packet<string>,
	},
	queries: {
		ClaimDailyReward: Query<number, ActionResponse>,
		PurchaseOffer: Query<PurchaseOfferRequest, ActionResponse>,
		PurchaseGift: Query<PurchaseGiftRequest, ActionResponse>,
		SendGift: Query<SendGiftRequest, ActionResponse>,
		ClaimPremiumEgg: Query<nil, ActionResponse>,
		RequestInstantGrowth: Query<InstantGrowthRequest, ActionResponse>,
		VisitStation: Query<number, ActionResponse>,
	},
}

-- Local Functions --
-- ByteNet-Max accesses replicated namespaces via FindFirstChild; wait on the client until server writes the schema.
if RunService:IsClient() then
	const Storage = ReplicatedStorage:WaitForChild("BytenetStorage")
	const NamespaceValue = Storage:WaitForChild(NAMESPACE_NAME) :: StringValue
	while NamespaceValue.Value == "" do
		NamespaceValue.Changed:Wait()
	end
end

const RawNamespace = (ByteNet.defineNamespace :: any)(NAMESPACE_NAME, function()
	const ActionResponseType = ByteNet.struct({
		ok = ByteNet.bool,
		message = ByteNet.string,
	})

	return {
		packets = {
			OpenGearShop = ByteNet.definePacket({
				value = ByteNet.optional(ByteNet.string),
			}),
			OpenStationBrowser = ByteNet.definePacket({
				value = ByteNet.uint8,
			}),
			StationNotice = ByteNet.definePacket({
				value = ByteNet.string,
			}),
			EquipGlider = ByteNet.definePacket({
				value = ByteNet.string,
			}),
			EquipSled = ByteNet.definePacket({
				value = ByteNet.string,
			}),
			EquipBooster = ByteNet.definePacket({
				value = ByteNet.string,
			}),
			BuyGlider = ByteNet.definePacket({
				value = ByteNet.string,
			}),
			BuyBooster = ByteNet.definePacket({
				value = ByteNet.string,
			}),
		},
		queries = {
			ClaimDailyReward = ByteNet.defineQuery({
				request = ByteNet.uint8,
				response = ActionResponseType,
			}),
			PurchaseOffer = ByteNet.defineQuery({
				request = ByteNet.struct({
					key = ByteNet.string,
					gift = ByteNet.bool,
				}),
				response = ActionResponseType,
			}),
			PurchaseGift = ByteNet.defineQuery({
				request = ByteNet.struct({
					key = ByteNet.string,
					targetId = ByteNet.float64,
				}),
				response = ActionResponseType,
			}),
			SendGift = ByteNet.defineQuery({
				request = ByteNet.struct({
					creditId = ByteNet.string,
					targetId = ByteNet.float64,
				}),
				response = ActionResponseType,
			}),
			ClaimPremiumEgg = ByteNet.defineQuery({
				request = ByteNet.nothing,
				response = ActionResponseType,
			}),
			RequestInstantGrowth = ByteNet.defineQuery({
				request = ByteNet.struct({
					eggId = ByteNet.string,
					redeemOnly = ByteNet.bool,
				}),
				response = ActionResponseType,
			}),
			VisitStation = ByteNet.defineQuery({
				request = ByteNet.uint8,
				response = ActionResponseType,
			}),
		},
	}
end)

const GliderNetwork = RawNamespace :: GliderNetworkContract

return table.freeze(GliderNetwork)
