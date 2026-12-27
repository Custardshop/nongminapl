-- ============================================================================
-- NONGMIN TRADE APL - Pink Edition ♡
-- Features:
--   - Cute pink UI, auto-scales on small screens
--   - Item tab filters: ตัวละคร / Gamepass / อื่นๆ
--   - Clean Minimize mode (compacts to floating bar with zero overlap)
--   - Live Inventory Sync: pulls & updates ONLY items currently owned in bag
--   - 4 Tradeable Categories: ไอเท็ม / Secret (egg), Gear, Pet, ดาวตัวละคร (char)
--   - Deep In-Game Image Resolver (Images folder + UI/Meta/Equip/Pets/Defs)
--   - Customer Selector + Shopping Cart with -, qty, +, ∞ (Max), X & Round Estimator
--   - Automated Multi-Round Trading via ReplicatedStorage.Remotes.Trade & TradeEv
-- ============================================================================

if type(_G.APL_Trade_Cleanup) == "function" then
    pcall(_G.APL_Trade_Cleanup)
end

-- ============================================================================
-- ตั้งค่า
-- ============================================================================
-- true = เชื่อผลจาก Meta.GearTradeable ของเกม
-- ถ้าแท็บ Gear ว่างผิดปกติ ให้เปลี่ยนเป็น false
local STRICT_GEAR_CHECK = true
-- คำที่ใช้แยกหมวด Gamepass (ตัวพิมพ์เล็ก ดูจาก key และชื่อ)
local GAMEPASS_WORDS = { "pass", "vip", "voucher", "speed", "autoskip", "auto skip", "drops", "บัตร" }
-- บังคับหมวดรายชิ้น เช่น ["key_ของเกม"] = "pass" / "char" / "charm" / "hide"
local FORCE_GROUP = {}
local ASK_WAIT = 20   -- รอลูกค้ากดรับกี่วินาที ก่อนส่งคำขอซ้ำ
local ASK_MAX = 3     -- ส่งคำขอสูงสุดกี่ครั้งต่อรอบ
-- ตัวละครที่เทรดได้ (ตัวพิมพ์ใหญ่ ไม่มีเว้นวรรค) ตัวอื่นจะไม่แสดง
local TRADEABLE_CHARS = {
    SOULKING = true,
    MASKEDSOVEREIGN = true,
    ABSOLUTEDESPAIR = true,
    FINALMOONFANG = true,
    CONTRACTQUEEN = true,
    NUMBERONEHERO = true,
    CRIMSONLIONESS = true,
    STITCHEDSCYTHEMASTER = true,
}
-- ขนาดตารางของรูป sprite sheet รายตัว (ชื่อพิมพ์ใหญ่)
-- 6 = ตาราง 6x6, 7 = ตาราง 7x7, 1 = รูปเดี่ยว ไม่ต้องตัด
local SHEET_GRID = {
    ["ABSOLUTE DESPAIR"] = 7,
    ["CRIMSON LIONESS"] = 6,
    ["FINAL MOON FANG"] = 6,
    ["NUMBER ONE HERO"] = 6,
    ["SOUL KING"] = 6,
    ["CONTRACT QUEEN"] = 1,
    ["STITCHED SCYTHEMASTER"] = 1,
    ["MASKED SOVEREIGN"] = 1,
    ["ELEMENTAL KEY"] = 1,
}

-- การเรียกโมดูลของเกมอาจทำให้สิทธิ์ของเธรดลดลง (lacking capability Plugin)
-- จึงต้องคืนสิทธิ์ก่อนแตะ UI ทุกครั้ง
local setIdentity = setthreadidentity or setidentity or setthreadcontext
local function elevate()
    if setIdentity then pcall(setIdentity, 8) end
end
elevate()

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

-- ============================================================================
-- Safe Module & Remote Loaders
-- ============================================================================
local function safeRequire(inst)
    if not inst then return nil end
    local ok, mod = pcall(require, inst)
    return ok and mod or nil
end

local function try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, res = pcall(fn, ...)
    if ok then return res end
    return nil
end

-- table.insert(t, nil) ทำให้ ipairs หยุดกลางทาง จึงต้องกรอง nil
local function push(t, v)
    if v ~= nil then table.insert(t, v) end
end

local function isLocked(v)
    return (v.lock or v.locked or v.lk or v.isLocked or v.Locked or v.fav or v.favorite or v.bound) and true or false
end

local ClientFolder = ReplicatedStorage:FindFirstChild("Client")
local SharedFolder = ReplicatedStorage:FindFirstChild("Shared")
local ImagesFolder = ReplicatedStorage:FindFirstChild("Images")
local RemotesFolder = ReplicatedStorage:FindFirstChild("Remotes")

local Net = SharedFolder and safeRequire(SharedFolder:FindFirstChild("Net"))
local Defs = SharedFolder and safeRequire(SharedFolder:FindFirstChild("Defs"))
local Pets = SharedFolder and safeRequire(SharedFolder:FindFirstChild("Pets"))
local Equip = SharedFolder and safeRequire(SharedFolder:FindFirstChild("Equip"))
local Meta = SharedFolder and safeRequire(SharedFolder:FindFirstChild("Meta"))
local Auction = SharedFolder and safeRequire(SharedFolder:FindFirstChild("Auction"))
local ExchangeItems = SharedFolder and safeRequire(SharedFolder:FindFirstChild("ExchangeItems"))
local ExchangeContract = SharedFolder and safeRequire(SharedFolder:FindFirstChild("ExchangeContract"))
local UI = ClientFolder and safeRequire(ClientFolder:FindFirstChild("UI"))

elevate()

local function getRemote(kind, name)
    if type(Net) == "table" and Net[kind] then
        local ok, r = pcall(Net[kind], name)
        elevate()
        if ok and r then return r end
    end
    if RemotesFolder then
        local r = RemotesFolder:FindFirstChild(name)
        if r then return r end
    end
    return nil
end

local function getTradeFunc()
    return getRemote("Func", "Trade") or getRemote("RemoteFunction", "Trade")
end

local function getTradeEvent()
    return getRemote("Event", "TradeEv") or getRemote("RemoteEvent", "TradeEv")
end

local function invokeTrade(timeoutSec, ...)
    local fn = getTradeFunc()
    if not fn then return false, "Trade remote not found" end
    local args = table.pack(...)
    local done = false
    local ok, res = false, nil
    task.spawn(function()
        ok, res = pcall(function()
            return fn:InvokeServer(table.unpack(args, 1, args.n))
        end)
        done = true
    end)
    local deadline = os.clock() + (timeoutSec or 5)
    while not done and os.clock() < deadline do
        task.wait(0.05)
    end
    if not done then
        return false, "timeout"
    end
    return ok, res
end

-- ============================================================================
-- Deep In-Game Image Resolver
-- ============================================================================
local ImageExact = {}
local ImageLower = {}
local ImageNorm = {}
local ImageEntries = {} -- { nameLower, norm, value }

local function normalizeImgKey(s)
    return string.lower(tostring(s or "")):gsub("[^%w]", "")
end

local SPRITE_SHEET_PREFIXES = {
    "fx_", "ui_", "map_", "an_", "ult_", "sp_", "atk_", "md_", "sm_",
    "lv_", "mr_", "mrv_", "tile_", "bn_", "hd_", "dc_", "ws_", "dg_",
    "dv_", "sk_", "summon_", "charmauras", "charmpendants",
    "charmtraits", "charmtails", "charmreplacements", "charmstreasury",
}

local function isSpriteSheetName(lowName)
    for _, pfx in ipairs(SPRITE_SHEET_PREFIXES) do
        if string.sub(lowName, 1, #pfx) == pfx then
            return true
        end
    end
    return false
end

local function indexImagesFolder()
    if not ImagesFolder then return end
    for _, sv in ipairs(ImagesFolder:GetDescendants()) do
        if sv:IsA("StringValue") and sv.Value ~= "" then
            local low = string.lower(sv.Name)
            if not isSpriteSheetName(low) then
                local norm = normalizeImgKey(sv.Name)
                ImageExact[sv.Name] = sv.Value
                ImageLower[low] = sv.Value
                if norm ~= "" then
                    ImageNorm[norm] = sv.Value
                end
            end
        end
    end
end
indexImagesFolder()

local function isAssetString(val)
    return type(val) == "string" and (
        string.find(val, "rbxassetid://", 1, true) ~= nil
        or string.find(val, "rbxthumb://", 1, true) ~= nil
        or string.find(val, "http", 1, true) ~= nil
    )
end

local function lookupImagesFolder(name)
    if not name or name == "" then return nil end
    local key = tostring(name)
    if isAssetString(key) then return key end
    if ImageExact[key] then return ImageExact[key] end
    local low = string.lower(key)
    if ImageLower[low] then return ImageLower[low] end
    local norm = normalizeImgKey(key)
    if norm ~= "" and ImageNorm[norm] then return ImageNorm[norm] end
    return nil
end

local function collectTableImageFields(tbl, out)
    if type(tbl) ~= "table" then return end
    local fields = {
        "img", "Img", "icon", "Icon", "image", "Image",
        "asset", "Asset", "thumb", "Thumb", "sprite", "Sprite",
        "imageId", "ImageId", "iconId", "IconId", "imgKey", "key", "id", "t", "k",
    }
    for _, f in ipairs(fields) do
        local v = tbl[f]
        if type(v) == "string" and v ~= "" then
            table.insert(out, v)
        elseif type(v) == "number" and v > 100000 then
            table.insert(out, "rbxassetid://" .. tostring(v))
        end
    end
end

local ImageCache = {}

local function findItemImage(cat, key, rawObj, defObj, displayName)
    local candidates = {}

    -- 1. Try UI / Meta / Equip / Pets / Defs module helpers
    if cat == "gear" then
        if Meta then
            for _, fn in ipairs({ "GearImage", "GearImg", "GearIcon", "Img", "Image", "Icon" }) do
                if type(Meta[fn]) == "function" then
                    push(candidates, try(Meta[fn], rawObj))
                    push(candidates, try(Meta[fn], key))
                end
            end
        end
        if Equip then
            for _, fn in ipairs({ "Img", "Image", "Icon", "GetImage", "GetIcon" }) do
                if type(Equip[fn]) == "function" then
                    push(candidates, try(Equip[fn], rawObj))
                    push(candidates, try(Equip[fn], key))
                end
            end
            for _, tblName in ipairs({ "Defs", "Items", "Types", "Gears", "List" }) do
                if type(Equip[tblName]) == "table" then
                    collectTableImageFields(Equip[tblName][key], candidates)
                    if rawObj and rawObj.t then
                        collectTableImageFields(Equip[tblName][rawObj.t], candidates)
                    end
                end
            end
        end
    elseif cat == "pet" then
        if Pets then
            for _, fn in ipairs({ "Img", "Image", "Icon", "PetImg", "PetImage" }) do
                if type(Pets[fn]) == "function" then
                    push(candidates, try(Pets[fn], key))
                    push(candidates, try(Pets[fn], rawObj))
                end
            end
        end
    elseif cat == "char" then
        if Defs then
            for _, fn in ipairs({ "CharImage", "CharImg", "CharIcon", "Img", "Image", "Icon" }) do
                if type(Defs[fn]) == "function" then
                    push(candidates, try(Defs[fn], key))
                    push(candidates, try(Defs[fn], rawObj))
                end
            end
        end
    elseif cat == "egg" then
        if Pets then
            for _, fn in ipairs({ "EggImg", "EggImage", "StackImg", "Img", "Image", "Icon" }) do
                if type(Pets[fn]) == "function" then
                    push(candidates, try(Pets[fn], key))
                    push(candidates, try(Pets[fn], rawObj))
                end
            end
        end
    end

    -- 2. Collect fields directly from rawObj and defObj
    collectTableImageFields(rawObj, candidates)
    collectTableImageFields(defObj, candidates)

    -- If item/secret references a character or skin in Defs.Chars, collect its image fields too
    if Defs and type(Defs.Chars) == "table" then
        local chRef = Defs.Chars[key] or (rawObj and (Defs.Chars[rawObj.char] or Defs.Chars[rawObj.unit] or Defs.Chars[rawObj.skin]))
        if type(chRef) == "table" then
            collectTableImageFields(chRef, candidates)
        end
    end

    -- 3. Add category-specific naming patterns
    local kStr = tostring(key or "")
    local nStr = tostring(displayName or "")
    local nUnder = string.lower(nStr):gsub("%s+", "_"):gsub("[^%w_]", "")

    if cat == "egg" then
        table.insert(candidates, kStr)
        table.insert(candidates, "i_" .. kStr)
        table.insert(candidates, "pass_" .. kStr)
        table.insert(candidates, "egg_" .. kStr)
        table.insert(candidates, "begg_" .. kStr)
        table.insert(candidates, "crest_" .. kStr)
        table.insert(candidates, "ing_" .. kStr)
        table.insert(candidates, "xmas_" .. kStr)
        table.insert(candidates, "pixelmas_" .. kStr)
        -- Common voucher mappings
        local lowK = string.lower(kStr)
        if string.find(lowK, "vip", 1, true) then table.insert(candidates, "pass_vip") end
        if string.find(lowK, "drop", 1, true) then table.insert(candidates, "pass_drops") end
        if string.find(lowK, "speed3", 1, true) or string.find(lowK, "3x", 1, true) then table.insert(candidates, "pass_speed3") end
        if string.find(lowK, "speed", 1, true) then table.insert(candidates, "pass_speed") end
        if string.find(lowK, "skip", 1, true) then table.insert(candidates, "pass_autoskip") end
        table.insert(candidates, nUnder)
        table.insert(candidates, nStr)
    elseif cat == "gear" then
        table.insert(candidates, kStr)
        table.insert(candidates, "eq_" .. kStr)
        table.insert(candidates, "eq_" .. nUnder)
        table.insert(candidates, nUnder)
        table.insert(candidates, nStr)
    elseif cat == "pet" then
        table.insert(candidates, kStr)
        table.insert(candidates, "pet_" .. kStr)
        table.insert(candidates, "pet_" .. nUnder)
        table.insert(candidates, nUnder)
        table.insert(candidates, nStr)
    elseif cat == "char" then
        table.insert(candidates, kStr)
        table.insert(candidates, kStr .. "_evo")
        table.insert(candidates, nUnder)
        table.insert(candidates, nUnder .. "_evo")
        table.insert(candidates, nStr)
    end

    -- 4. Resolve against ImagesFolder (single clean icon only)
    for _, cand in ipairs(candidates) do
        if type(cand) == "string" and cand ~= "" then
            local found = lookupImagesFolder(cand)
            if found then return found end
        end
    end

    -- 5. Try UI.Img / UI.Image / UI.Icon
    if UI then
        for _, fnName in ipairs({ "Img", "Image", "Icon", "GetImage" }) do
            if type(UI[fnName]) == "function" then
                for _, cand in ipairs(candidates) do
                    if type(cand) == "string" and cand ~= "" then
                        local res = try(UI[fnName], cand)
                        if type(res) == "string" and res ~= "" then
                            local found = lookupImagesFolder(res)
                            if found then return found end
                        end
                    end
                end
            end
        end
    end

    return ""
end

local function resolveItemImage(cat, key, rawObj, defObj, displayName)
    local ck = cat .. ":" .. tostring(key)
    if ImageCache[ck] == nil then
        ImageCache[ck] = findItemImage(cat, key, rawObj, defObj, displayName)
    end
    return ImageCache[ck]
end

-- ============================================================================
-- Inventory & Player Data Builders (Strictly Owned Items Only)
-- ============================================================================
local function getPlayerLevel(plr)
    local ls = plr:FindFirstChild("leaderstats")
    if ls then
        for _, v in ipairs(ls:GetChildren()) do
            local n = string.lower(v.Name)
            if n == "level" or n == "lv" or n == "lvl" then
                return tonumber(v.Value)
            end
        end
    end
    local attrLv = plr:GetAttribute("Level") or plr:GetAttribute("Lv") or plr:GetAttribute("level")
    if attrLv then return tonumber(attrLv) end
    return nil
end

local function buildPlayerList()
    local list = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            table.insert(list, {
                player = plr,
                userId = plr.UserId,
                name = plr.Name,
                displayName = (plr.DisplayName and plr.DisplayName ~= "") and plr.DisplayName or plr.Name,
                level = getPlayerLevel(plr),
            })
        end
    end
    table.sort(list, function(a, b)
        return string.lower(a.displayName) < string.lower(b.displayName)
    end)
    return list
end

-- Grade mapping calibrated directly against in-game YOUR OFFER (96%=S, 91%=S, 80%=A, 77%=A, 72%=A, 65%=B)
local DEFAULT_TIERS = { [0] = "D", [1] = "C", [2] = "B", [3] = "A", [4] = "S", [5] = "S+" }

local function tierFromPercent(pct)
    local p = tonumber(pct)
    if not p then return nil end
    if p > 0 and p <= 1 then
        p = p * 100
    end
    if p >= 90 then return "S" end
    if p >= 70 then return "A" end
    if p >= 50 then return "B" end
    if p >= 25 then return "C" end
    return "D"
end

local function extractGradeString(val)
    if type(val) == "string" and val ~= "" then
        local up = string.upper(val)
        if up == "S+" or up == "S" or up == "A" or up == "B" or up == "C" or up == "D" or up == "F" then
            return up
        end
        local letter = string.match(up, "^([SABCD]%+?)$")
        if letter then return letter end
    elseif type(val) == "table" then
        for _, f in ipairs({ "letter", "grade", "tier", "name", "label" }) do
            local s = extractGradeString(val[f])
            if s then return s end
        end
    end
    return nil
end

local function resolveTierLabel(kind, data, id, rawObj, defObj)
    -- 1. Prefer the game's native Bag/Item grade functions (matches your inventory UI 1:1)
    if kind == "gear" then
        for _, mod in ipairs({ Meta, Equip, UI }) do
            if type(mod) == "table" then
                for _, fnName in ipairs({ "GearGrade", "GearTier", "GearLetter", "Grade", "Tier" }) do
                    if type(mod[fnName]) == "function" then
                        local res = try(mod[fnName], rawObj) or try(mod[fnName], data, id)
                        local s = extractGradeString(res)
                        if s then return s end
                    end
                end
            end
        end
    elseif kind == "pet" then
        for _, mod in ipairs({ Pets, Meta, UI }) do
            if type(mod) == "table" then
                for _, fnName in ipairs({ "PetGrade", "PetTier", "Grade", "Tier" }) do
                    if type(mod[fnName]) == "function" then
                        local res = try(mod[fnName], rawObj, defObj) or try(mod[fnName], data, id)
                        local s = extractGradeString(res)
                        if s then return s end
                    end
                end
            end
        end
    end

    -- 2. Check direct string/letter fields or percentage fields on rawObj
    if type(rawObj) == "table" then
        for _, f in ipairs({ "tier", "grade", "letter", "g", "gr" }) do
            local s = extractGradeString(rawObj[f])
            if s then return s end
        end
        for _, f in ipairs({ "q", "p", "pct", "qual", "quality", "roll", "percent" }) do
            local s = tierFromPercent(rawObj[f])
            if s then return s end
        end
    end

    -- 3. Fallback to ExchangeItems.GradeOf (0=D, 1=C, 2=B, 3=A, 4=S)
    local gradeVal = nil
    if type(Auction) == "table" and Auction.Pick and type(ExchangeItems) == "table" and ExchangeItems.GradeOf then
        local picked = try(Auction.Pick, data, { n = 1, k = kind, id = id })
        if picked then
            local g = try(ExchangeItems.GradeOf, picked)
            if g ~= nil then
                gradeVal = g
            end
        end
    end

    if gradeVal == nil and type(rawObj) == "table" then
        gradeVal = rawObj.g or rawObj.gr or rawObj.grade or rawObj.tier or rawObj.q
        if gradeVal == nil and kind == "pet" then
            gradeVal = rawObj.st
        end
    end

    local directStr = extractGradeString(gradeVal)
    if directStr then return directStr end

    local gNum = tonumber(gradeVal)
    if gNum then
        if DEFAULT_TIERS[gNum] then
            return DEFAULT_TIERS[gNum]
        end
        return tostring(gNum)
    end

    return "D"
end

-- ของที่ล็อก/ติดดาว อาจเก็บเป็นตารางแยกใน data จึงต้องตรวจด้วย
local LockFieldLogged = {}
local function isLockField(name)
    local n = string.lower(tostring(name))
    if n:find("unlock") or n:find("clock") or n:find("block") then return false end
    return (n:find("^lock") or n:find("lock$") or n:find("locks$") or n:find("locked") or n:find("^fav")) and true or false
end

local function listHas(tbl, id)
    for k, v in pairs(tbl) do
        if type(k) == "number" and (v == id) then return true end      -- แบบ { id1, id2 }
    end
    local v = tbl[id]                                                  -- แบบ { [id] = true }
    if type(id) == "number" then return v == true end
    return v ~= nil and v ~= false and v ~= 0
end

local function isLockedId(data, id)
    for field, tbl in pairs(data) do
        if type(tbl) == "table" and isLockField(field) then
            if not LockFieldLogged[field] then
                LockFieldLogged[field] = true
                print("[TradeAPL] พบข้อมูลล็อก: data." .. tostring(field))
            end
            if listHas(tbl, id) then return true end
            for _, sub in pairs(tbl) do                                -- แบบ { gear = {...}, pet = {...} }
                if type(sub) == "table" and listHas(sub, id) then return true end
            end
        end
    end
    return false
end

-- ถามฟังก์ชันของเกมด้วย (เรียกเฉพาะชื่อที่เป็นการอ่านค่า ไม่ใช่การสั่งล็อก)
local function isGameLocked(data, id, v)
    for _, mod in ipairs({ Meta, Equip }) do
        if type(mod) == "table" then
            for _, fn in ipairs({ "IsLocked", "Locked", "GearLocked", "IsGearLocked" }) do
                if type(mod[fn]) == "function" then
                    local ok, res = pcall(mod[fn], data, id)
                    if ok and res == true then return true end
                    ok, res = pcall(mod[fn], v)
                    if ok and res == true then return true end
                end
            end
        end
    end
    return false
end

local function readCategoryItems(cat)
    local list = {}
    local data = UI and UI.Data and try(UI.Data)
    if type(data) ~= "table" then
        return list
    end

    if cat == "egg" and type(Pets) == "table" and type(Pets.Stacks) == "table" and Pets.Eggs then
        local seenKeys = {}
        for _, v in ipairs(Pets.Stacks) do
            if not isLocked(v) and not isLockedId(data, v.key) then
                seenKeys[v.key] = true
                local have = tonumber(Pets.Eggs(data, v.key)) or 0
                if have >= 1 then
                    local nm = tostring(v.name or v.key)
                    table.insert(list, {
                        cat = "egg",
                        raw = v,
                        key = v.key,
                        name = nm,
                        sub = "ไอเท็ม / Secret",
                        have = have,
                        image = resolveItemImage("egg", v.key, v, nil, nm),
                        stackable = true,
                    })
                end
            end
        end
        if type(Pets.Stack) == "table" then
            for sKey, v in pairs(Pets.Stack) do
                if not seenKeys[sKey] and type(v) == "table" and not isLocked(v) and not isLockedId(data, sKey) then
                    local have = tonumber(Pets.Eggs(data, sKey)) or 0
                    if have >= 1 then
                        local nm = tostring(v.name or sKey)
                        table.insert(list, {
                            cat = "egg",
                            raw = v,
                            key = sKey,
                            name = nm,
                            sub = "ไอเท็ม / Secret",
                            have = have,
                            image = resolveItemImage("egg", sKey, v, nil, nm),
                            stackable = true,
                        })
                    end
                end
            end
        end

    elseif cat == "gear" and type(data.gear) == "table" then
        local groups = {}
        for id, v in pairs(data.gear) do
            if type(v) == "table" then
                local equipped = Meta and Meta.Wearer and try(Meta.Wearer, data, id)
                local smithing = data.smithPending and data.smithPending.id == id
                local tradeable = (tonumber(v.r) or 1) >= 4
                if Meta and type(Meta.GearTradeable) == "function" then
                    local ok, res = pcall(Meta.GearTradeable, v)
                    if ok then
                        if STRICT_GEAR_CHECK then
                            tradeable = res and true or false
                        else
                            tradeable = res or tradeable
                        end
                    end
                end
                if not equipped and not smithing and not isLocked(v) and not isLockedId(data, id) and not isGameLocked(data, id, v) and tradeable then
                    local nm = (Meta and Meta.GearName and try(Meta.GearName, v))
                        or (Equip and Equip.Name and try(Equip.Name, v))
                        or tostring(v.t or id)
                    local rInfo = Meta and Meta.GearRarities and Meta.GearRarities[v.r]
                    local rName = rInfo and rInfo.name or ("R" .. tostring(v.r or 1))
                    local tierStr = resolveTierLabel("gear", data, id, v)
                    -- Group strictly by Template + Class (Rarity) + Tier (ignoring +level)
                    local gKey = "gearGrp:" .. tostring(v.t or nm) .. ":" .. tostring(v.r or 0) .. ":" .. tostring(tierStr)
                    local grp = groups[gKey]
                    if not grp then
                        grp = {
                            cat = "gear",
                            key = gKey,
                            name = tostring(nm),
                            sub = tostring(rName) .. " • Tier " .. tostring(tierStr),
                            ids = {},
                            have = 0,
                            image = resolveItemImage("gear", v.t or id, v, nil, nm),
                            stackable = false,
                        }
                        groups[gKey] = grp
                    end
                    table.insert(grp.ids, id)
                    grp.have = grp.have + 1
                end
            end
        end
        for _, grp in pairs(groups) do
            if grp.have >= 1 then
                table.sort(grp.ids)
                table.insert(list, grp)
            end
        end

    elseif cat == "pet" and type(data.petBag) == "table" and type(Pets) == "table" and Pets.Def then
        local groups = {}
        for id, v in pairs(data.petBag) do
            if type(v) == "table" and id ~= data.petId and not isLocked(v) and not isLockedId(data, id) then
                local def = try(Pets.Def, v.k)
                if def then
                    local nm = tostring(def.name or v.k)
                    local tierStr = resolveTierLabel("pet", data, id, v, def)
                    local rName = def.rarityName or def.rarity or (def.r and Meta and Meta.GearRarities and Meta.GearRarities[def.r] and Meta.GearRarities[def.r].name) or nil
                    -- Group strictly by Pet + Shiny + Tier (ignoring +level)
                    local pKey = "petGrp:" .. tostring(v.k) .. ":" .. tostring(tierStr) .. ":" .. (v.sh and "1" or "0")
                    local grp = groups[pKey]
                    if not grp then
                        local subParts = {}
                        if v.sh then table.insert(subParts, "Shiny") end
                        if rName then table.insert(subParts, tostring(rName)) end
                        table.insert(subParts, "Tier " .. tostring(tierStr))
                        grp = {
                            cat = "pet",
                            key = pKey,
                            name = nm,
                            sub = table.concat(subParts, " • "),
                            ids = {},
                            have = 0,
                            image = resolveItemImage("pet", v.k, v, def, nm),
                            stackable = false,
                        }
                        groups[pKey] = grp
                    end
                    table.insert(grp.ids, id)
                    grp.have = grp.have + 1
                end
            end
        end
        for _, grp in pairs(groups) do
            if grp.have >= 1 then
                table.sort(grp.ids)
                table.insert(list, grp)
            end
        end

    elseif cat == "char" and type(data.owned) == "table" and type(Defs) == "table" and Defs.CharTradeable then
        for id, count in pairs(data.owned) do
            local n = tonumber(count) or 0
            if n >= 1 and not isLockedId(data, id) and try(Defs.CharTradeable, id) then
                local ch = Defs.Chars and Defs.Chars[id]
                local nm = tostring((ch and ch.name) or id)
                table.insert(list, {
                    cat = "char",
                    key = id,
                    name = nm,
                    sub = (ch and ch.rarityName) or "ดาวตัวละคร",
                    have = n,
                    image = resolveItemImage("char", id, nil, ch, nm),
                    stackable = false,
                })
            end
        end
    end

    table.sort(list, function(a, b)
        if a.name == b.name then
            return a.sub < b.sub
        end
        return a.name < b.name
    end)
    return list
end

local function buildCategoryItems(cat)
    local ok, list = pcall(readCategoryItems, cat)
    elevate()
    if not ok then
        warn("[TradeAPL] อ่านกระเป๋าหมวด " .. cat .. " ไม่สำเร็จ: " .. tostring(list))
        return {}
    end
    return list
end

-- แยกเป็นฟังก์ชัน เพราะ Luau จำกัดตัวแปร local 200 ตัวต่อฟังก์ชัน
local function runApp()

-- ============================================================================
-- Item Tab: หมวดย่อย (ตัวละคร / Gamepass / อื่นๆ)
-- ============================================================================
local function hasCharRef(key, raw)
    if type(Defs) ~= "table" or type(Defs.Chars) ~= "table" then return false end
    if Defs.Chars[key] then return true end
    if type(raw) == "table" then
        for _, f in ipairs({ "char", "unit", "skin" }) do
            if raw[f] ~= nil and Defs.Chars[raw[f]] then return true end
        end
    end
    return false
end

-- คืน "charm" / "char" / "pass" หรือ nil (ไม่แสดง)
local function classifyStack(item)
    local forced = FORCE_GROUP[tostring(item.key)]
    if forced then
        if forced == "hide" then return nil end
        return forced
    end
    local text = string.lower(tostring(item.key) .. " " .. tostring(item.name))
    if string.find(text, "charm", 1, true) then return "charm" end
    if hasCharRef(item.key, item.raw) then return "char" end
    for _, word in ipairs(GAMEPASS_WORDS) do
        if string.find(text, word, 1, true) then return "pass" end
    end
    return nil
end

local function charIdOf(key, raw)
    if type(Defs) ~= "table" or type(Defs.Chars) ~= "table" then return nil end
    if Defs.Chars[key] then return key end
    if type(raw) == "table" then
        for _, f in ipairs({ "char", "unit", "skin" }) do
            if raw[f] ~= nil and Defs.Chars[raw[f]] then return raw[f] end
        end
    end
    return nil
end

local function isListedChar(name)
    return TRADEABLE_CHARS[(string.upper(tostring(name)):gsub("[^%w]", ""))] == true
end

local function isTradeableStack(item)
    local raw = item.raw
    if type(raw) == "table" and (raw.bound or raw.noTrade or raw.notrade or raw.untradeable
        or raw.tradeable == false or raw.trade == false) then
        return false
    end
    return true
end

-- ถ้าไม่มีรูปของตัวเอง ให้ลองรูปของตัวละครที่เกี่ยวข้อง
local function fallbackImage(item)
    local id = charIdOf(item.key, item.raw)
    local base = string.lower(item.name):gsub("%s*charm.*$", "")
    local under = base:gsub("%s+", "_")
    for _, name in ipairs({ "charm_" .. tostring(item.key), id or "", under, base }) do
        local found = lookupImagesFolder(name)
        if found then return found end
    end
    return ""
end

local HiddenItems = {}   -- ของที่เซิร์ฟเวอร์ไม่รับ ซ่อนจนกว่าจะกดอัปเดต
local LoggedSkip = {}
local GROUP_LABEL = { char = "ตัวละคร", pass = "Gamepass", charm = "Charm" }

-- แท็บ Item = ตัวละคร / Gamepass / Charm ที่เทรดได้เท่านั้น
local function buildTabItems(tab)
    if tab ~= "egg" then
        return buildCategoryItems(tab)
    end
    local list = {}
    local function keep(item)
        if HiddenItems[item.cat .. ":" .. tostring(item.key)] then return end
        if item.image == "" then item.image = fallbackImage(item) end
        table.insert(list, item)
    end
    for _, item in ipairs(buildCategoryItems("egg")) do
        item.group = classifyStack(item)
        if isListedChar(item.name) then item.group = "char" end
        local allowed = item.group and (item.group ~= "char" or isListedChar(item.name))
        if allowed and isTradeableStack(item) then
            item.sub = GROUP_LABEL[item.group] or item.sub
            keep(item)
        elseif not LoggedSkip[item.key] then
            LoggedSkip[item.key] = true
            print("[TradeAPL] ไม่แสดง: " .. item.name .. " (key = " .. tostring(item.key) .. ")")
        end
    end
    for _, item in ipairs(buildCategoryItems("char")) do
        item.group = "char"
        if isListedChar(item.name) then keep(item) end
    end
    return list
end

-- ลายเซ็นของกระเป๋า: เปลี่ยนเมื่อของเพิ่ม/ลด/สวมใส่/ล็อก
local function computeInventorySignature()
    local parts = {}
    for _, cat in ipairs({ "gear", "pet", "egg", "char" }) do
        for _, item in ipairs(buildCategoryItems(cat)) do
            local ids = {}
            for _, id in ipairs(item.ids or {}) do table.insert(ids, tostring(id)) end
            table.insert(parts, cat .. tostring(item.key) .. "=" .. item.have .. "[" .. table.concat(ids, ",") .. "]")
        end
    end
    table.sort(parts)
    return table.concat(parts, ";")
end

-- ============================================================================
-- Theme & UI Helpers (Pink)
-- ============================================================================
local C = {
    bg       = Color3.fromRGB(240, 204, 219),
    panel    = Color3.fromRGB(246, 217, 229),
    soft     = Color3.fromRGB(238, 194, 214),
    softer   = Color3.fromRGB(249, 227, 236),
    line     = Color3.fromRGB(224, 164, 192),
    pink     = Color3.fromRGB(227, 153, 188),  -- ปุ่มที่ถูกเลือก
    pinkDeep = Color3.fromRGB(143, 56, 98),    -- ตัวอักษรเน้น
    lilac    = Color3.fromRGB(207, 186, 232),
    text     = Color3.fromRGB(98, 45, 74),
    sub      = Color3.fromRGB(140, 80, 110),
    white    = Color3.fromRGB(255, 240, 246),  -- ชมพูเกือบขาว ใช้กับไอคอน
    danger   = Color3.fromRGB(170, 40, 78),
    success  = Color3.fromRGB(42, 110, 90),
    warn     = Color3.fromRGB(150, 85, 40),
}

local function create(className, props, parent)
    elevate()
    local inst = Instance.new(className)
    for k, v in pairs(props or {}) do inst[k] = v end
    if parent then inst.Parent = parent end
    return inst
end

local function corner(parent, r)
    return create("UICorner", { CornerRadius = UDim.new(0, r or 12) }, parent)
end

local function stroke(parent, color, thickness, transparency)
    return create("UIStroke", {
        Color = color or C.line,
        Thickness = thickness or 1.5,
        Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, parent)
end

local function gradient(parent, c1, c2, rot)
    return create("UIGradient", { Color = ColorSequence.new(c1, c2), Rotation = rot or 0 }, parent)
end

local function padding(parent, n)
    local u = UDim.new(0, n)
    return create("UIPadding", { PaddingTop = u, PaddingBottom = u, PaddingLeft = u, PaddingRight = u }, parent)
end

local function label(parent, props)
    local base = {
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = 14,
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }
    for k, v in pairs(props) do base[k] = v end
    return create("TextLabel", base, parent)
end

local function button(parent, props, radius)
    local base = {
        BackgroundColor3 = C.soft,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamMedium,
        TextSize = 14,
        TextColor3 = C.pinkDeep,
        AutoButtonColor = true,
    }
    for k, v in pairs(props) do base[k] = v end
    local b = create("TextButton", base, parent)
    corner(b, radius or 12)
    return b
end

local function scroller(parent, props)
    local base = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 5,
        ScrollBarImageColor3 = C.pink,
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        CanvasSize = UDim2.new(0, 0, 0, 0),
    }
    for k, v in pairs(props) do base[k] = v end
    return create("ScrollingFrame", base, parent)
end

local SINGLE_IMAGE_WORDS = { "EGG", "VOUCHER", "KEY", "TOKEN", "TICKET", "PASS" }
local SheetSizes = {}   -- image id -> ขนาดรูปที่โหลดแล้ว

local function gridFor(item, size)
    local name = string.upper(item.name or "")
    if item.group == "charm" or item.group == "pass" or string.find(name, "CHARM", 1, true) then return 1 end
    local isChar = item.cat == "char" or item.group == "char"
    if not isChar then
        if item.cat ~= "egg" then return 1 end
        for _, w in ipairs(SINGLE_IMAGE_WORDS) do
            if string.find(name, w, 1, true) then return 1 end
        end
    end
    if size.X < (isChar and 240 or 384) or size.Y < (isChar and 240 or 384) then return 1 end
    if size.X % 7 == 0 and size.X % 6 ~= 0 then return 7 end
    return 6
end

-- ค่าที่ผู้ใช้กดแก้เอง (บันทึกลงไฟล์ ถ้า executor รองรับ)
local GRID_FILE = "apl_trade_sheetgrid.json"
local HttpService = game:GetService("HttpService")
local UserGrid = {}
pcall(function()
    if isfile(GRID_FILE) then UserGrid = HttpService:JSONDecode(readfile(GRID_FILE)) end
end)
local AppliedGrid = {}  -- ชื่อ -> ตารางที่ใช้แสดงอยู่
local Detected = {}     -- image id -> ตารางจากการอ่านพิกเซล (false = อ่านไม่ได้)
local Detecting = false

local function nextGrid(item)
    local name = string.upper(item.name or "")
    local cur = AppliedGrid[name] or 1
    UserGrid[name] = (cur == 1 and 6) or (cur == 6 and 7) or 1
    pcall(function() writefile(GRID_FILE, HttpService:JSONEncode(UserGrid)) end)
end

-- หาตารางจากช่องว่างโปร่งใสระหว่างเฟรม (รูปเดี่ยวจะมีตัวละครทับเส้นกลางรูป)
local function readGrid(uri)
    local ok, result = pcall(function()
        local editable = game:GetService("AssetService"):CreateEditableImageAsync(Content.fromUri(uri))
        local w, h = editable.Size.X, editable.Size.Y
        local pixels = editable:ReadPixelsBuffer(Vector2.zero, editable.Size)
        editable:Destroy()
        local function solid(x, y)
            return buffer.readu8(pixels, (y * w + x) * 4 + 3) > 20
        end
        for _, n in ipairs({ 7, 6, 5, 4 }) do
            local clear = true
            for k = 1, n - 1 do
                local x, y = math.floor(k * w / n), math.floor(k * h / n)
                local inColumn, inRow = 0, 0
                for i = 0, h - 1 do
                    if solid(x, i) then inColumn = inColumn + 1 end
                end
                for i = 0, w - 1 do
                    if solid(i, y) then inRow = inRow + 1 end
                end
                if inColumn > h * 0.04 or inRow > w * 0.04 then
                    clear = false
                    break
                end
            end
            if clear then return n end
        end
        return 1
    end)
    if ok then return result end
    if Detected.warned == nil then
        Detected.warned = true
        warn("[TradeAPL] อ่านพิกเซลรูปไม่ได้ ใช้การเดาจากขนาดแทน: " .. tostring(result))
    end
    return false
end

-- รอจนรูปโหลดเสร็จจริง (สัญญาณ IsLoaded อาจไม่ยิง จึงเช็กซ้ำเอง)
local function showSingleFrame(img, item)
    local name = string.upper(item.name or "")
    task.spawn(function()
        local waited = 0
        while img.Parent do
            waited = waited + 1
            if waited == 40 and not img.IsLoaded then
                warn("[TradeAPL] รูปไม่โหลด: " .. item.name .. " = " .. item.image)
            end
            local size = SheetSizes[item.image]
            if not size and img.IsLoaded and img.ContentImageSize.X > 0 then
                size = img.ContentImageSize
                SheetSizes[item.image] = size
            end
            if size then
                local n = UserGrid[name] or SHEET_GRID[name]
                if not n then
                    while Detecting do task.wait(0.05) end
                    if Detected[item.image] == nil then
                        Detecting = true
                        Detected[item.image] = readGrid(item.image)
                        Detecting = false
                    end
                    n = Detected[item.image] or gridFor(item, size)
                end
                AppliedGrid[name] = n
                if n > 1 then
                    img.ImageRectOffset = Vector2.new(0, 0)
                    img.ImageRectSize = Vector2.new(math.floor(size.X / n), math.floor(size.Y / n))
                end
                return
            end
            task.wait(0.2)
        end
    end)
end

local function thumbnail(parent, item, textSize)
    if item.image ~= "" then
        local img = create("ImageLabel", {
            Size = UDim2.new(1, -8, 1, -8),
            Position = UDim2.fromOffset(4, 4),
            BackgroundTransparency = 1,
            Image = item.image,
            ScaleType = Enum.ScaleType.Fit,
        }, parent)
        showSingleFrame(img, item)
    else
        label(parent, {
            Size = UDim2.new(1, 0, 1, 0),
            Text = "🎀",
            TextSize = textSize,
            TextXAlignment = Enum.TextXAlignment.Center,
        })
    end
end

-- ไอคอนวาดด้วย Frame ไม่ต้องพึ่งฟอนต์ (kind = "close" / "minus" / "plus")
local function drawIcon(btn, kind, color, length)
    for _, ch in ipairs(btn:GetChildren()) do
        if ch.Name == "IconBar" then ch:Destroy() end
    end
    local angles = { close = { 45, -45 }, minus = { 0 }, plus = { 0, 90 } }
    for _, angle in ipairs(angles[kind]) do
        local bar = create("Frame", {
            Name = "IconBar",
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.fromOffset(length, 4),
            Rotation = angle,
            BackgroundColor3 = color,
            BorderSizePixel = 0,
        }, btn)
        corner(bar, 2)
    end
end

-- ============================================================================
-- State
-- ============================================================================
local Alive = true
local Connections = {}
local ActiveCategory = "gear"
local ActiveGroup = "all"
local SearchQuery = ""
local SelectedCustomer = nil
local RightMode = "players"
local Cart = {}
local CartLookup = {}
local BadItems = {}          -- mapKey -> เหตุผลที่เซิร์ฟเวอร์ไม่รับ
local LastInvSig = ""

local IsTrading = false
local RunId = 0
local ActiveTrade = nil
local TradeSession = 0
local ScriptSession = -1     -- session ที่สคริปต์เป็นคนใส่ของ
local TradeEnd = nil         -- "done" / "closed" / "failed" ของรอบล่าสุด
local LastDoneAt = 0
local RunSent, RunPlanned, RunRounds = 0, 0, 0
local Delivered = {}         -- ประวัติของที่ส่งสำเร็จ
local DeliveredTotal = 0
local NameOf = {}            -- "cat:key/id" -> ชื่อ
local LastResult, LastResultColor = nil, nil

local function track(conn)
    if conn then table.insert(Connections, conn) end
    return conn
end

-- ============================================================================
-- Window
-- ============================================================================
local WIN_W, WIN_H, BAR_H = 940, 590, 58

local guiParent = nil
pcall(function()
    if type(gethui) == "function" then guiParent = gethui() end
end)
guiParent = guiParent or CoreGui

for _, old in ipairs(guiParent:GetChildren()) do
    if old.Name == "NONGMIN_TRADE_APL" then old:Destroy() end
end

local ScreenGui = create("ScreenGui", {
    Name = "NONGMIN_TRADE_APL",
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, guiParent)

-- ย่อขนาดอัตโนมัติให้พอดีจอเล็ก / มือถือ
local scale = 1
pcall(function()
    local vp = workspace.CurrentCamera.ViewportSize
    scale = math.min(1, (vp.X - 20) / WIN_W, (vp.Y - 20) / WIN_H)
end)

local Main = create("Frame", {
    AnchorPoint = Vector2.new(0.5, 0),
    Size = UDim2.fromOffset(WIN_W, WIN_H),
    Position = UDim2.new(0.5, 0, 0.5, -WIN_H * scale / 2),
    BackgroundColor3 = C.bg,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, ScreenGui)
create("UIScale", { Scale = scale }, Main)
corner(Main, 26)
stroke(Main, C.pink, 2.5)

local TopBar = create("Frame", {
    Size = UDim2.new(1, 0, 0, BAR_H),
    BackgroundColor3 = Color3.new(1, 1, 1),
    BorderSizePixel = 0,
    Active = true,
}, Main)
corner(TopBar, 24)
gradient(TopBar, Color3.fromRGB(240, 180, 207), Color3.fromRGB(213, 190, 234), 0)

local Logo = label(TopBar, {
    Size = UDim2.fromOffset(40, 40),
    Position = UDim2.new(0, 14, 0.5, -20),
    BackgroundTransparency = 0,
    BackgroundColor3 = C.white,
    Text = "🌸",
    TextSize = 22,
    TextXAlignment = Enum.TextXAlignment.Center,
})
corner(Logo, 20)

label(TopBar, {
    Size = UDim2.fromOffset(280, 24),
    Position = UDim2.fromOffset(64, 9),
    Text = "NONGMIN TRADE",
    Font = Enum.Font.FredokaOne,
    TextSize = 23,
    TextColor3 = C.text,
})
local SubHeader = label(TopBar, {
    Size = UDim2.fromOffset(280, 16),
    Position = UDim2.fromOffset(64, 34),
    Text = "ส่งของให้ลูกค้าอัตโนมัติ",
    TextSize = 13,
    TextColor3 = C.text,
})

local function windowButton(x, color, kind)
    local b = button(TopBar, {
        Size = UDim2.fromOffset(34, 34),
        Position = UDim2.new(1, x, 0.5, -17),
        BackgroundColor3 = color,
        Text = "",
    }, 17)
    stroke(b, C.white, 2.5)
    drawIcon(b, kind, C.white, 15)
    return b
end
local MinBtn = windowButton(-88, Color3.fromRGB(190, 170, 232), "minus")
local CloseBtn = windowButton(-46, Color3.fromRGB(236, 146, 180), "close")

do
    local dragging, dragStart, startPos = false, nil, nil
    local function isPress(input)
        return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
    end
    track(TopBar.InputBegan:Connect(function(input)
        if isPress(input) then
            dragging, dragStart, startPos = true, input.Position, Main.Position
        end
    end))
    track(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - dragStart
            Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
    track(UserInputService.InputEnded:Connect(function(input)
        if isPress(input) then dragging = false end
    end))
end

local Body = create("Frame", {
    Size = UDim2.fromOffset(WIN_W - 24, WIN_H - BAR_H - 20),
    Position = UDim2.fromOffset(12, BAR_H + 8),
    BackgroundTransparency = 1,
}, Main)

local Minimized = false
track(MinBtn.MouseButton1Click:Connect(function()
    Minimized = not Minimized
    drawIcon(MinBtn, Minimized and "plus" or "minus", C.white, 15)
    Body.Visible = not Minimized
    SubHeader.Visible = not Minimized
    TweenService:Create(Main, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
        Size = Minimized and UDim2.fromOffset(380, BAR_H) or UDim2.fromOffset(WIN_W, WIN_H),
    }):Play()
end))

-- ============================================================================
-- Left Panel
-- ============================================================================
local Left = create("Frame", {
    Size = UDim2.new(0, 560, 1, 0),
    BackgroundColor3 = C.panel,
    BorderSizePixel = 0,
}, Body)
corner(Left, 20)
stroke(Left)

local TabBar = create("Frame", {
    Size = UDim2.new(1, -20, 0, 42),
    Position = UDim2.fromOffset(10, 10),
    BackgroundColor3 = C.soft,
    BorderSizePixel = 0,
}, Left)
corner(TabBar, 21)
padding(TabBar, 4)
create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, TabBar)

local SearchBox = create("TextBox", {
    Size = UDim2.new(1, -124, 0, 36),
    Position = UDim2.fromOffset(10, 60),
    BackgroundColor3 = C.softer,
    PlaceholderText = "ค้นหาชื่อไอเท็ม...",
    PlaceholderColor3 = C.sub,
    Text = "",
    Font = Enum.Font.Gotham,
    TextSize = 15,
    TextColor3 = C.text,
    TextXAlignment = Enum.TextXAlignment.Left,
    ClearTextOnFocus = false,
}, Left)
corner(SearchBox, 18)
stroke(SearchBox)
create("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, SearchBox)

local RefreshInvBtn = button(Left, {
    Size = UDim2.fromOffset(100, 36),
    Position = UDim2.new(1, -110, 0, 60),
    Text = "อัปเดต",
}, 18)

local ChipBar = create("Frame", {
    Size = UDim2.new(1, -20, 0, 30),
    Position = UDim2.fromOffset(10, 104),
    BackgroundTransparency = 1,
    Visible = false,
}, Left)
create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, ChipBar)

local ItemScroll = scroller(Left, {
    Size = UDim2.new(1, -20, 1, -114),
    Position = UDim2.fromOffset(10, 104),
})
create("UIGridLayout", {
    CellSize = UDim2.new(0.25, -8, 0, 170),
    CellPadding = UDim2.fromOffset(8, 8),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, ItemScroll)
padding(ItemScroll, 3)

-- ============================================================================
-- Right Panel
-- ============================================================================
local Right = create("Frame", {
    Size = UDim2.new(1, -570, 1, 0),
    Position = UDim2.fromOffset(570, 0),
    BackgroundColor3 = C.panel,
    BorderSizePixel = 0,
}, Body)
corner(Right, 20)
stroke(Right)

label(Right, { Size = UDim2.new(1, -24, 0, 18), Position = UDim2.fromOffset(14, 8), Text = "💌 ลูกค้าเป้าหมาย", TextColor3 = C.sub })

local CustomerBtn = button(Right, {
    Size = UDim2.new(1, -90, 0, 36),
    Position = UDim2.fromOffset(10, 30),
    BackgroundColor3 = C.softer,
    Text = "เลือกลูกค้า...",
    TextColor3 = C.text,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, 18)
stroke(CustomerBtn, C.pink)
local RefreshPlayersBtn = button(Right, { Size = UDim2.fromOffset(64, 36), Position = UDim2.new(1, -74, 0, 30), Text = "โหลด" }, 18)

local ModeBar = create("Frame", { Size = UDim2.new(1, -20, 0, 34), Position = UDim2.fromOffset(10, 74), BackgroundColor3 = C.soft, BorderSizePixel = 0 }, Right)
corner(ModeBar, 17)
padding(ModeBar, 3)
local ModePlayersBtn = button(ModeBar, { Size = UDim2.new(1 / 3, -3, 1, 0), Text = "รายชื่อ", TextSize = 13 }, 14)
local ModeCartBtn = button(ModeBar, { Size = UDim2.new(1 / 3, -3, 1, 0), Position = UDim2.new(1 / 3, 1, 0, 0), Text = "ตะกร้า (0)", TextSize = 13 }, 14)
local ModeSentBtn = button(ModeBar, { Size = UDim2.new(1 / 3, -3, 1, 0), Position = UDim2.new(2 / 3, 3, 0, 0), Text = "ส่งแล้ว (0)", TextSize = 13 }, 14)

local function listScroll()
    local s = scroller(Right, {
        Size = UDim2.new(1, -20, 1, -256),
        Position = UDim2.fromOffset(10, 114),
        BackgroundTransparency = 0,
        BackgroundColor3 = C.softer,
    })
    corner(s, 14)
    create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, s)
    padding(s, 8)
    return s
end
local PlayerScroll = listScroll()
local CartScroll = listScroll()
local SentScroll = listScroll()

local SummaryLabel = label(Right, {
    Size = UDim2.new(1, -24, 0, 18),
    Position = UDim2.new(0, 12, 1, -136),
    Font = Enum.Font.GothamMedium,
    TextSize = 12,
    TextColor3 = C.pinkDeep,
    Text = "",
})
local StatusLabel = label(Right, {
    Size = UDim2.new(1, -24, 0, 56),
    Position = UDim2.new(0, 12, 1, -114),
    TextSize = 13,
    TextWrapped = true,
    TextYAlignment = Enum.TextYAlignment.Top,
    Text = "",
})

local SendBtn = button(Right, {
    Size = UDim2.new(0.62, -12, 0, 44),
    Position = UDim2.new(0, 10, 1, -54),
    BackgroundColor3 = C.pink,
    Text = "💗 ส่งเทรด",
    Font = Enum.Font.GothamMedium,
    TextSize = 15,
    TextColor3 = C.text,
}, 22)
local ClearBtn = button(Right, { Size = UDim2.new(0.38, -10, 0, 44), Position = UDim2.new(0.62, 2, 1, -54), Text = "ล้างตะกร้า" }, 22)

-- ============================================================================
-- Render & Cart Logic
-- ============================================================================
local refreshItemGrid, refreshCartUI, refreshPlayerList

local function mapKeyOf(item)
    return item.cat .. ":" .. tostring(item.key)
end

local function setStatus(msg, color)
    elevate()
    StatusLabel.Text = tostring(msg)
    StatusLabel.TextColor3 = color or C.sub
end

local function setRightMode(mode)
    elevate()
    RightMode = mode
    for _, t in ipairs({
        { "players", PlayerScroll, ModePlayersBtn },
        { "cart", CartScroll, ModeCartBtn },
        { "sent", SentScroll, ModeSentBtn },
    }) do
        local on = (t[1] == mode)
        t[2].Visible = on
        t[3].BackgroundColor3 = on and C.pink or C.soft
        t[3].TextColor3 = on and C.text or C.pinkDeep
    end
end

local function updateSummary()
    elevate()
    local qty, slots = 0, 0
    for _, item in ipairs(Cart) do
        qty = qty + item.qty
        slots = slots + (item.stackable and 1 or item.qty)
    end
    SummaryLabel.Text = string.format("%d รายการ • %d ชิ้น • ~%d รอบ (รอบละ 8 ช่อง)", #Cart, qty, math.ceil(slots / 8))
    ModeCartBtn.Text = string.format("ตะกร้า (%d)", #Cart)

    if IsTrading then return end
    if LastResult and #Cart == 0 then
        setStatus(LastResult, LastResultColor)
        return
    end
    if not SelectedCustomer then
        setStatus("ยังไม่ได้เลือกลูกค้า", C.danger)
    elseif not Players:GetPlayerByUserId(SelectedCustomer.userId) then
        setStatus("ลูกค้าออกจากเซิร์ฟเวอร์แล้ว กรุณาเลือกใหม่", C.danger)
    elseif #Cart == 0 then
        setStatus("พร้อมส่งให้ " .. SelectedCustomer.displayName .. " (กดการ์ดเพื่อเพิ่มของ)")
    else
        setStatus("พร้อมส่ง " .. qty .. " ชิ้น ให้ " .. SelectedCustomer.displayName, C.success)
    end
end

local function removeFromCart(entry)
    CartLookup[mapKeyOf(entry)] = nil
    for i, v in ipairs(Cart) do
        if v == entry then
            table.remove(Cart, i)
            break
        end
    end
end

local function refreshAll()
    refreshCartUI()
    refreshItemGrid()
    updateSummary()
end

local function syncCart()
    local byCat = {}
    for i = #Cart, 1, -1 do
        local c = Cart[i]
        if not byCat[c.cat] then
            local map = {}
            for _, owned in ipairs(buildCategoryItems(c.cat)) do map[owned.key] = owned end
            byCat[c.cat] = map
        end
        local live = byCat[c.cat][c.key]
        if not live or live.have <= 0 then
            removeFromCart(c)
        else
            c.have, c.ids = live.have, live.ids
            c.qty = math.min(c.qty, live.have)
            if c.image == "" then c.image = live.image end
        end
    end
end

local function addToCart(item, delta)
    local key = mapKeyOf(item)
    LastResult = nil
    local entry = CartLookup[key]
    BadItems[key] = nil
    if entry then
        entry.have, entry.ids = item.have, item.ids
        local nextQty = math.clamp(entry.qty + delta, 0, item.have)
        if nextQty <= 0 then
            removeFromCart(entry)
        else
            entry.qty = nextQty
        end
    elseif delta > 0 then
        entry = {
            cat = item.cat, key = item.key, name = item.name, sub = item.sub,
            image = item.image, have = item.have, ids = item.ids, group = item.group,
            qty = math.min(delta, item.have), stackable = item.stackable,
        }
        CartLookup[key] = entry
        table.insert(Cart, entry)
    end
    refreshAll()
end

local function clearChildren(frame)
    elevate()
    for _, ch in ipairs(frame:GetChildren()) do
        if ch:IsA("GuiObject") then ch:Destroy() end
    end
end

local function emptyNote(parent, text)
    local box = create("Frame", { Size = UDim2.new(1, 0, 0, 80), BackgroundTransparency = 1 }, parent)
    label(box, {
        Size = UDim2.new(1, 0, 1, 0),
        Text = text,
        TextColor3 = C.sub,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Center,
    })
end

refreshCartUI = function()
    clearChildren(CartScroll)
    if #Cart == 0 then
        emptyNote(CartScroll, "🧺 ตะกร้าว่างอยู่\nกดการ์ดด้านซ้ายเพื่อเพิ่มของ")
        return
    end

    for idx, item in ipairs(Cart) do
        local bad = BadItems[mapKeyOf(item)]
        local row = create("Frame", { Size = UDim2.new(1, -4, 0, 86), BackgroundColor3 = C.panel, LayoutOrder = idx }, CartScroll)
        corner(row, 14)
        stroke(row, bad and C.danger or C.line)

        local thumb = create("Frame", { Size = UDim2.fromOffset(40, 40), Position = UDim2.fromOffset(8, 6), BackgroundColor3 = C.soft }, row)
        corner(thumb, 12)
        thumbnail(thumb, item, 18)

        label(row, { Size = UDim2.new(1, -90, 0, 20), Position = UDim2.fromOffset(56, 6), Text = item.name, Font = Enum.Font.GothamMedium })
        label(row, {
            Size = UDim2.new(1, -64, 0, 18),
            Position = UDim2.fromOffset(56, 30),
            Text = bad and ("! " .. bad) or (item.sub .. "  x " .. item.have),
            TextSize = 12,
            TextColor3 = bad and C.danger or C.sub,
        })

        local del = button(row, { Size = UDim2.fromOffset(24, 24), Position = UDim2.new(1, -30, 0, 6), Text = "" }, 12)
        drawIcon(del, "close", C.pinkDeep, 11)
        local minus = button(row, { Size = UDim2.fromOffset(30, 22), Position = UDim2.new(0, 56, 1, -28), Text = "-", TextSize = 16 }, 11)
        local qtyBox = create("TextBox", {
            Size = UDim2.fromOffset(46, 22),
            Position = UDim2.new(0, 90, 1, -28),
            BackgroundColor3 = C.softer,
            Text = tostring(item.qty),
            Font = Enum.Font.GothamMedium,
            TextSize = 14,
            TextColor3 = C.pinkDeep,
        }, row)
        corner(qtyBox, 11)
        local plus = button(row, { Size = UDim2.fromOffset(30, 22), Position = UDim2.new(0, 140, 1, -28), Text = "+", TextSize = 14 }, 11)
        local maxBtn = button(row, { Size = UDim2.fromOffset(52, 22), Position = UDim2.new(0, 174, 1, -28), Text = "ทั้งหมด", TextSize = 12 }, 11)

        minus.MouseButton1Click:Connect(function() addToCart(item, -1) end)
        plus.MouseButton1Click:Connect(function() addToCart(item, 1) end)
        maxBtn.MouseButton1Click:Connect(function() addToCart(item, item.have - item.qty) end)
        del.MouseButton1Click:Connect(function() addToCart(item, -item.qty) end)
        qtyBox.FocusLost:Connect(function()
            local n = math.clamp(math.floor(tonumber(qtyBox.Text) or item.qty), 1, item.have)
            addToCart(item, n - item.qty)
        end)
    end
end

local CHIPS = {
    { id = "all",   label = "✨ ทั้งหมด" },
    { id = "char",  label = "👧 ตัวละคร" },
    { id = "pass",  label = "🎟 Gamepass" },
    { id = "charm", label = "💎 Charm" },
}
local ChipButtons = {}

refreshItemGrid = function()
    clearChildren(ItemScroll)
    local items = buildTabItems(ActiveCategory)
    local isItemTab = (ActiveCategory == "egg")

    ChipBar.Visible = isItemTab
    ItemScroll.Position = UDim2.fromOffset(10, isItemTab and 142 or 104)
    ItemScroll.Size = UDim2.new(1, -20, 1, isItemTab and -152 or -114)

    if isItemTab then
        local counts = { all = #items, char = 0, pass = 0, charm = 0 }
        for _, it in ipairs(items) do counts[it.group] = (counts[it.group] or 0) + 1 end
        for _, chip in ipairs(CHIPS) do
            local b = ChipButtons[chip.id]
            local on = (chip.id == ActiveGroup)
            b.Text = string.format("%s (%d)", chip.label, counts[chip.id])
            b.BackgroundColor3 = on and C.pink or C.soft
            b.TextColor3 = on and C.text or C.pinkDeep
        end
    end

    local q = string.lower(SearchQuery)
    local shown = 0
    for idx, item in ipairs(items) do
        local inGroup = (not isItemTab) or ActiveGroup == "all" or item.group == ActiveGroup
        local match = q == ""
            or string.find(string.lower(item.name), q, 1, true)
            or string.find(string.lower(item.sub), q, 1, true)
        if inGroup and match then
            shown = shown + 1
            local key = mapKeyOf(item)
            local inCart = CartLookup[key]
            local bad = BadItems[key]

            local card = button(ItemScroll, { BackgroundColor3 = inCart and C.soft or C.softer, Text = "", LayoutOrder = idx }, 18)
            stroke(card, bad and C.danger or (inCart and C.pink or C.line), inCart and 2.5 or 1.5)

            local icon = create("Frame", {
                Size = UDim2.fromOffset(64, 64),
                Position = UDim2.new(0.5, -32, 0, 8),
                BackgroundColor3 = C.panel,
                ClipsDescendants = true,
            }, card)
            corner(icon, 20)
            stroke(icon, C.line)
            thumbnail(icon, item, 26)

            label(card, {
                Size = UDim2.new(1, -10, 0, 32), Position = UDim2.fromOffset(5, 75),
                Text = item.name, Font = Enum.Font.GothamMedium, TextSize = 13, TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Center,
            })
            label(card, {
                Size = UDim2.new(1, -10, 0, 18), Position = UDim2.fromOffset(5, 110),
                Text = bad and "ลงช่องไม่ได้" or item.sub, TextSize = 12,
                TextColor3 = bad and C.danger or C.sub,
                TextXAlignment = Enum.TextXAlignment.Center,
            })
            local pill = label(card, {
                Size = UDim2.new(0.76, 0, 0, 24), Position = UDim2.new(0.12, 0, 1, -30),
                BackgroundTransparency = 0, BackgroundColor3 = C.panel,
                Text = "x " .. item.have, Font = Enum.Font.GothamMedium, TextSize = 14,
                TextColor3 = C.pinkDeep, TextXAlignment = Enum.TextXAlignment.Center,
            })
            corner(pill, 10)

            if inCart then
                local badge = label(card, {
                    Size = UDim2.fromOffset(36, 20), Position = UDim2.new(1, -40, 0, 4),
                    BackgroundTransparency = 0, BackgroundColor3 = C.pink,
                    Text = "x" .. inCart.qty, Font = Enum.Font.GothamMedium, TextSize = 12,
                    TextColor3 = C.text, TextXAlignment = Enum.TextXAlignment.Center,
                })
                corner(badge, 10)
            end

            if item.image ~= "" and (item.cat == "egg" or item.cat == "char" or item.cat == "pet") then
                local fix = button(card, {
                    Size = UDim2.fromOffset(30, 20),
                    Position = UDim2.fromOffset(4, 4),
                    Text = "รูป",
                    TextSize = 11,
                }, 9)
                fix.MouseButton1Click:Connect(function()
                    nextGrid(item)
                    refreshAll()
                end)
            end

            card.MouseButton1Click:Connect(function() addToCart(item, 1) end)
            card.MouseButton2Click:Connect(function() addToCart(item, -1) end)
        end
    end

    if shown == 0 then
        emptyNote(ItemScroll, "🥺 ไม่มีของ")
    end
end

refreshPlayerList = function()
    clearChildren(PlayerScroll)
    local players = buildPlayerList()
    if #players == 0 then
        emptyNote(PlayerScroll, "ไม่พบผู้เล่นอื่นในเซิร์ฟเวอร์")
        return
    end

    for idx, p in ipairs(players) do
        local sel = SelectedCustomer and SelectedCustomer.userId == p.userId
        local btn = button(PlayerScroll, { Size = UDim2.new(1, -4, 0, 58), BackgroundColor3 = sel and C.soft or C.panel, Text = "", LayoutOrder = idx }, 14)
        stroke(btn, sel and C.pink or C.line, sel and 2.5 or 1.5)

        local avatar = label(btn, {
            Size = UDim2.fromOffset(34, 34), Position = UDim2.new(0, 8, 0.5, -17),
            BackgroundTransparency = 0, BackgroundColor3 = C.soft,
            Text = sel and "💗" or "🐰", TextSize = 18, TextXAlignment = Enum.TextXAlignment.Center,
        })
        corner(avatar, 17)
        label(btn, { Size = UDim2.new(1, -110, 0, 20), Position = UDim2.fromOffset(50, 9), Text = p.displayName, Font = Enum.Font.GothamMedium, TextSize = 15 })
        label(btn, { Size = UDim2.new(1, -110, 0, 18), Position = UDim2.fromOffset(50, 31), Text = "@" .. p.name, TextSize = 13, TextColor3 = C.sub })
        if p.level then
            label(btn, {
                Size = UDim2.fromOffset(55, 20), Position = UDim2.new(1, -63, 0.5, -10),
                Text = "Lv " .. p.level, Font = Enum.Font.GothamMedium, TextSize = 13,
                TextColor3 = C.pinkDeep, TextXAlignment = Enum.TextXAlignment.Right,
            })
        end

        btn.MouseButton1Click:Connect(function()
            if IsTrading then
                setStatus("กดหยุดเทรดก่อน ค่อยเปลี่ยนลูกค้า", C.warn)
                return
            end
            SelectedCustomer = p
            CustomerBtn.Text = string.format("%s (@%s)", p.displayName, p.name)
            refreshPlayerList()
            setRightMode("cart")
            updateSummary()
        end)
    end
end

local TabButtons = {}
local function paintTabs()
    for id, b in pairs(TabButtons) do
        local on = (id == ActiveCategory)
        b.BackgroundColor3 = on and C.pink or C.soft
        b.TextColor3 = on and C.text or C.pinkDeep
    end
end

local CATEGORIES = {
    { id = "gear", label = "⚔ Gear" },
    { id = "pet",  label = "🐾 Pet" },
    { id = "egg",  label = "🎁 Item" },
}
for idx, cat in ipairs(CATEGORIES) do
    local b = button(TabBar, { Size = UDim2.new(1 / #CATEGORIES, -3, 1, 0), Text = cat.label, TextSize = 16, LayoutOrder = idx }, 17)
    TabButtons[cat.id] = b
    b.MouseButton1Click:Connect(function()
        ActiveCategory = cat.id
        paintTabs()
        ItemScroll.CanvasPosition = Vector2.new(0, 0)
        refreshItemGrid()
    end)
end
paintTabs()

for idx, chip in ipairs(CHIPS) do
    local b = button(ChipBar, { Size = UDim2.new(0.25, -6, 1, 0), Text = chip.label, TextSize = 13, LayoutOrder = idx }, 15)
    ChipButtons[chip.id] = b
    b.MouseButton1Click:Connect(function()
        ActiveGroup = chip.id
        ItemScroll.CanvasPosition = Vector2.new(0, 0)
        refreshItemGrid()
    end)
end

-- ============================================================================
-- Trade Execution
-- ============================================================================
-- พยายามอ่านว่ากำลังเทรดกับใคร (คืน nil ถ้าข้อมูลเทรดไม่ได้บอก)
local function getPartnerId(trade)
    for _, f in ipairs({ "them", "other", "partner", "with", "target" }) do
        local v = trade[f]
        if type(v) == "number" then return v end
        if typeof(v) == "Instance" and v:IsA("Player") then return v.UserId end
        if type(v) == "table" then
            local id = tonumber(v.userId or v.UserId or v.uid)
            if id then return id end
            if typeof(v.player) == "Instance" and v.player:IsA("Player") then return v.player.UserId end
        end
    end
    return nil
end

local stopTrading

local function refreshSentUI()
    clearChildren(SentScroll)
    ModeSentBtn.Text = string.format("ส่งแล้ว (%d)", DeliveredTotal)
    if #Delivered == 0 then
        emptyNote(SentScroll, "ยังไม่มีของที่ส่งสำเร็จ")
        return
    end
    for idx, d in ipairs(Delivered) do
        local row = create("Frame", { Size = UDim2.new(1, -4, 0, 48), BackgroundColor3 = C.panel, LayoutOrder = idx }, SentScroll)
        corner(row, 12)
        stroke(row)
        label(row, { Size = UDim2.new(1, -70, 0, 20), Position = UDim2.fromOffset(10, 4), Text = d.name })
        label(row, { Size = UDim2.new(1, -70, 0, 18), Position = UDim2.fromOffset(10, 25), Text = d.time .. "  ให้ " .. d.customer, TextSize = 12, TextColor3 = C.sub })
        label(row, {
            Size = UDim2.fromOffset(54, 48), Position = UDim2.new(1, -62, 0, 0),
            Text = "x " .. d.qty, TextColor3 = C.success, TextXAlignment = Enum.TextXAlignment.Right,
        })
    end
end

-- นับจากของที่อยู่ในหน้าต่างเทรดฝั่งเราตอนที่เทรดสำเร็จ
local function recordDelivery(you, customerName)
    local found = {}
    local function add(ref, qty)
        local name = NameOf[ref] or ref
        found[name] = (found[name] or 0) + qty
    end
    for _, v in ipairs(you.eggs or {}) do add("egg:" .. tostring(v.k), tonumber(v.n) or 1) end
    for _, v in ipairs(you.gear or {}) do add("gear:" .. tostring((type(v) == "table" and v.id) or v), 1) end
    for _, v in ipairs(you.pets or {}) do add("pet:" .. tostring((type(v) == "table" and v.id) or v), 1) end
    for _, v in ipairs(you.chars or {}) do add("char:" .. tostring(v), 1) end

    local total = 0
    for name, qty in pairs(found) do
        total = total + qty
        table.insert(Delivered, 1, { name = name, qty = qty, customer = customerName, time = os.date("%H:%M") })
        print(string.format("[TradeAPL] ส่งสำเร็จ %s x%d ให้ %s", name, qty, customerName))
    end
    DeliveredTotal = DeliveredTotal + total
    refreshSentUI()
    return total
end

local function bindTradeEvents()
    local ev = getTradeEvent()
    if not ev then
        warn("[TradeAPL] ไม่พบ TradeEv")
        return
    end
    track(ev.OnClientEvent:Connect(function(kind, payload)
        if not Alive then return end
        if kind == "open" then
            TradeEnd = nil
            TradeSession = TradeSession + 1
            ActiveTrade = payload
        elseif kind == "update" then
            ActiveTrade = payload
        elseif kind == "done" then
            TradeEnd = "done"
            LastDoneAt = os.clock()
            local you = ActiveTrade and ActiveTrade.you
            local fromScript = ScriptSession == TradeSession
            local deducted = 0
            if you and fromScript then
                local total = recordDelivery(you, SelectedCustomer and SelectedCustomer.displayName or "?")
                RunSent = RunSent + total
                RunRounds = RunRounds + 1
                for i = #Cart, 1, -1 do
                    local c = Cart[i]
                    local traded = 0
                    if c.cat == "egg" then
                        for _, v in ipairs(you.eggs or {}) do
                            if v.k == c.key then traded = tonumber(v.n) or 0 end
                        end
                    elseif c.cat == "char" then
                        for _, v in ipairs(you.chars or {}) do
                            if v == c.key then traded = traded + 1 end
                        end
                    else
                        local ids = {}
                        for _, id in ipairs(c.ids or {}) do ids[id] = true end
                        local arr = (c.cat == "gear") and you.gear or you.pets
                        for _, v in ipairs(arr or {}) do
                            local id = (type(v) == "table" and v.id) or v
                            if id and ids[id] then traded = traded + 1 end
                        end
                    end
                    if traded > 0 then
                        deducted = deducted + traded
                        c.qty = c.qty - traded
                        if c.qty <= 0 then removeFromCart(c) end
                    end
                end
            end
            ActiveTrade = nil
            TradeSession = TradeSession + 1
            -- หักตะกร้าไม่ได้ ห้ามส่งต่อ กันส่งของซ้ำ
            if IsTrading and deducted == 0 and #Cart > 0 then
                stopTrading("เทรดจบแต่นับของไม่ได้ เช็กกระเป๋าก่อนส่งต่อ", C.danger)
            end
            task.delay(0.35, function()
                if not Alive then return end
                syncCart()
                refreshAll()
            end)
        elseif kind == "closed" or kind == "failed" then
            if os.clock() - LastDoneAt > 2 then TradeEnd = kind end
            ActiveTrade = nil
            TradeSession = TradeSession + 1
        end
    end))
end

function stopTrading(reason, color)
    IsTrading = false
    RunId = RunId + 1
    SendBtn.Text = "💗 ส่งเทรด"
    SendBtn.BackgroundColor3 = C.pink
    if reason then
        local count = string.format("ส่งแล้ว %d/%d ชิ้น (%d รอบ)", RunSent, RunPlanned, RunRounds)
        LastResult, LastResultColor = reason .. "\n" .. count, color
        setStatus(LastResult, color)
    else
        updateSummary()
    end
end

local function reasonOf(ok, res)
    if not ok then return tostring(res) end
    if type(res) == "table" then
        return tostring(res.err or res.error or res.msg or res.message or res.reason or "เซิร์ฟเวอร์ไม่รับ")
    end
    return "เซิร์ฟเวอร์ไม่รับ"
end

local function startTrading()
    if IsTrading then
        stopTrading("หยุดการส่งเทรดแล้ว", C.warn)
        return
    end
    if not SelectedCustomer or not Players:GetPlayerByUserId(SelectedCustomer.userId) then
        setStatus("ส่งไม่สำเร็จ: ไม่พบลูกค้าในเซิร์ฟเวอร์", C.danger)
        setRightMode("players")
        return
    end
    if #Cart == 0 then
        setStatus("ตะกร้าว่างเปล่า กรุณาเลือกของก่อนส่ง", C.danger)
        return
    end

    IsTrading = true
    RunId = RunId + 1
    local myRun = RunId
    local customer = SelectedCustomer
    BadItems = {}
    TradeEnd = nil
    LastResult = nil
    RunSent, RunPlanned, RunRounds = 0, 0, 0
    for _, c in ipairs(Cart) do
        RunPlanned = RunPlanned + c.qty
        NameOf[c.cat .. ":" .. tostring(c.key)] = c.name
        for _, id in ipairs(c.ids or {}) do NameOf[c.cat .. ":" .. tostring(id)] = c.name end
    end
    SendBtn.Text = "หยุดเทรด"
    SendBtn.BackgroundColor3 = C.lilac
    refreshAll()

    task.spawn(function()
        local function running()
            return Alive and IsTrading and RunId == myRun
        end

        local session = nil
        local sent, fails, lastReason = {}, {}, nil
        local sentSlots = 0
        local asks, lastAsk, lastReady = 0, nil, 0

        -- ใส่ของ 1 ชิ้น/1 กอง ลองได้สูงสุด 2 ครั้ง
        local function tryAdd(item, ref, ...)
            local ok, res = invokeTrade(5, "add", item.cat, ...)
            if not running() then return false end
            if ok and type(res) == "table" and res.ok then
                sent[ref] = true
                sentSlots = sentSlots + 1
                ScriptSession = TradeSession
                task.wait(0.22)
                return true
            end
            fails[ref] = (fails[ref] or 0) + 1
            if fails[ref] >= 2 then
                local why = reasonOf(ok, res)
                lastReason = item.name .. ": " .. why
                BadItems[mapKeyOf(item)] = why
                if item.cat == "egg" or item.cat == "char" then HiddenItems[mapKeyOf(item)] = true end
                warn("[TradeAPL] ใส่ไม่ได้ " .. item.cat .. " " .. item.name .. " (" .. ref .. ") -> " .. why)
                refreshCartUI()
                refreshItemGrid()
            end
            task.wait(0.3)
            return false
        end

        while running() and #Cart > 0 do
            if not Players:GetPlayerByUserId(customer.userId) then
                stopTrading("ลูกค้าออกจากเซิร์ฟเวอร์แล้ว", C.danger)
                break
            end

            if not ActiveTrade then
                if TradeEnd == "closed" or TradeEnd == "failed" then
                    stopTrading("หน้าเทรดถูกปิดหรือลูกค้าปฏิเสธ กดส่งเทรดใหม่เมื่อพร้อม", C.warn)
                    break
                elseif TradeEnd == "done" then
                    -- จบหนึ่งรอบแล้ว พักก่อนขอรอบถัดไป
                    setStatus(string.format("ส่งแล้ว %d/%d ชิ้น • พักก่อนรอบถัดไป...", RunSent, RunPlanned), C.success)
                    task.wait(3)
                    TradeEnd, asks, lastAsk = nil, 0, nil
                elseif not lastAsk or os.clock() - lastAsk >= ASK_WAIT then
                    if asks >= ASK_MAX then
                        stopTrading("ลูกค้าไม่กดรับ หยุดส่งคำขอแล้ว", C.warn)
                        break
                    end
                    asks = asks + 1
                    lastAsk = os.clock()
                    local ok, res = invokeTrade(5, "ask", customer.userId)
                    if running() and (not ok or (type(res) == "table" and res.ok == false)) then
                        setStatus("ขอเทรดไม่สำเร็จ: " .. reasonOf(ok, res), C.warn)
                    end
                else
                    setStatus(string.format("รอ %s กดรับ (%d/%d) %ds\nส่งแล้ว %d/%d ชิ้น", customer.displayName, asks, ASK_MAX,
                        math.ceil(ASK_WAIT - (os.clock() - lastAsk)), RunSent, RunPlanned), C.pinkDeep)
                    task.wait(0.3)
                end
            else
                asks, lastAsk = 0, nil
                local partner = getPartnerId(ActiveTrade)
                if partner and partner ~= customer.userId then
                    stopTrading("หน้าเทรดที่เปิดอยู่ไม่ใช่ลูกค้าที่เลือก ปิดก่อนแล้วกดส่งใหม่", C.danger)
                    break
                end
                if session ~= TradeSession then
                    session = TradeSession
                    sent, fails, sentSlots = {}, {}, 0
                    lastReady = 0
                end

                local you = ActiveTrade.you or {}
                local serverSlots = #(you.gear or {}) + #(you.pets or {}) + #(you.chars or {}) + #(you.eggs or {})
                local attempted, failed = false, false

                local function canContinue()
                    return running() and ActiveTrade and session == TradeSession
                        and not ActiveTrade.youReady
                        and math.max(serverSlots, sentSlots) < 8
                end

                local snapshot = table.clone(Cart)
                for _, c in ipairs(snapshot) do
                    if not canContinue() then break end

                    local fresh = nil
                    for _, f in ipairs(buildCategoryItems(c.cat)) do
                        if f.key == c.key then fresh = f break end
                    end

                    -- ของที่ถูกสวม/ล็อก/หมดไปแล้ว จะไม่มีใน fresh และถูกข้าม
                    if fresh then
                        c.ids, c.have = fresh.ids, fresh.have
                        local target = math.min(c.qty, c.have)

                        if c.cat == "egg" then
                            local ref = "egg:" .. tostring(c.key)
                            local inTrade = 0
                            for _, v in ipairs(you.eggs or {}) do
                                if v.k == c.key then inTrade = tonumber(v.n) or 0 end
                            end
                            if not sent[ref] and (fails[ref] or 0) < 2 and target > inTrade then
                                attempted = true
                                setStatus(string.format("กำลังใส่ %s x%d...", c.name, target - inTrade), C.pinkDeep)
                                if not tryAdd(c, ref, c.key, target - inTrade) then failed = true end
                            end
                        elseif c.cat == "gear" or c.cat == "pet" then
                            local present = {}
                            for _, v in ipairs((c.cat == "gear" and you.gear or you.pets) or {}) do
                                local id = (type(v) == "table" and v.id) or v
                                if id then present[id] = true end
                            end
                            local inTrade = 0
                            for _, id in ipairs(c.ids) do
                                if present[id] or sent[c.cat .. ":" .. tostring(id)] then inTrade = inTrade + 1 end
                            end
                            -- ชิ้นไหนไม่รับ ให้ข้ามไปชิ้นถัดไปในกลุ่มเดียวกัน
                            for _, id in ipairs(c.ids) do
                                if inTrade >= target or not canContinue() then break end
                                local ref = c.cat .. ":" .. tostring(id)
                                if not present[id] and not sent[ref] and (fails[ref] or 0) < 2 then
                                    attempted = true
                                    setStatus(string.format("กำลังใส่ %s (%d/%d)...", c.name, inTrade + 1, target), C.pinkDeep)
                                    if tryAdd(c, ref, id) then
                                        inTrade = inTrade + 1
                                    else
                                        failed = true
                                    end
                                end
                            end
                        elseif c.cat == "char" then
                            local inTrade = 0
                            for _, v in ipairs(you.chars or {}) do
                                if v == c.key then inTrade = inTrade + 1 end
                            end
                            local ref = "char:" .. tostring(c.key)
                            local count = math.max(inTrade, sent[ref .. "#n"] or 0)
                            while count < target and (fails[ref] or 0) < 2 and canContinue() do
                                attempted = true
                                setStatus(string.format("กำลังใส่ตัวละคร %s (%d/%d)...", c.name, count + 1, target), C.pinkDeep)
                                if tryAdd(c, ref, c.key) then
                                    count = count + 1
                                    sent[ref .. "#n"] = count
                                else
                                    failed = true
                                    break
                                end
                            end
                        end
                    end
                end

                if running() and ActiveTrade and session == TradeSession and not failed then
                    local filled = math.max(serverSlots, sentSlots)
                    if filled == 0 and not attempted then
                        stopTrading("ไม่มีของที่ใส่ได้ " .. (lastReason or "(อาจถูกสวมใส่หรือล็อกอยู่)"), C.danger)
                        break
                    elseif filled > 0 and not ActiveTrade.youReady and os.clock() - lastReady >= 6 then
                        lastReady = os.clock()
                        invokeTrade(5, "ready", true)
                        if running() then
                            if lastReason then
                                setStatus("Ready แล้ว แต่บางชิ้นลงไม่ได้ • " .. lastReason, C.warn)
                            else
                                setStatus("ใส่ของแล้ว • กด Ready รอลูกค้า...", C.success)
                            end
                        end
                    end
                end
                task.wait(0.6)
            end
        end

        if running() and #Cart == 0 then
            stopTrading("ส่งของในตะกร้าครบแล้ว! 🎉", C.success)
        end
    end)
end

-- ============================================================================
-- Wire UI & Live Inventory Watcher
-- ============================================================================
track(SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
    SearchQuery = SearchBox.Text or ""
    refreshItemGrid()
end))
track(RefreshInvBtn.MouseButton1Click:Connect(function()
    BadItems = {}
    HiddenItems = {}
    LastInvSig = computeInventorySignature()
    syncCart()
    refreshAll()
end))
track(CustomerBtn.MouseButton1Click:Connect(function()
    setRightMode(RightMode == "players" and "cart" or "players")
end))
local function showPlayers()
    refreshPlayerList()
    setRightMode("players")
end
track(RefreshPlayersBtn.MouseButton1Click:Connect(showPlayers))
track(ModePlayersBtn.MouseButton1Click:Connect(showPlayers))
track(ModeCartBtn.MouseButton1Click:Connect(function() setRightMode("cart") end))
track(ModeSentBtn.MouseButton1Click:Connect(function() setRightMode("sent") end))
refreshSentUI()
track(ClearBtn.MouseButton1Click:Connect(function()
    if IsTrading then return end
    Cart, CartLookup, BadItems = {}, {}, {}
    refreshAll()
end))
track(SendBtn.MouseButton1Click:Connect(startTrading))
track(Players.PlayerAdded:Connect(function() task.defer(refreshPlayerList) end))
track(Players.PlayerRemoving:Connect(function()
    task.defer(function()
        refreshPlayerList()
        updateSummary()
    end)
end))

local function cleanup()
    Alive = false
    IsTrading = false
    for _, c in ipairs(Connections) do
        pcall(function() c:Disconnect() end)
    end
    Connections = {}
    pcall(function() ScreenGui:Destroy() end)
end
_G.APL_Trade_Cleanup = cleanup
track(CloseBtn.MouseButton1Click:Connect(cleanup))

pcall(function()
    local names = {}
    for k in pairs(UI.Data()) do table.insert(names, tostring(k)) end
    table.sort(names)
    print("[TradeAPL] ช่องข้อมูล: " .. table.concat(names, ", "))
end)
elevate()

bindTradeEvents()
LastInvSig = computeInventorySignature()
refreshPlayerList()
setRightMode("players")
refreshAll()

local GearSnapshot = {}
local function logGearChanges()
    local data = UI and UI.Data and try(UI.Data)
    if type(data) ~= "table" or type(data.gear) ~= "table" then return end
    local printed = 0
    for id, v in pairs(data.gear) do
        if type(v) == "table" then
            local parts = {}
            for k, val in pairs(v) do table.insert(parts, tostring(k) .. "=" .. tostring(type(val) == "table" and "{}" or val)) end
            for field, tbl in pairs(data) do
                if field ~= "gear" and type(tbl) == "table" then
                    local has = tbl[id] ~= nil and type(id) ~= "number"
                    for k, val in pairs(tbl) do
                        if type(k) == "number" and val == id then has = true end
                    end
                    if has then table.insert(parts, "data." .. tostring(field)) end
                end
            end
            table.sort(parts)
            local now = table.concat(parts, ", ")
            local before = GearSnapshot[id]
            if before and before ~= now and printed < 10 then
                printed = printed + 1
                print("[TradeAPL] Gear เปลี่ยน id=" .. tostring(id) .. "\n  ก่อน: " .. before .. "\n  หลัง: " .. now)
            end
            GearSnapshot[id] = now
        end
    end
end

task.spawn(function()
    while Alive do
        pcall(logGearChanges)
        task.wait(1.5)
        if not Alive then break end
        local sig = computeInventorySignature()
        if sig ~= LastInvSig then
            LastInvSig = sig
            syncCart()
            refreshAll()
        end
    end
end)

end

runApp()