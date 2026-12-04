-- Blizzard's shared FrameXML Lua (mixins, utilities, enums, constants) and client globals other add-ons (Auctionator)
-- call, written for the playground from the public API (simplified where nothing here needs fidelity).
local PG = PG
local noop = PG.noop

-- ## client build
GetBuildInfo = function() return "1.60.1", "60001", "Nov 20 2026", 16001, "", "Release", 16001 end
WOW_PROJECT_MAINLINE, WOW_PROJECT_CLASSIC, WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 1, 2, 5
WOW_PROJECT_WRATH_CLASSIC, WOW_PROJECT_CATACLYSM_CLASSIC, WOW_PROJECT_CAMELOT, WOW_PROJECT_MISTS_CLASSIC = 11, 14, 18, 19
WOW_PROJECT_ID = WOW_PROJECT_CAMELOT
LE_EXPANSION_LEVEL_CURRENT = 11
LE_ITEM_BIND_NONE, LE_ITEM_BIND_ON_ACQUIRE, LE_ITEM_BIND_ON_EQUIP, LE_ITEM_BIND_ON_USE, LE_ITEM_BIND_QUEST = 0, 1, 2, 3, 4
IsOnTournamentRealm = function() return false end
RegionalUniqueNamesEnabled = function() return false end
GetNormalizedRealmName = function() return (GetRealmName():gsub("[%s%-]", "")) end
GetAutoCompleteRealms = function() return {} end
debugprofilestop = function() return os.clock() * 1000 end
debugprofilestart = noop
IsMouseButtonDown = function() return PG.down ~= nil end
GetMouseButtonClicked = function() return PG.lastButton or "LeftButton" end
GetCursorInfo = function() return nil end
ClearCursor, ResetCursor, ShowInspectCursor, SetCursor = noop, noop, noop, noop
C_Cursor = { GetCursorItem = function() return nil end }
SetOverrideBinding, SetOverrideBindingClick, ClearOverrideBindings = noop, noop, noop
IsKeyPressIgnoredForBinding = function() return false end
GetBindingFromClick = function() return nil end
GetConvertedKeyOrButton = function(k) return k end
CreateKeyChordString = function(key) return key end
CreateKeyChordStringUsingMetaKeyState = function(key)
  local p = {}
  if IsAltKeyDown() then p[#p + 1] = "ALT" end
  if IsControlKeyDown() then p[#p + 1] = "CTRL" end
  if IsShiftKeyDown() then p[#p + 1] = "SHIFT" end
  p[#p + 1] = key
  return table.concat(p, "-")
end
UnitGUID = function() return "Player-1-0000000A" end
UnitLevel = function() return 60 end
UnitClass = function() return "Warrior", "WARRIOR", 1 end
UnitRace = function() return "Human", "Human", 1 end
UnitExists = function(u) return u == "player" end
UnitIsDeadOrGhost = function() return false end
GetAddOnMetadata = function(...) return C_AddOns.GetAddOnMetadata(...) end
C_GameRules = { IsGameRuleActive = function() return false end, GetActiveGameMode = function() return 1 end }
C_ChatInfo = { InChatMessagingLockdown = function() return false end, RegisterAddonMessagePrefix = function() return true end,
  SendAddonMessage = function() return true end, IsAddonMessagePrefixRegistered = function() return true end }
C_Spell = { IsSpellDataCached = function() return true end, RequestLoadSpellData = noop,
  GetSpellName = function(id) return "Spell " .. tostring(id) end, GetSpellInfo = function(id) return { name = "Spell " .. tostring(id), spellID = id, iconID = 136243 } end }
C_PetJournal = { GetPetInfoBySpeciesID = function() return nil end }
C_TradeSkillUI = setmetatable({ GetRecipesTracked = function() return {} end, GetRecipeInfo = function() return nil end,
  GetRecipeSchematic = function() return nil end, GetItemReagentQualityByItemInfo = function() return nil end,
  GetQualitiesForRecipe = function() return nil end, GetRecipeQualityItemIDs = function() return nil end,
  GetItemReagentQualityInfo = function() return nil end, GetCraftingOperationInfo = function() return nil end,
  GetRecipeOutputItemData = function() return nil end, IsTradeSkillReady = function() return false end },
  { __index = function(_, k) PG.warn("missing API: C_TradeSkillUI." .. tostring(k)); return noop end })
C_MerchantFrame = { GetItemInfo = function() return nil end, GetNumJunkItems = function() return 0 end }
GetMerchantNumItems = function() return 0 end
GetMerchantItemInfo, GetMerchantItemLink, GetMerchantItemID = noop, noop, noop
GetBuybackItemInfo, GetBuybackItemLink = noop, noop
GetInboxItem, GetInboxItemLink = noop, noop
GetSendMailItem, GetSendMailItemLink = noop, noop
GetTradePlayerItemInfo, GetTradePlayerItemLink, GetTradeTargetItemInfo, GetTradeTargetItemLink = noop, noop, noop, noop
GetLootSlotLink, LootSlotHasItem, GetLootRollItemInfo, GetLootRollItemLink = noop, function() return false end, noop, noop
GetQuestItemInfo, GetQuestItemLink, GetQuestLogItemLink, GetQuestLogRewardInfo, GetQuestLogChoiceInfo = noop, noop, noop, noop, noop
GetInventoryItemLink, GetInventoryItemCount, GetInventoryItemDurability = noop, function() return 0 end, noop
GetGuildBankItemInfo, GetGuildBankItemLink = noop, noop
GetTradeSkillItemLink, GetTradeSkillReagentInfo, GetTradeSkillReagentItemLink, GetTradeSkillNumMade = noop, noop, noop, noop
GetCraftItemLink, GetCraftReagentInfo, GetCraftReagentItemLink, GetCraftNumMade = noop, noop, noop, noop
GetAuctionItemInfo, GetAuctionItemLink = noop, noop
GetDetailedItemLevelInfo = function() return nil end
DressUpLink, DressUpItemLink = noop, noop
BattlePetToolTip_Show, BattlePetToolTip_ShowLink = noop, noop
BattlePetToolTip_UnpackBattlePetLink = function() return nil end
GameTooltip_ClearMoney = noop
GameTooltip_AddColoredLine = function(tt, text, color, wrap) tt:AddLine(text, color.r, color.g, color.b, wrap) end
GameTooltip_SetTitle = function(tt, text, color) local c = color or HIGHLIGHT_FONT_COLOR; tt:SetText(text, c.r, c.g, c.b) end
GameTooltip_AddNormalLine = function(tt, text, wrap) tt:AddLine(text, 1, 0.82, 0, wrap) end
GameTooltip_AddHighlightLine = function(tt, text, wrap) tt:AddLine(text, 1, 1, 1, wrap) end
GameTooltip_Hide = function() GameTooltip:Hide() end
SetTooltipMoney = function(tt, money) tt:AddLine(GetMoneyString(money)) end
ContainerFrameItemButton_OnModifiedClick = noop
ITEM_LEVEL = "Item Level %d"
QUALITY = "Quality"
EMPTY = "Empty"
CANCEL, ACCEPT, OKAY, YES, NO, CLOSE, NONE, SEARCH = "Cancel", "Accept", "Okay", "Yes", "No", "Close", "None", "Search"
NOT_BOUND = "Not bound"
PLAYER_LIST_DELIMITER = ", "
ATTACHMENTS_MAX_RECEIVE = 16
ERR_AUCTION_DATABASE_ERROR = "Internal auction error"
AUCTION_HOUSE_SELLER_YOU = "You"
AUCTION_HOUSE_QUANTITY_LABEL = "Quantity"
AUCTION_HOUSE_BROWSE_HEADER_PRICE = "Price"
GOLD_AMOUNT_SYMBOL, SILVER_AMOUNT_SYMBOL, COPPER_AMOUNT_SYMBOL = "g", "s", "c"
GOLD_AMOUNT_TEXTURE = "%s|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
SILVER_AMOUNT_TEXTURE = "%s|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
COPPER_AMOUNT_TEXTURE = "%s|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
COPPER_PER_SILVER, SILVER_PER_GOLD, COPPER_PER_GOLD = 100, 100, 10000
LARGE_NUMBER_SEPERATOR, DECIMAL_SEPERATOR = ",", "."
UNKNOWN = "Unknown"
TOOLTIP_DEFAULT_COLOR = { r = 1, g = 1, b = 1 }
TOOLTIP_DEFAULT_BACKGROUND_COLOR = { r = 0.09, g = 0.09, b = 0.19 }

-- ## bit (LuaBitOp subset; plain arithmetic so it runs on Lua 5.1 and 5.4 alike)
local function tobit32(x) x = math.floor(x) % 4294967296; return x end
local function bitop(a, b, f)
  a, b = tobit32(a), tobit32(b)
  local r, p = 0, 1
  for _ = 1, 32 do
    local x, y = a % 2, b % 2
    if f(x, y) then r = r + p end
    a, b, p = (a - x) / 2, (b - y) / 2, p * 2
  end
  return r
end
bit = {
  band = function(a, b, ...) local r = bitop(a, b, function(x, y) return x == 1 and y == 1 end); if ... then return bit.band(r, ...) end return r end,
  bor = function(a, b, ...) local r = bitop(a, b, function(x, y) return x == 1 or y == 1 end); if ... then return bit.bor(r, ...) end return r end,
  bxor = function(a, b) return bitop(a, b, function(x, y) return x ~= y end) end,
  bnot = function(a) return 4294967295 - tobit32(a) end,
  lshift = function(a, n) return tobit32(tobit32(a) * 2 ^ n) end,
  rshift = function(a, n) return math.floor(tobit32(a) / 2 ^ n) end,
}
bit.arshift = bit.rshift

-- ## Enum (real values for what add-ons iterate or compare)
Enum = {
  ItemQuality = { Poor = 0, Common = 1, Standard = 1, Uncommon = 2, Good = 2, Rare = 3, Superior = 3, Epic = 4, Legendary = 5,
    Artifact = 6, Heirloom = 7, WoWToken = 8 },
  ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Gem = 3, Armor = 4, Reagent = 5, Projectile = 6, Tradegoods = 7,
    ItemEnhancement = 8, Recipe = 9, CurrencyTokenObsolete = 10, Quiver = 11, Questitem = 12, Key = 13, PermanentObsolete = 14,
    Miscellaneous = 15, Glyph = 16, Battlepet = 17, WoWToken = 18, Profession = 19, Housing = 20 },
  ItemWeaponSubclass = { Axe1H = 0, Axe2H = 1, Bows = 2, Guns = 3, Mace1H = 4, Mace2H = 5, Polearm = 6, Sword1H = 7, Sword2H = 8,
    Warglaive = 9, Staff = 10, Bearclaw = 11, Catclaw = 12, Unarmed = 13, Generic = 14, Dagger = 15, Thrown = 16, Obsolete3 = 17,
    Crossbow = 18, Wand = 19, Fishingpole = 20 },
  ItemArmorSubclass = { Generic = 0, Cloth = 1, Leather = 2, Mail = 3, Plate = 4, Cosmetic = 5, Shield = 6, Libram = 7, Idol = 8,
    Totem = 9, Sigil = 10, Relic = 11 },
  ItemConsumableSubclass = { Generic = 0, Potion = 1, Elixir = 2, Scroll = 3, Fooddrink = 5, Itemenhancement = 6, Bandage = 7, Other = 8 },
  ItemGemSubclass = { Intellect = 0, Agility = 1, Strength = 2, Stamina = 3, Spirit = 4, Criticalstrike = 5, Mastery = 6, Haste = 7,
    Versatility = 8, Other = 9, Multiplestats = 10, Artifactrelic = 11 },
  ItemRecipeSubclass = { Book = 0, Leatherworking = 1, Tailoring = 2, Engineering = 3, Blacksmithing = 4, Cooking = 5, Alchemy = 6,
    FirstAid = 7, Enchanting = 8, Fishing = 9, Jewelcrafting = 10, Inscription = 11 },
  ItemMiscellaneousSubclass = { Junk = 0, Reagent = 1, CompanionPet = 2, Holiday = 3, Other = 4, Mount = 5, MountEquipment = 6 },
  BattlePetTypes = { Humanoid = 1, Dragonkin = 2, Flying = 3, Undead = 4, Critter = 5, Magic = 6, Elemental = 7, Beast = 8,
    Aquatic = 9, Mechanical = 10 },
  InventoryType = { IndexNonEquipType = 0, IndexHeadType = 1, IndexNeckType = 2, IndexShoulderType = 3, IndexBodyType = 4,
    IndexChestType = 5, IndexWaistType = 6, IndexLegsType = 7, IndexFeetType = 8, IndexWristType = 9, IndexHandType = 10,
    IndexFingerType = 11, IndexTrinketType = 12, IndexWeaponType = 13, IndexShieldType = 14, IndexRangedType = 15,
    IndexCloakType = 16, Index2HweaponType = 17, IndexBagType = 18, IndexTabardType = 19, IndexRobeType = 20,
    IndexWeaponmainhandType = 21, IndexWeaponoffhandType = 22, IndexHoldableType = 23, IndexAmmoType = 24,
    IndexThrownType = 25, IndexRangedrightType = 26, IndexQuiverType = 27, IndexRelicType = 28 },
  ItemBind = { None = 0, OnAcquire = 1, OnEquip = 2, OnUse = 3, Quest = 4, Unused1 = 5, Unused2 = 6, ToWoWAccount = 7,
    ToBnetAccount = 8, ToBnetAccountUntilEquipped = 9 },
  AuctionHouseFilter = { UncollectedOnly = 0, UsableOnly = 1, CurrentExpansionOnly = 2, UpgradesOnly = 3, ExactMatch = 4,
    PoorQuality = 5, CommonQuality = 6, UncommonQuality = 7, RareQuality = 8, EpicQuality = 9, LegendaryQuality = 10,
    ArtifactQuality = 11, LegendaryCraftedItemOnly = 12 },
  AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4, TimeRemaining = 5 },
  AuctionHouseTimeLeftBand = { Short = 0, Medium = 1, Long = 2, VeryLong = 3 },
  AuctionHouseNotification = { BidPlaced = 0, AuctionRemoved = 1, AuctionWon = 2, AuctionOutbid = 3, AuctionSold = 4, AuctionExpired = 5 },
  AuctionHouseError = { NotEnoughMoney = 0, HigherBid = 1, BidIncrement = 2, BidOwn = 3, ItemNotFound = 4, RestrictedAccountTrial = 5,
    HasRestriction = 6, IsBusy = 7, Unavailable = 8, ItemHasQuote = 9, DatabaseError = 10, MinBid = 11, NotEnoughItems = 12,
    RepairItem = 13, UsedCharges = 14, QuestItem = 15, BoundItem = 16, ConjuredItem = 17, LimitedDurationItem = 18, IsBag = 19,
    EquippedBag = 20, WrappedItem = 21, LootItem = 22, DoubleBid = 23, ItemBidLimit = 24 },
  ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 },
  AuctionStatus = { Active = 0, Sold = 1 },
  BagIndex = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5, Bank = -1 },
  GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 },
  PlayerInteractionType = { None = 0, TradePartner = 1, Item = 2, Gossip = 3, QuestGiver = 4, Merchant = 5, TaxiNode = 6,
    Trainer = 7, Banker = 8, AlliedRaceDetailsGiver = 9, GuildBanker = 10, Registrar = 11, Vendor = 12, PetitionVendor = 13,
    GuildTabardVendor = 14, TalentMaster = 15, SpecializationMaster = 16, MailInfo = 17, SpiritHealer = 18, AreaSpiritHealer = 19,
    Binder = 20, Auctioneer = 21, StableMaster = 22, BattleMaster = 23, Transmogrifier = 24, LFGDungeon = 25, VoidStorageBanker = 26,
    ProfessionsCustomerOrder = 49 },
  TooltipDataType = { Item = 0, Spell = 1, Unit = 2 },
  CraftingReagentType = { Modifying = 0, Basic = 1, Finishing = 2, Automatic = 3 },
  ItemGemColor = {},
}

-- ## colors
ColorMixin = {}
function ColorMixin:OnLoad(r, g, b, a) self:SetRGBA(r, g, b, a) end
function ColorMixin:SetRGBA(r, g, b, a) self.r, self.g, self.b, self.a = r, g, b, a or 1 end
function ColorMixin:SetRGB(r, g, b) self:SetRGBA(r, g, b, nil) end
function ColorMixin:GetRGB() return self.r, self.g, self.b end
function ColorMixin:GetRGBA() return self.r, self.g, self.b, self.a end
function ColorMixin:GetRGBAsBytes() return math.floor(self.r * 255 + 0.5), math.floor(self.g * 255 + 0.5), math.floor(self.b * 255 + 0.5) end
function ColorMixin:IsEqualTo(o) return self.r == o.r and self.g == o.g and self.b == o.b and self.a == o.a end
function ColorMixin:GenerateHexColor() return string.format("ff%02x%02x%02x", self:GetRGBAsBytes()) end
function ColorMixin:GenerateHexColorNoAlpha() return string.format("%02x%02x%02x", self:GetRGBAsBytes()) end
function ColorMixin:GenerateHexColorMarkup() return "|c" .. self:GenerateHexColor() end
function ColorMixin:WrapTextInColorCode(text) return "|c" .. self:GenerateHexColor() .. tostring(text) .. "|r" end
CreateColor = function(r, g, b, a) local c = CreateFromMixins(ColorMixin); c:OnLoad(r, g, b, a); return c end
CreateColorFromHexString = function(hex)
  local a, r, g, b = hex:match("^(%x%x)(%x%x)(%x%x)(%x%x)$")
  return CreateColor(tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, tonumber(a, 16) / 255)
end
WrapTextInColorCode = function(text, hex) return "|c" .. hex .. text .. "|r" end
NORMAL_FONT_COLOR = CreateColor(1, 0.82, 0)
GREEN_FONT_COLOR = CreateColor(0.1, 1, 0.1)
RED_FONT_COLOR = CreateColor(1, 0.1, 0.1)
HIGHLIGHT_FONT_COLOR = CreateColor(1, 1, 1)
GRAY_FONT_COLOR = CreateColor(0.5, 0.5, 0.5)
WHITE_FONT_COLOR = CreateColor(1, 1, 1)
DISABLED_FONT_COLOR = CreateColor(0.5, 0.5, 0.5)
LIGHTGRAY_FONT_COLOR = CreateColor(0.6, 0.6, 0.6)
LIGHTBLUE_FONT_COLOR = CreateColor(0.53, 0.67, 1)
BLUE_FONT_COLOR = CreateColor(0, 0.749, 0.953)
ORANGE_FONT_COLOR = CreateColor(1, 0.5, 0.25)
YELLOW_FONT_COLOR = CreateColor(1, 1, 0)
DARKYELLOW_FONT_COLOR = CreateColor(1, 0.82, 0)
BLACK_FONT_COLOR = CreateColor(0, 0, 0)
ERROR_COLOR = RED_FONT_COLOR
for q, c in pairs(ITEM_QUALITY_COLORS) do c.color = CreateColor(c.r, c.g, c.b) end
ITEM_QUALITY_COLORS[6] = { r = 0.9, g = 0.8, b = 0.5, hex = "|cffe6cc80", color = CreateColor(0.9, 0.8, 0.5) }
ITEM_QUALITY_COLORS[7] = { r = 0, g = 0.8, b = 1, hex = "|cff00ccff", color = CreateColor(0, 0.8, 1) }
GetItemQualityColor = function(q) local c = ITEM_QUALITY_COLORS[q] or ITEM_QUALITY_COLORS[1]; return c.r, c.g, c.b, c.hex:sub(3) end

-- ## table and string utilities
tIndexOf = function(t, v) for i = 1, #t do if t[i] == v then return i end end end
tFilter = function(t, pred, isIndexTable)
  local out = {}
  if isIndexTable then for _, v in ipairs(t) do if pred(v) then out[#out + 1] = v end end
  else for k, v in pairs(t) do if pred(v) then out[k] = v end end end
  return out
end
tInvert = function(t) local o = {} for k, v in pairs(t) do o[v] = k end return o end
tAppendAll = function(t, add) for _, v in ipairs(add) do t[#t + 1] = v end end
tDeleteItem = function(t, v) local n = 0 for i = #t, 1, -1 do if t[i] == v then table.remove(t, i); n = n + 1 end end return n end
tUnorderedRemove = function(t, i) t[i] = t[#t]; t[#t] = nil end
tCompare = function(a, b, depth)
  for k, v in pairs(a) do if type(v) == "table" and type(b[k]) == "table" then if not tCompare(v, b[k]) then return false end elseif b[k] ~= v then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end
tContains = tContains or function(t, v) return tIndexOf(t, v) ~= nil end
TableIsEmpty = function(t) return next(t) == nil end
TableHasAnyEntries = function(t) return t ~= nil and next(t) ~= nil end
GetKeysArray = function(t) local o = {} for k in pairs(t) do o[#o + 1] = k end return o end
GetValuesArray = function(t) local o = {} for _, v in pairs(t) do o[#o + 1] = v end return o end
CopyValuesAsKeys = function(t) local o = {} for _, v in ipairs(t) do o[v] = v end return o end
SafePack = function(...) return { n = select("#", ...), ... } end
SafeUnpack = function(t) return unpack(t, 1, t.n) end
MergeTable = function(dst, src) for k, v in pairs(src) do dst[k] = v end end
Clamp = function(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
Lerp = function(a, b, t) return a + (b - a) * t end
Round = function(v) return math.floor(v + 0.5) end
Saturate = function(v) return Clamp(v, 0, 1) end
ApproximatelyEqual = function(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end
GenerateClosure = function(f, ...) local n, a = select("#", ...), { ... }; return function(...) local args = { unpack(a, 1, n) }; local m = select("#", ...); for i = 1, m do args[n + i] = (select(i, ...)) end; return f(unpack(args, 1, n + m)) end end
FormatLargeNumber = function(n) return BreakUpLargeNumbers(n) end
AbbreviateNumbers = function(n) return tostring(n) end
StripHyperlinks = function(s) return (s:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
string.trim = string.trim or strtrim
strsplittable = function(d, s, n) return { strsplit(d, s, n) } end
strcmputf8i = function(a, b) a, b = a:lower(), b:lower(); if a < b then return -1 elseif a > b then return 1 end return 0 end
string.split = function(s, d) return strsplit(d, s) end
CreateTextureMarkup = function(file, fw, fh, w, h) return "|T" .. tostring(file) .. ":" .. (h or 0) .. ":" .. (w or 0) .. "|t" end
CreateAtlasMarkup = function(atlas, w, h) return "|A:" .. tostring(atlas) .. ":" .. (h or 0) .. ":" .. (w or 0) .. "|a" end
CreateSimpleTextureMarkup = function(file, w, h) return "|T" .. tostring(file) .. ":" .. (h or w or 0) .. ":" .. (w or 0) .. "|t" end

GetMoneyString = function(money, separateThousands)
  money = math.floor(money or 0)
  local g, s, c = math.floor(money / 10000), math.floor(money / 100) % 100, money % 100
  local gs = separateThousands and BreakUpLargeNumbers(g) or tostring(g)
  local parts = {}
  if g > 0 then parts[#parts + 1] = GOLD_AMOUNT_TEXTURE:format(gs) end
  if s > 0 then parts[#parts + 1] = SILVER_AMOUNT_TEXTURE:format(s) end
  if c > 0 or #parts == 0 then parts[#parts + 1] = COPPER_AMOUNT_TEXTURE:format(c) end
  return table.concat(parts, " ")
end

-- ## mixins
CreateAndInitFromMixin = function(mixin, ...) local o = CreateFromMixins(mixin); o:Init(...); return o end

CallbackRegistryMixin = {}
function CallbackRegistryMixin:OnLoad() self.callbackTables = { [1] = {}, [2] = {} } end
function CallbackRegistryMixin:Init() self:OnLoad() end
function CallbackRegistryMixin:SetUndefinedEventsAllowed(b) self.undefinedEventsAllowed = b end
function CallbackRegistryMixin:GenerateCallbackEvents(events)
  self.Event = self.Event or {}
  for _, e in ipairs(events) do self.Event[e] = e end
end
local function cbTable(self, event)
  if not self.callbackTables then self:OnLoad() end
  local t = self.callbackTables[1][event]
  if not t then t = {}; self.callbackTables[1][event] = t end
  return t
end
local ownerSeq = 0
function CallbackRegistryMixin:RegisterCallback(event, func, owner, ...)
  if type(event) ~= "string" then error("RegisterCallback 'event' requires string type.", 2) end
  if type(func) ~= "function" then error("RegisterCallback 'func' requires function type.", 2) end
  if owner == nil then ownerSeq = ownerSeq + 1; owner = ownerSeq end
  local n, args = select("#", ...), { ... }
  local t = cbTable(self, event)
  t[#t + 1] = { owner = owner, fn = func, n = n, args = args }
  return owner
end
function CallbackRegistryMixin:RegisterCallbackWithHandle(event, func, owner, ...)
  local o = self:RegisterCallback(event, func, owner, ...)
  local reg = self
  return { Unregister = function() reg:UnregisterCallback(event, o) end }
end
function CallbackRegistryMixin:UnregisterCallback(event, owner)
  local t = cbTable(self, event)
  for i = #t, 1, -1 do if t[i].owner == owner then table.remove(t, i) end end
end
function CallbackRegistryMixin:UnregisterEvents(events) for _, e in ipairs(events or GetKeysArray(self.Event or {})) do local t = cbTable(self, e); for i = #t, 1, -1 do t[i] = nil end end end
function CallbackRegistryMixin:HasRegistrantsForEvent(event) return #cbTable(self, event) > 0 end
function CallbackRegistryMixin:TriggerEvent(event, ...)
  local list = {}
  for i, c in ipairs(cbTable(self, event)) do list[i] = c end
  for _, c in ipairs(list) do
    local owner = c.owner
    if c.n > 0 then
      local a = { unpack(c.args, 1, c.n) }
      local m = select("#", ...)
      for i = 1, m do a[c.n + i] = (select(i, ...)) end
      if type(owner) == "table" then c.fn(owner, unpack(a, 1, c.n + m)) else c.fn(unpack(a, 1, c.n + m)) end
    elseif type(owner) == "table" then c.fn(owner, ...)
    else c.fn(...) end
  end
end
CallbackRegistryMixin.Event = {}

EventRegistry = CreateFromMixins(CallbackRegistryMixin)
EventRegistry:OnLoad()
EventRegistry:SetUndefinedEventsAllowed(true)
do
  local f
  function EventRegistry:RegisterFrameEventAndCallback(event, func, owner, ...)
    if not f then
      f = CreateFrame("Frame")
      f:SetScript("OnEvent", function(_, e, ...) EventRegistry:TriggerEvent(e, ...) end)
    end
    f:RegisterEvent(event)
    return self:RegisterCallback(event, func, owner, ...)
  end
  function EventRegistry:UnregisterFrameEventAndCallback(event, owner) self:UnregisterCallback(event, owner) end
end

FrameUtil = {
  RegisterFrameForEvents = function(frame, events) for _, e in ipairs(events) do frame:RegisterEvent(e) end end,
  UnregisterFrameForEvents = function(frame, events) for _, e in ipairs(events) do frame:UnregisterEvent(e) end end,
  RegisterFrameForUnitEvents = function(frame, events) for _, e in ipairs(events) do frame:RegisterEvent(e) end end,
  RegisterUpdateFunction = function(frame, _, fn) frame:SetScript("OnUpdate", fn) end,
  UnregisterUpdateFunction = function(frame) frame:SetScript("OnUpdate", nil) end,
}

EventUtil = {}
function EventUtil.ContinueOnAddOnLoaded(name, cb)
  if PG.loaded[name] then cb(); return end
  local f = CreateFrame("Frame")
  f:RegisterEvent("ADDON_LOADED")
  f:SetScript("OnEvent", function(self, _, n) if n == name then self:UnregisterAllEvents(); cb() end end)
end
function EventUtil.RegisterOnceFrameEventAndCallback(event, cb)
  local f = CreateFrame("Frame")
  f:RegisterEvent(event)
  f:SetScript("OnEvent", function(self, _, ...) self:UnregisterAllEvents(); cb(...) end)
end
function EventUtil.ContinueAfterAllEvents(cb, ...)
  local left, f = {}, CreateFrame("Frame")
  local n = select("#", ...)
  for i = 1, n do local e = select(i, ...); left[e] = true; f:RegisterEvent(e) end
  f:SetScript("OnEvent", function(self, e) left[e] = nil; self:UnregisterEvent(e); if next(left) == nil then cb() end end)
end
function EventUtil.ContinueOnPlayerLogin(cb) cb() end
function EventUtil.ContinueOnVariablesLoaded(cb) cb() end

-- SecondsFormatter (Blizzard's SharedXML/FormattingUtil): seconds -> "1 Hr 5 Min" style text.
SecondsFormatter = {
  Abbreviation = { None = 1, Truncate = 2, OneLetter = 3 },
  Interval = { Seconds = 1, Minutes = 2, Hours = 3, Days = 4 },
}
local INTERVALS = {
  { 1, { "Sec", "Sec", "s" }, "second" }, { 60, { "Min", "Min", "m" }, "minute" },
  { 3600, { "Hr", "Hr", "h" }, "hour" }, { 86400, { "Day", "Day", "d" }, "day" },
}
SecondsFormatterMixin = {}
function SecondsFormatterMixin:Init(approx, abbr, roundUpLast, lower)
  self.approximationSeconds, self.defaultAbbreviation, self.roundUpLastUnit, self.convertToLower = approx or 0, abbr or 1, roundUpLast, lower
  self.stripIntervalWhitespace, self.minInterval, self.desiredUnitCount = false, SecondsFormatter.Interval.Seconds, 2
end
function SecondsFormatterMixin:SetStripIntervalWhitespace(b) self.stripIntervalWhitespace = b end
function SecondsFormatterMixin:SetMinInterval(i) self.minInterval = i end
function SecondsFormatterMixin:GetMinInterval() return self.minInterval or 1 end
function SecondsFormatterMixin:GetMaxInterval() return #INTERVALS end
function SecondsFormatterMixin:SetDesiredUnitCount(n) self.desiredUnitCount = n end
function SecondsFormatterMixin:GetDesiredUnitCount() return self.desiredUnitCount or 2 end
function SecondsFormatterMixin:SetDefaultAbbreviation(a) self.defaultAbbreviation = a end
function SecondsFormatterMixin:GetDefaultAbbreviation() return self.defaultAbbreviation end
function SecondsFormatterMixin:Format(seconds, abbreviation)
  seconds = math.max(0, seconds or 0)
  local abbr = abbreviation or self.defaultAbbreviation or 1
  local minI, maxI = self:GetMinInterval(seconds), self:GetMaxInterval()
  local units = self:GetDesiredUnitCount(seconds)
  local parts, left = {}, seconds
  for i = maxI, minI, -1 do
    local size = INTERVALS[i][1]
    local n = math.floor(left / size)
    local last = #parts + 1 == units or i == minI
    if last and self.roundUpLastUnit and left - n * size > 0 then n = n + 1 end
    if n > 0 or (last and #parts == 0) then
      local label = INTERVALS[i][2][abbr] or INTERVALS[i][2][1]
      if abbr == 1 then label = INTERVALS[i][3] .. (n == 1 and "" or "s") end
      parts[#parts + 1] = n .. ((self.stripIntervalWhitespace and abbr == 3) and "" or " ") .. label
      left = left - n * size
      if #parts >= units then break end
    end
  end
  local s = table.concat(parts, " ")
  if self.convertToLower then s = s:lower() end
  return s
end
function SecondsFormatterMixin:FormatMillseconds(ms, a) return self:Format(ms / 1000, a) end

-- ## pools
local PoolMixin = {}
function PoolMixin:Acquire()
  local o = table.remove(self.inactive)
  local new = false
  if not o then o = self.create(self); new = true end
  self.active[o] = true
  self.numActive = self.numActive + 1
  if new and self.init then self.init(o) end
  return o, new
end
function PoolMixin:Release(o)
  if not self.active[o] then return false end
  self.active[o] = nil
  self.numActive = self.numActive - 1
  if self.reset then self.reset(self, o) end
  self.inactive[#self.inactive + 1] = o
  return true
end
function PoolMixin:ReleaseAll() for o in pairs(self.active) do self:Release(o) end end
function PoolMixin:EnumerateActive() return pairs(self.active) end
function PoolMixin:GetNumActive() return self.numActive end
function PoolMixin:IsActive(o) return self.active[o] == true end
function PoolMixin:EnumerateInactive() return ipairs(self.inactive) end
function PoolMixin:GetNextActive(cur) return (next(self.active, cur)) end
local function newPool(create, reset, init)
  local p = CreateFromMixins(PoolMixin)
  p.active, p.inactive, p.numActive, p.create, p.reset, p.init = {}, {}, 0, create, reset, init
  return p
end
Pool_HideAndClearAnchors = function(_, o) o:Hide(); o:ClearAllPoints() end
FramePool_HideAndClearAnchors = Pool_HideAndClearAnchors
CreateObjectPool = function(create, reset) return newPool(function(p) return create(p) end, reset) end
CreateFramePool = function(ftype, parent, template, reset, forbidden, init)
  return newPool(function() return CreateFrame(ftype, nil, parent, template) end, reset or Pool_HideAndClearAnchors, init)
end
CreateFontStringPool = function(parent, layer, sub, template, reset)
  return newPool(function() return parent:CreateFontString(nil, layer, template) end, reset or Pool_HideAndClearAnchors)
end
CreateTexturePool = function(parent, layer, sub, template, reset)
  return newPool(function() return parent:CreateTexture(nil, layer, template, sub) end, reset or Pool_HideAndClearAnchors)
end
CreateFramePoolCollection = function()
  local c = { pools = {} }
  function c:CreatePool(ftype, parent, template, reset) local p = CreateFramePool(ftype, parent, template, reset); self.pools[template or ftype] = p; return p end
  function c:GetOrCreatePool(ftype, parent, template, reset) return self.pools[template or ftype] or self:CreatePool(ftype, parent, template, reset) end
  function c:Acquire(template) return self.pools[template]:Acquire() end
  function c:ReleaseAll() for _, p in pairs(self.pools) do p:ReleaseAll() end end
  return c
end

-- ## items
-- ItemLocation: a bag slot (the playground has no equipment slots).
ItemLocationMixin = {}
function ItemLocationMixin:SetBagAndSlot(bag, slot) self.bagID, self.slotIndex = bag, slot end
function ItemLocationMixin:GetBagAndSlot() return self.bagID, self.slotIndex end
function ItemLocationMixin:IsBagAndSlot() return self.bagID ~= nil and self.slotIndex ~= nil end
function ItemLocationMixin:SetEquipmentSlot(s) self.equipmentSlotIndex = s end
function ItemLocationMixin:GetEquipmentSlot() return self.equipmentSlotIndex end
function ItemLocationMixin:IsEquipmentSlot() return self.equipmentSlotIndex ~= nil end
function ItemLocationMixin:HasAnyLocation() return self:IsBagAndSlot() or self:IsEquipmentSlot() end
function ItemLocationMixin:IsValid() return self:HasAnyLocation() end
function ItemLocationMixin:Clear() self.bagID, self.slotIndex, self.equipmentSlotIndex = nil, nil, nil end
function ItemLocationMixin:IsEqualTo(o) return o and self.bagID == o.bagID and self.slotIndex == o.slotIndex and self.equipmentSlotIndex == o.equipmentSlotIndex end
function ItemLocationMixin:IsEqualToBagAndSlot(b, s) return self.bagID == b and self.slotIndex == s end
ItemLocation = {}
function ItemLocation:CreateFromBagAndSlot(bag, slot) local l = CreateFromMixins(ItemLocationMixin); l:SetBagAndSlot(bag, slot); return l end
function ItemLocation:CreateFromEquipmentSlot(s) local l = CreateFromMixins(ItemLocationMixin); l:SetEquipmentSlot(s); return l end
function ItemLocation:CreateEmpty() return CreateFromMixins(ItemLocationMixin) end

-- Item: item data is always "cached" in the playground, so the continue callbacks run at once.
ItemMixin = {}
function ItemMixin:GetItemID()
  if self.itemID then return self.itemID end
  if self.itemLink then return tonumber(self.itemLink:match("item:(%d+)")) end
  if self.itemLocation then return C_Item.GetItemID(self.itemLocation) end
end
function ItemMixin:GetItemLink()
  if self.itemLink then return self.itemLink end
  if self.itemLocation then return C_Item.GetItemLink(self.itemLocation) end
  if self.itemID then return (select(2, C_Item.GetItemInfo(self.itemID))) end
end
function ItemMixin:GetItemLocation() return self.itemLocation end
function ItemMixin:HasItemLocation() return self.itemLocation ~= nil end
function ItemMixin:IsItemEmpty()
  if self.itemLocation then return not C_Item.DoesItemExist(self.itemLocation) end
  return self:GetItemID() == nil
end
function ItemMixin:IsItemDataCached() return true end
function ItemMixin:IsItemInPlayersControl() return self.itemLocation ~= nil end
function ItemMixin:GetItemName() local id = self:GetItemLink() or self:GetItemID(); return id and (C_Item.GetItemInfo(id)) end
function ItemMixin:GetItemQuality() local id = self:GetItemLink() or self:GetItemID(); return id and select(3, C_Item.GetItemInfo(id)) end
function ItemMixin:GetItemQualityColor() local c = ITEM_QUALITY_COLORS[self:GetItemQuality() or 1] or ITEM_QUALITY_COLORS[1]; return c end
function ItemMixin:GetItemIcon() local id = self:GetItemID(); return id and C_Item.GetItemIconByID(id) end
function ItemMixin:GetCurrentItemLevel() local id = self:GetItemLink() or self:GetItemID(); return id and select(4, C_Item.GetItemInfo(id)) end
function ItemMixin:GetInventoryType() return 0 end
function ItemMixin:GetItemGUID() local id = self:GetItemID(); return id and ("Item-1-0-" .. id) end
function ItemMixin:GetStackCount() return self.itemLocation and C_Item.GetStackCount(self.itemLocation) or 1 end
-- Data for an item the playground does not know never arrives (as for a bad id in the client).
local function itemKnown(i)
  if i.itemLocation then return C_Item.DoesItemExist(i.itemLocation) end
  local id = i:GetItemLink() or i:GetItemID()
  return id ~= nil and C_Item.GetItemInfo(id) ~= nil
end
function ItemMixin:ContinueOnItemLoad(cb) if itemKnown(self) then cb() end end
function ItemMixin:ContinueWithCancelOnItemLoad(cb) if itemKnown(self) then cb() end; return noop end
function ItemMixin:Clear() self.itemID, self.itemLink, self.itemLocation = nil, nil, nil end
function ItemMixin:LockItem() end
function ItemMixin:UnlockItem() end
function ItemMixin:IsItemLocked() return false end
Item = {}
function Item:CreateFromItemID(id) local i = CreateFromMixins(ItemMixin); i.itemID = id; return i end
function Item:CreateFromItemLink(link) local i = CreateFromMixins(ItemMixin); i.itemLink = link; return i end
function Item:CreateFromItemLocation(loc) local i = CreateFromMixins(ItemMixin); i.itemLocation = loc; return i end
function Item:CreateFromBagAndSlot(b, s) return Item:CreateFromItemLocation(ItemLocation:CreateFromBagAndSlot(b, s)) end
function Item:CreateFromItemGUID(guid) return Item:CreateFromItemID(tonumber(tostring(guid):match("(%d+)$"))) end

Spell = {}
function Spell:CreateFromSpellID(id)
  return { spellID = id, GetSpellID = function(s) return s.spellID end, ContinueOnSpellLoad = function(_, cb) cb() end,
    IsSpellDataCached = function() return true end, GetSpellName = function(s) return C_Spell.GetSpellName(s.spellID) end }
end

ContinuableContainer = {}
function ContinuableContainer:Create()
  local c = { items = {} }
  function c:AddContinuable(x) self.items[#self.items + 1] = x end
  function c:AddContinuables(xs) for _, x in ipairs(xs) do self:AddContinuable(x) end end
  function c:ContinueOnLoad(cb) cb(); return noop end
  function c:Cancel() end
  function c:RemoveAllContinuables() self.items = {} end
  function c:AreAnyLoadsOutstanding() return false end
  return c
end

-- ## CBOR (C_EncodingUtil.SerializeCBOR / DeserializeCBOR): the RFC 8949 subset Lua values need.
local CBOR = {}
local function cborHead(buf, major, n)
  local m = major * 32
  if n < 24 then buf[#buf + 1] = string.char(m + n)
  elseif n < 256 then buf[#buf + 1] = string.char(m + 24, n)
  elseif n < 65536 then buf[#buf + 1] = string.char(m + 25, math.floor(n / 256), n % 256)
  elseif n < 4294967296 then
    buf[#buf + 1] = string.char(m + 26, math.floor(n / 16777216), math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
  else
    local hi, lo = math.floor(n / 4294967296), n % 4294967296
    buf[#buf + 1] = string.char(m + 27, math.floor(hi / 16777216), math.floor(hi / 65536) % 256, math.floor(hi / 256) % 256, hi % 256,
      math.floor(lo / 16777216), math.floor(lo / 65536) % 256, math.floor(lo / 256) % 256, lo % 256)
  end
end
local function float64(buf, x)
  local sign = 0
  if x < 0 or (x == 0 and 1 / x < 0) then sign = 1; x = -x end
  local e, m
  if x ~= x then e, m = 2047, 2 ^ 51
  elseif x == math.huge then e, m = 2047, 0
  elseif x == 0 then e, m = 0, 0
  else
    e = math.floor(math.log(x) / math.log(2))
    local f = x / 2 ^ e
    if f >= 2 then f = f / 2; e = e + 1 elseif f < 1 then f = f * 2; e = e - 1 end
    if e + 1023 <= 0 then m = x / 2 ^ -1074; e = 0 -- subnormal
    else m = (f - 1) * 2 ^ 52; e = e + 1023 end
  end
  local bytes = {}
  for i = 8, 3, -1 do bytes[i] = m % 256; m = math.floor(m / 256) end
  bytes[2] = (e % 16) * 16 + m
  bytes[1] = sign * 128 + math.floor(e / 16)
  buf[#buf + 1] = string.char(251) .. string.char(unpack(bytes))
end
local function isArray(t)
  local n = #t
  if n == 0 then return next(t) == nil end
  local c = 0
  for _ in pairs(t) do c = c + 1 end
  return c == n
end
local function encode(buf, v)
  local t = type(v)
  if t == "number" then
    if v == math.floor(v) and v >= -18446744073709551616 and v < 18446744073709551616 and v == v then
      if v >= 0 then cborHead(buf, 0, v) else cborHead(buf, 1, -1 - v) end
    else float64(buf, v) end
  elseif t == "string" then cborHead(buf, 3, #v); buf[#buf + 1] = v
  elseif t == "boolean" then buf[#buf + 1] = string.char(v and 245 or 244)
  elseif t == "nil" then buf[#buf + 1] = string.char(246)
  elseif t == "table" then
    if isArray(v) and #v > 0 then
      cborHead(buf, 4, #v)
      for i = 1, #v do encode(buf, v[i]) end
    else
      local n = 0
      for _ in pairs(v) do n = n + 1 end
      cborHead(buf, 5, n)
      for k, x in pairs(v) do encode(buf, k); encode(buf, x) end
    end
  else error("SerializeCBOR: cannot encode a " .. t, 3) end
end
function CBOR.encode(v) local buf = {}; encode(buf, v); return table.concat(buf) end
local function decodeAt(s, i)
  local b = s:byte(i)
  if not b then error("DeserializeCBOR: truncated data", 0) end
  local major, info = math.floor(b / 32), b % 32
  i = i + 1
  local n
  if info < 24 then n = info
  elseif info <= 27 then
    local len = ({ [24] = 1, [25] = 2, [26] = 4, [27] = 8 })[info]
    if major == 7 and info >= 25 then
      local bs = { s:byte(i, i + len - 1) }
      i = i + len
      if info == 25 then -- half
        local v = bs[1] * 256 + bs[2]
        local sign, e, m = math.floor(v / 32768), math.floor(v / 1024) % 32, v % 1024
        local r = e == 0 and m * 2 ^ -24 or (e == 31 and (m == 0 and math.huge or 0 / 0) or (1 + m / 1024) * 2 ^ (e - 15))
        return sign == 1 and -r or r, i
      elseif info == 26 then
        local sign, e = math.floor(bs[1] / 128), (bs[1] % 128) * 2 + math.floor(bs[2] / 128)
        local m = ((bs[2] % 128) * 256 + bs[3]) * 256 + bs[4]
        local r = e == 0 and m * 2 ^ -149 or (e == 255 and (m == 0 and math.huge or 0 / 0) or (1 + m / 8388608) * 2 ^ (e - 127))
        return sign == 1 and -r or r, i
      else
        local sign, e = math.floor(bs[1] / 128), (bs[1] % 128) * 16 + math.floor(bs[2] / 16)
        local m = bs[2] % 16
        for k = 3, 8 do m = m * 256 + bs[k] end
        local r = e == 0 and m * 2 ^ -1074 or (e == 2047 and (m == 0 and math.huge or 0 / 0) or (1 + m / 2 ^ 52) * 2 ^ (e - 1023))
        return sign == 1 and -r or r, i
      end
    end
    n = 0
    for k = 0, len - 1 do n = n * 256 + s:byte(i + k) end
    i = i + len
  elseif info == 31 then n = nil -- indefinite length
  else error("DeserializeCBOR: bad additional info " .. info, 0) end
  if major == 0 then return n, i
  elseif major == 1 then return -1 - n, i
  elseif major == 2 or major == 3 then
    if n then return s:sub(i, i + n - 1), i + n end
    local parts = {}
    while s:byte(i) ~= 255 do local p; p, i = decodeAt(s, i); parts[#parts + 1] = p end
    return table.concat(parts), i + 1
  elseif major == 4 then
    local t = {}
    if n then for k = 1, n do t[k], i = decodeAt(s, i) end
    else local k = 0; while s:byte(i) ~= 255 do k = k + 1; t[k], i = decodeAt(s, i) end; i = i + 1 end
    return t, i
  elseif major == 5 then
    local t = {}
    local function pair() local k, v; k, i = decodeAt(s, i); v, i = decodeAt(s, i); if k ~= nil then t[k] = v end end
    if n then for _ = 1, n do pair() end
    else while s:byte(i) ~= 255 do pair() end; i = i + 1 end
    return t, i
  elseif major == 6 then return decodeAt(s, i) -- tags: the value as is
  else
    if n == 20 then return false, i elseif n == 21 then return true, i end
    return nil, i
  end
end
function CBOR.decode(s)
  if type(s) ~= "string" then error("DeserializeCBOR: string expected", 2) end
  local v = decodeAt(s, 1)
  return v
end
PG.CBOR = CBOR

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
C_EncodingUtil = {
  SerializeCBOR = function(v) return CBOR.encode(v) end,
  DeserializeCBOR = function(s) return CBOR.decode(s) end,
  EncodeBase64 = function(s)
    local out = {}
    for i = 1, #s, 3 do
      local a, b, c = s:byte(i, i + 2)
      local n = a * 65536 + (b or 0) * 256 + (c or 0)
      local q = { math.floor(n / 262144) % 64, math.floor(n / 4096) % 64, math.floor(n / 64) % 64, n % 64 }
      out[#out + 1] = B64:sub(q[1] + 1, q[1] + 1) .. B64:sub(q[2] + 1, q[2] + 1) .. (b and B64:sub(q[3] + 1, q[3] + 1) or "=") .. (c and B64:sub(q[4] + 1, q[4] + 1) or "=")
    end
    return table.concat(out)
  end,
  DecodeBase64 = function(s)
    s = s:gsub("[^%w%+/]", "")
    local out = {}
    for i = 1, #s, 4 do
      local n, k = 0, 0
      for j = i, math.min(i + 3, #s) do n = n * 64 + (B64:find(s:sub(j, j), 1, true) - 1); k = k + 1 end
      for _ = k, 3 do n = n * 64 end
      local bytes = { math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256 }
      for j = 1, k - 1 do out[#out + 1] = string.char(bytes[j]) end
    end
    return table.concat(out)
  end,
  SerializeJSON = function(v) return PG.json(v) end,
}

-- ## misc FrameXML
ChatFrameUtil = { InsertLink = function(link) return false end, OpenChat = noop }
TooltipDataProcessor = { AddTooltipPostCall = noop, AddLinePreCall = noop, AddLinePostCall = noop, AllTypes = "ALL" }
C_TooltipInfo = { GetHyperlink = function() return nil end, GetItemKey = function() return nil end,
  GetBagItem = function() return nil end, GetItemByID = function() return nil end }
DynamicResizeButton_Resize = function(b)
  local pad = b.dynamicResizePadding or b.fitTextWidthPadding or 40
  b:SetWidth(math.max(b.minWidth or 0, b:GetTextWidth() + pad))
end
DynamicResizeButtonMixin = { OnLoad = noop, OnShow = function(self) DynamicResizeButton_Resize(self) end,
  SetText = function(self, t) PG.Button.SetText(self, t); DynamicResizeButton_Resize(self) end }
NineSliceUtil = { ApplyLayoutByName = noop, ApplyLayout = noop, ApplyUniqueCornersLayout = noop, AddLayout = noop,
  GetLayout = function() return {} end, DisableSharpening = noop }
NineSliceLayouts = setmetatable({}, { __index = function() return {} end })
NineSlicePanelMixin = { OnLoad = noop, GetFrameLayoutType = function() end, SetBorderColor = noop, SetCenterColor = noop }
TextureKitConstants = { SetVisibility = true, UseAtlasSize = true, IgnoreAtlasSize = false }
Professions = { GetQuantitiesAllocated = function() return 0 end, SetupQualityReagentTooltip = noop,
  SetupReagentQualityPickerTooltip = noop }
StackSplitFrame = { OpenStackSplitFrame = noop, Hide = noop, IsShown = function() return false end }
ItemRefTooltip = GameTooltip
BattlePetTooltip = setmetatable({}, { __index = function() return noop end })
FloatingBattlePetTooltip = BattlePetTooltip
ShoppingTooltip1, ShoppingTooltip2 = GameTooltip, GameTooltip

-- Settings (Game Menu > Options > AddOns): subcategories and layout categories on top of shims.lua's canvas ones.
function Settings.RegisterCanvasLayoutSubcategory(parent, panel, name)
  local cat = Settings.RegisterCanvasLayoutCategory(panel, name)
  cat.parent = parent
  return cat
end
function Settings.RegisterVerticalLayoutCategory(name) return Settings.RegisterCanvasLayoutCategory(nil, name), { AddInitializer = noop } end
function Settings.GetCategory(id) for _, c in ipairs(PG.settingsCategories) do if c.ID == id or c.name == id then return c end end end
SettingsPanel = CreateFrame("Frame", "SettingsPanel", UIParent)
SettingsPanel:Hide()
function SettingsPanel:Open() self:Show() end
function SettingsPanel:OpenToCategory(id) Settings.OpenToCategory(id) end
InterfaceOptions_AddCategory = noop
InterfaceOptionsFrame_OpenToCategory = function(p) PG.settingsOpened = p end

-- Frames other add-ons hook that the playground has no use for.
ObjectiveTrackerBlocksFrame = CreateFrame("Frame", "ObjectiveTrackerBlocksFrame", UIParent)
ObjectiveTrackerBlocksFrame:Hide()
