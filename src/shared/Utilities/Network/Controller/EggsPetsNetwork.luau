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
const GliderNetwork = require(script.Parent:WaitForChild("GliderNetwork"))

-- Configs --
const NAMESPACE_NAME = "EggsPetsNetwork"

export type Packet<T> = GliderNetwork.Packet<T>

export type PetInventoryActionPayload = {
	action: string,
	id: string?,
	point: Vector3?,
	mask: number?,
	trail: number?,
}

export type FuseMachineResultPayload = {
	ok: boolean,
	message: string,
	eggId: string?,
}

export type SellPetsResultPayload = {
	ok: boolean,
	message: string,
}

export type NestReturnCommandPayload = {
	id: number,
	phase: string,
	destination: Vector3?,
	berth: number?,
	requiresEgg: boolean?,
}

export type NestReturnAckPayload = {
	id: number,
	phase: string,
}

export type EggsPetsNetworkContract = {
	packets: {
		PetInventoryAction: Packet<PetInventoryActionPayload>,
		PetInventoryWarning: Packet<string>,
		FuseMachineOpen: Packet<nil>,
		FuseMachineRequest: Packet<{ string }>,
		FuseMachineResult: Packet<FuseMachineResultPayload>,
		SellPetsOpen: Packet<nil>,
		SellPetsRequest: Packet<string>,
		SellPetsResult: Packet<SellPetsResultPayload>,
		PlaceCarriedEgg: Packet<Vector3>,
		NestReturnCommand: Packet<NestReturnCommandPayload>,
		NestReturnAck: Packet<NestReturnAckPayload>,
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
	return {
		packets = {
			PetInventoryAction = ByteNet.definePacket({
				value = ByteNet.struct({
					action = ByteNet.string,
					id = ByteNet.optional(ByteNet.string),
					point = ByteNet.optional(ByteNet.vec3),
					mask = ByteNet.optional(ByteNet.uint32),
					trail = ByteNet.optional(ByteNet.uint8),
				}),
			}),
			PetInventoryWarning = ByteNet.definePacket({
				value = ByteNet.string,
			}),
			FuseMachineOpen = ByteNet.definePacket({
				value = ByteNet.nothing,
			}),
			FuseMachineRequest = ByteNet.definePacket({
				value = ByteNet.array(ByteNet.string),
			}),
			FuseMachineResult = ByteNet.definePacket({
				value = ByteNet.struct({
					ok = ByteNet.bool,
					message = ByteNet.string,
					eggId = ByteNet.optional(ByteNet.string),
				}),
			}),
			SellPetsOpen = ByteNet.definePacket({
				value = ByteNet.nothing,
			}),
			SellPetsRequest = ByteNet.definePacket({
				value = ByteNet.string,
			}),
			SellPetsResult = ByteNet.definePacket({
				value = ByteNet.struct({
					ok = ByteNet.bool,
					message = ByteNet.string,
				}),
			}),
			PlaceCarriedEgg = ByteNet.definePacket({
				value = ByteNet.vec3,
			}),
			NestReturnCommand = ByteNet.definePacket({
				value = ByteNet.struct({
					id = ByteNet.uint32,
					phase = ByteNet.string,
					destination = ByteNet.optional(ByteNet.vec3),
					berth = ByteNet.optional(ByteNet.uint8),
					requiresEgg = ByteNet.optional(ByteNet.bool),
				}),
			}),
			NestReturnAck = ByteNet.definePacket({
				value = ByteNet.struct({
					id = ByteNet.uint32,
					phase = ByteNet.string,
				}),
			}),
		},
	}
end)

const EggsPetsNetwork = RawNamespace :: EggsPetsNetworkContract

return table.freeze(EggsPetsNetwork)
