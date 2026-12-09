--!strict
--!native
--!optimize 2

-- Configs --
export type OfferKind = "Pass" | "Coins" | "Eggs"

export type Offer = {
	key: string,
	name: string,
	kind: OfferKind,
	amount: number,
	price: number,
	passId: number?,
	productId: number?,
	giftProductId: number,
}

export type InstantGrowthConfig = {
	productId: number,
	price: number,
	minimumRemaining: number,
	holdSeconds: number,
	range: number,
}

-- Tables --
const Offers: { Offer } = {
	{
		key = "Growth",
		name = "2.5x Pet Growth",
		kind = "Pass",
		amount = 2.5,
		price = 399,
		passId = 2041814664,
		giftProductId = 3720277626,
	},
	{
		key = "Money",
		name = "2x Money",
		kind = "Pass",
		amount = 2,
		price = 399,
		passId = 2038037226,
		giftProductId = 3720277639,
	},
	{
		key = "LuckGain",
		name = "2x Run Luck Gain",
		kind = "Pass",
		amount = 2,
		price = 399,
		passId = 2042072610,
		giftProductId = 3720277662,
	},
	{
		key = "Cash50K",
		name = "50,000 Cash",
		kind = "Coins",
		amount = 50000,
		price = 29,
		productId = 3720276961,
		giftProductId = 3720277685,
	},
	{
		key = "Cash400K",
		name = "400,000 Cash",
		kind = "Coins",
		amount = 400000,
		price = 49,
		productId = 3720277147,
		giftProductId = 3720277850,
	},
	{
		key = "Cash2M",
		name = "2 Million Cash",
		kind = "Coins",
		amount = 2000000,
		price = 199,
		productId = 3720277175,
		giftProductId = 3720277873,
	},
	{
		key = "Cash10M",
		name = "10 Million Cash",
		kind = "Coins",
		amount = 10000000,
		price = 399,
		productId = 3720277204,
		giftProductId = 3720277898,
	},
	{
		key = "Cash20M",
		name = "20 Million Cash",
		kind = "Coins",
		amount = 20000000,
		price = 699,
		productId = 3720277291,
		giftProductId = 3720277914,
	},
	{
		key = "Egg1",
		name = "1 Premium Egg",
		kind = "Eggs",
		amount = 1,
		price = 79,
		productId = 3720277316,
		giftProductId = 3720277993,
	},
	{
		key = "Egg3",
		name = "3 Premium Eggs",
		kind = "Eggs",
		amount = 3,
		price = 199,
		productId = 3720277338,
		giftProductId = 3720278023,
	},
	{
		key = "Egg10",
		name = "10 Premium Eggs",
		kind = "Eggs",
		amount = 10,
		price = 649,
		productId = 3720277364,
		giftProductId = 3720278044,
	},
	{
		key = "Egg50",
		name = "50 Premium Eggs",
		kind = "Eggs",
		amount = 50,
		price = 2999,
		productId = 3720277463,
		giftProductId = 3720278079,
	},
}

const ByKey = {} :: { [string]: Offer }
for _, Entry: Offer in ipairs(Offers) do
	ByKey[Entry.key] = table.freeze(Entry)
end

const MonetizationConfig = table.freeze({
	offers = table.freeze(Offers),
	byKey = table.freeze(ByKey),
	instantGrowth = table.freeze({
		productId = 3720277487,
		price = 49,
		minimumRemaining = 5,
		holdSeconds = 0.75,
		range = 13,
	} :: InstantGrowthConfig),
	background = "rbxassetid://74261960234148",
	premiumIcon = "rbxassetid://89795881604200",
})

return MonetizationConfig
