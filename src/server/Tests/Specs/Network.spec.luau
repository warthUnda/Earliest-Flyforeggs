--!strict
--!native
--!optimize 2

return function()
	const SpecEnv = getfenv() :: {
		describe: (string, () -> ()) -> (),
		it: (string, () -> ()) -> (),
		expect: (any) -> any,
	}
	const describe = SpecEnv.describe
	const it = SpecEnv.it
	const expect = SpecEnv.expect

	-- Services --
	const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

	-- Static References --
	const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
	const NetworkFolder = SharedFolder:WaitForChild("Utilities"):WaitForChild("Network") :: Folder
	const ControllerFolder = NetworkFolder:WaitForChild("Controller") :: Folder
	const CoreFolder = NetworkFolder:WaitForChild("Core") :: Folder

	-- Libraries --
	const GliderNetwork = require(ControllerFolder:WaitForChild("GliderNetwork"))
	const NetworkSchema = require(CoreFolder:WaitForChild("NetworkSchema"))

	describe("NetworkSchema", function()
		it("validates bounded UTF-8 strings", function()
			expect(NetworkSchema.ValidString("Glider1", 1, 256)).to.equal(true)
			expect(NetworkSchema.ValidString("", 1, 256)).to.equal(false)
			expect(NetworkSchema.ValidString(string.rep("a", 257), 1, 256)).to.equal(false)
			expect(NetworkSchema.ValidString(123, 1, 256)).to.equal(false)
			expect(NetworkSchema.ValidString("\255\255", 1, 256)).to.equal(false)
		end)

		it("validates unsigned byte integers", function()
			expect(NetworkSchema.ValidByte(0)).to.equal(true)
			expect(NetworkSchema.ValidByte(6)).to.equal(true)
			expect(NetworkSchema.ValidByte(255)).to.equal(true)
			expect(NetworkSchema.ValidByte(-1)).to.equal(false)
			expect(NetworkSchema.ValidByte(256)).to.equal(false)
			expect(NetworkSchema.ValidByte(1.5)).to.equal(false)
			expect(NetworkSchema.ValidByte("1")).to.equal(false)
		end)

		it("validates finite numbers", function()
			expect(NetworkSchema.ValidFiniteNumber(123456)).to.equal(true)
			expect(NetworkSchema.ValidFiniteNumber(0 / 0)).to.equal(false)
			expect(NetworkSchema.ValidFiniteNumber(math.huge)).to.equal(false)
			expect(NetworkSchema.ValidFiniteNumber(-math.huge)).to.equal(false)
			expect(NetworkSchema.ValidFiniteNumber("10")).to.equal(false)
		end)
	end)

	describe("GliderNetwork (ByteNet)", function()
		it("removes legacy GliderNetworkTransportHelper and legacy remotes", function()
			expect(ControllerFolder:FindFirstChild("GliderNetworkTransportHelper")).to.equal(nil)
			expect(ReplicatedStorage:FindFirstChild("GliderNetworkRemotes")).to.equal(nil)
		end)

		it("exposes ByteNet packets and queries namespaces", function()
			const NetworkAny = GliderNetwork :: any
			expect(type(NetworkAny.packets)).to.equal("table")
			expect(type(NetworkAny.queries)).to.equal("table")
			expect(NetworkAny.SendEvents).to.equal(nil)

			const ExpectedPackets = {
				"OpenGearShop",
				"OpenStationBrowser",
				"StationNotice",
				"EquipGlider",
				"EquipSled",
				"EquipBooster",
				"BuyGlider",
				"BuyBooster",
			}
			for _, Name: string in ipairs(ExpectedPackets) do
				const Packet = NetworkAny.packets[Name]
				expect(type(Packet)).to.equal("table")
				expect(type(Packet.listen)).to.equal("function")
				expect(type(Packet.sendTo)).to.equal("function")
				expect(type(Packet.sendToAll)).to.equal("function")
			end

			const ExpectedQueries = {
				"ClaimDailyReward",
				"PurchaseOffer",
				"PurchaseGift",
				"SendGift",
				"ClaimPremiumEgg",
				"RequestInstantGrowth",
				"VisitStation",
			}
			for _, Name: string in ipairs(ExpectedQueries) do
				const Query = NetworkAny.queries[Name]
				expect(type(Query)).to.equal("table")
				expect(type(Query.listen)).to.equal("function")
			end
		end)

		it("supports listener registration and disconnection on packets and queries", function()
			const NetworkAny = GliderNetwork :: any
			const DisconnectPacket = NetworkAny.packets.StationNotice.listen(function() end)
			expect(type(DisconnectPacket)).to.equal("function")
			DisconnectPacket()

			const DisconnectQuery = NetworkAny.queries.ClaimPremiumEgg.listen(function()
				return { ok = true, message = "ok" }
			end)
			expect(type(DisconnectQuery)).to.equal("function")
			DisconnectQuery()
		end)
	end)
end
