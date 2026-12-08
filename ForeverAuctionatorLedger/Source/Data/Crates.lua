-- Waylaid Crates on WoW: Forever (AHL-219): what each empty crate accepts and the sealed crate it becomes.
-- Built by hand from public guides, cross-checked against the client's item table:
--   https://foreverdb.net/guide/waylaid-crates-and-trade-reputation (client build 1.60.1.70959, checked 2026-11-21)
--   https://www.foreverwiki.net/professions/craftsmans-writs/ (updated 2026-12-01)
--   item ids, names, crate quality and the sealed crates: Wago ItemSparse of build 1.60.1.71309
--   (https://wago.tools/db2/ItemSparse/csv?build=1.60.1.71309), checked 2026-12-07.
-- [empty crate item id] = { tier (1 Apprentice, 2 Journeyman, 3 Expert, 4 Artisan), kind, quality (1 white, 2 green),
-- sealed (the sealed crate it turns into), bundles = { { itemID, qty, English name }, ... } }: fill it with any ONE
-- bundle. A crate missing here learns its bundles from its own tooltip (UI/Tooltip.lua, Favor.ParseBundles).
-- SEALED: [sealed crate id] = { tier, quality }; tier 5 (Elite) crates have no empty crate yet.
local A = AHLedger
A.CrateData = {
  TIERS = { "Apprentice", "Journeyman", "Expert", "Artisan", "Elite" },
  SEALED = {
    [248765] = { 1, 1 }, [248766] = { 2, 1 }, [248767] = { 3, 1 }, [248768] = { 4, 1 }, [248769] = { 5, 1 },
    [248770] = { 1, 2 }, [248771] = { 2, 2 }, [248772] = { 3, 2 }, [248773] = { 4, 2 }, [248774] = { 5, 2 },
    [248775] = { 1, 3 }, [248776] = { 2, 3 }, [248777] = { 3, 3 }, [248778] = { 4, 3 }, [248779] = { 5, 3 },
  },
  CRATES = {
    [248682] = { tier = 1, kind = "Herbs", quality = 1, sealed = 248765, -- Waylaid Crate: Apprentice Herbs
      bundles = { { 2447, 20, "Peacebloom" }, { 765, 20, "Silverleaf" }, { 2449, 10, "Earthroot" }, { 785, 10, "Mageroyal" }, { 2450, 10, "Briarthorn" } } },
    [248683] = { tier = 1, kind = "Ore", quality = 1, sealed = 248765, -- Waylaid Crate: Apprentice Ore
      bundles = { { 2770, 20, "Copper Ore" }, { 2771, 20, "Tin Ore" } } },
    [248684] = { tier = 1, kind = "Textiles", quality = 1, sealed = 248765, -- Waylaid Crate: Apprentice Textiles
      bundles = { { 2589, 40, "Linen Cloth" }, { 2318, 20, "Light Leather" } } },
    [248685] = { tier = 1, kind = "Curiosities", quality = 1, sealed = 248765, -- Waylaid Crate: Apprentice Curiosities
      bundles = { { 10940, 20, "Strange Dust" }, { 10939, 4, "Greater Magic Essence" }, { 10978, 6, "Small Glimmering Shard" }, { 11084, 2, "Large Glimmering Shard" } } },
    [248702] = { tier = 1, kind = "Fabrics", quality = 2, sealed = 248770, -- Waylaid Crate: Apprentice Fabrics
      bundles = { { 4231, 2, "Cured Light Hide" }, { 2996, 20, "Bolt of Linen Cloth" } } },
    [248703] = { tier = 1, kind = "Ingots", quality = 2, sealed = 248770, -- Waylaid Crate: Apprentice Ingots
      bundles = { { 2840, 20, "Copper Bar" }, { 3576, 20, "Tin Bar" }, { 2841, 10, "Bronze Bar" } } },
    [248704] = { tier = 1, kind = "Parts", quality = 2, sealed = 248770, -- Waylaid Crate: Apprentice Parts
      bundles = { { 4359, 16, "Handful of Copper Bolts" }, { 4361, 16, "Copper Tube" }, { 4363, 4, "Copper Modulator" } } },
    [248686] = { tier = 2, kind = "Herbs", quality = 1, sealed = 248766, -- Waylaid Crate: Journeyman Herbs
      bundles = { { 3820, 10, "Stranglekelp" }, { 2453, 10, "Bruiseweed" }, { 3355, 10, "Wild Steelbloom" }, { 3369, 10, "Grave Moss" }, { 3356, 10, "Kingsblood" } } },
    [248687] = { tier = 2, kind = "Ore", quality = 1, sealed = 248766, -- Waylaid Crate: Journeyman Ore
      bundles = { { 2775, 10, "Silver Ore" }, { 2772, 20, "Iron Ore" } } },
    [248688] = { tier = 2, kind = "Textiles", quality = 1, sealed = 248766, -- Waylaid Crate: Journeyman Textiles
      bundles = { { 2592, 20, "Wool Cloth" }, { 4306, 40, "Silk Cloth" }, { 2319, 20, "Medium Leather" } } },
    [248689] = { tier = 2, kind = "Curiosities", quality = 1, sealed = 248766, -- Waylaid Crate: Journeyman Curiosities
      bundles = { { 11083, 20, "Soul Dust" }, { 11082, 4, "Greater Astral Essence" }, { 11138, 6, "Small Glowing Shard" }, { 11139, 2, "Large Glowing Shard" } } },
    [248705] = { tier = 2, kind = "Fabrics", quality = 2, sealed = 248771, -- Waylaid Crate: Journeyman Fabrics
      bundles = { { 2997, 6, "Bolt of Woolen Cloth" }, { 4305, 10, "Bolt of Silk Cloth" }, { 4233, 2, "Cured Medium Hide" } } },
    [248706] = { tier = 2, kind = "Ingots", quality = 2, sealed = 248771, -- Waylaid Crate: Journeyman Ingots
      bundles = { { 2842, 10, "Silver Bar" }, { 3575, 20, "Iron Bar" } } },
    [248707] = { tier = 2, kind = "Parts", quality = 2, sealed = 248771, -- Waylaid Crate: Journeyman Parts
      bundles = { { 4371, 8, "Bronze Tube" }, { 4375, 7, "Whirring Bronze Gizmo" }, { 4382, 4, "Bronze Framework" }, { 10558, 45, "Gold Power Core" } } },
    [248690] = { tier = 3, kind = "Earthly Herbs", quality = 1, sealed = 248767, -- Waylaid Crate: Earthly Expert Herbs
      bundles = { { 3357, 20, "Liferoot" }, { 3818, 10, "Fadeleaf" }, { 3821, 10, "Goldthorn" }, { 3358, 10, "Khadgar's Whisker" } } },
    [248691] = { tier = 3, kind = "Flowering Herbs", quality = 1, sealed = 248767, -- Waylaid Crate: Flowering Expert Herbs
      bundles = { { 3819, 10, "Wintersbite" }, { 4625, 10, "Firebloom" }, { 8831, 20, "Purple Lotus" }, { 8836, 10, "Arthas' Tears" } } },
    [248692] = { tier = 3, kind = "Ore", quality = 1, sealed = 248767, -- Waylaid Crate: Expert Ore
      bundles = { { 2776, 10, "Gold Ore" }, { 3858, 20, "Mithril Ore" } } },
    [248693] = { tier = 3, kind = "Textiles", quality = 1, sealed = 248767, -- Waylaid Crate: Expert Textiles
      bundles = { { 4338, 40, "Mageweave Cloth" }, { 4234, 20, "Heavy Leather" } } },
    [248694] = { tier = 3, kind = "Curiosities", quality = 1, sealed = 248767, -- Waylaid Crate: Expert Curiosities
      bundles = { { 11137, 20, "Vision Dust" }, { 11135, 4, "Greater Mystic Essence" }, { 11177, 6, "Small Radiant Shard" }, { 11178, 2, "Large Radiant Shard" } } },
    [248708] = { tier = 3, kind = "Fabrics", quality = 2, sealed = 248772, -- Waylaid Crate: Expert Fabrics
      bundles = { { 4339, 8, "Bolt of Mageweave" }, { 4236, 2, "Cured Heavy Hide" } } },
    [248709] = { tier = 3, kind = "Ingots", quality = 2, sealed = 248772, -- Waylaid Crate: Expert Ingots
      bundles = { { 3860, 20, "Mithril Bar" }, { 3859, 15, "Steel Bar" }, { 3577, 10, "Gold Bar" } } },
    [248710] = { tier = 3, kind = "Parts", quality = 2, sealed = 248772, -- Waylaid Crate: Expert Parts
      bundles = { { 4387, 8, "Iron Strut" }, { 10559, 5, "Mithril Tube" }, { 10560, 12, "Unstable Trigger" }, { 10561, 5, "Mithril Casing" } } },
    [248695] = { tier = 4, kind = "Earthly Herbs", quality = 1, sealed = 248768, -- Waylaid Crate: Earthly Artisan Herbs
      bundles = { { 13464, 10, "Golden Sansam" }, { 8838, 20, "Sungrass" }, { 8839, 10, "Blindweed" }, { 8845, 10, "Ghost Mushroom" }, { 8846, 10, "Gromsblood" } } },
    [248696] = { tier = 4, kind = "Flowering Herbs", quality = 1, sealed = 248768, -- Waylaid Crate: Flowering Artisan Herbs
      bundles = { { 13463, 20, "Dreamfoil" }, { 13465, 20, "Mountain Silversage" }, { 13466, 20, "Plaguebloom" }, { 13467, 20, "Icecap" } } },
    [248697] = { tier = 4, kind = "Ore", quality = 1, sealed = 248768, -- Waylaid Crate: Artisan Ore
      bundles = { { 7911, 10, "Truesilver Ore" }, { 10620, 20, "Thorium Ore" }, { 11370, 20, "Dark Iron Ore" } } },
    [248698] = { tier = 4, kind = "Textiles", quality = 1, sealed = 248768, -- Waylaid Crate: Artisan Textiles
      bundles = { { 14047, 40, "Runecloth" }, { 4304, 20, "Thick Leather" }, { 8170, 20, "Rugged Leather" } } },
    [248699] = { tier = 4, kind = "Curiosities", quality = 1, sealed = 248768, -- Waylaid Crate: Artisan Curiosities
      bundles = { { 11176, 20, "Dream Dust" }, { 11175, 4, "Greater Nether Essence" }, { 14343, 6, "Small Brilliant Shard" }, { 14344, 2, "Large Brilliant Shard" } } },
    [248711] = { tier = 4, kind = "Fabrics", quality = 2, sealed = 248773, -- Waylaid Crate: Artisan Fabrics
      bundles = { { 14048, 8, "Bolt of Runecloth" }, { 8172, 2, "Cured Thick Hide" } } },
    [248712] = { tier = 4, kind = "Ingots", quality = 2, sealed = 248773, -- Waylaid Crate: Artisan Ingots
      bundles = { { 11371, 2, "Dark Iron Bar" }, { 6037, 10, "Truesilver Bar" }, { 12359, 20, "Thorium Bar" } } },
    [248713] = { tier = 4, kind = "Parts", quality = 2, sealed = 248773, -- Waylaid Crate: Artisan Parts
      bundles = { { 15994, 5, "Thorium Widget" }, { 18631, 5, "Truesilver Transformer" }, { 16000, 2, "Thorium Tube" } } },
  },
}
