local ADDON, ns = ...
local TR = ns.TR

-- 1. Questitems schuetzen: Tooltip Warnung, Warnung beim Loeschen und beim Verkaufen
-- 2. Ausruestung: bei mehreren Belohnungen die beste fuer deine Klasse vorschlagen

------------------------------------------------------------
-- Gebrauchte Items
------------------------------------------------------------
ns.neededItems = {} -- [itemID] = "Grund"
local neededNames = {}

local function QDB() return ns.QDBAccess and ns.QDBAccess() end
local function QQ(qdb, id, k) local ok, v = pcall(qdb.QueryQuestSingle, id, k); if ok then return v end end
local function QI(qdb, id, k) if not qdb.QueryItemSingle then return end local ok, v = pcall(qdb.QueryItemSingle, id, k); if ok then return v end end

local function Bags(fn)
  local num = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local idf = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
  if not (num and idf) then return end
  for bag = 0, 4 do
    for slot = 1, (num(bag) or 0) do
      local id = idf(bag, slot)
      if id then fn(id, bag, slot) end
    end
  end
end

-- 1.3w (P106, S 03:17): zu welchen Quests im Log gehoert ein Item (Questziel, Start Item, wird gebraucht oder abgegeben).
-- ns.itemQuests[itemID] = { { qid, title }, ... }. Dazu pro Charakter gemerkt (db.questItemSeen), damit der Tooltip spaeter
-- "nicht mehr benoetigt" sagen kann, wenn die Quest abgegeben oder abgebrochen ist. Alles aus Questie und dem Questlog
ns.itemQuests = {}
local SEEN_MAX = 400
local function Seen(id, qid, title)
  local db = ns.db
  if not (db and id and qid) then return end
  db.questItemSeen = db.questItemSeen or {}
  local t = db.questItemSeen
  if not t[id] then
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    if n >= SEEN_MAX then
      local oldK, oldT
      for k, v in pairs(t) do if not oldT or (v.at or 0) < oldT then oldK, oldT = k, v.at or 0 end end
      if oldK then t[oldK] = nil end
    end
  end
  t[id] = { qid = qid, title = title, at = time and time() or 0 }
end
local function Rebuild()
  local qdb = QDB()
  if not qdb then return end
  local need, iq = {}, {}
  local function AddQ(id, qid, title)
    if type(id) ~= "number" or id <= 0 then return end
    iq[id] = iq[id] or {}
    for _, e in ipairs(iq[id]) do if e.qid == qid then return end end
    table.insert(iq[id], { qid = qid, title = title })
    Seen(id, qid, title)
  end
  local log = ns.logProgress or {}
  for qid, p in pairs(log) do
    local title = p.title or (TR"Quest " .. qid)
    local objs = QQ(qdb, qid, "objectives")
    for _, c in ipairs(type(objs) == "table" and objs[3] or {}) do need[c[1]] = TR"Questziel: " .. title; AddQ(c[1], qid, title) end
    for _, id in ipairs(QQ(qdb, qid, "requiredSourceItems") or {}) do need[id] = TR"gebraucht für " .. title; AddQ(id, qid, title) end
    local src = QQ(qdb, qid, "sourceItemId")
    if type(src) == "number" and src > 0 then need[src] = TR"gebraucht für " .. title; AddQ(src, qid, title) end
    -- Start Item der Quest (Quest Anfang aus einem Gegenstand)
    local sb = QQ(qdb, qid, "startedBy")
    for _, it in ipairs(type(sb) == "table" and sb[3] or {}) do AddQ(it, qid, title) end
  end
  ns.itemQuests = iq
  -- Items in der Tasche, die eine Quest starten
  local complete = (Questie and Questie.db and Questie.db.char and Questie.db.char.complete) or {}
  -- 1.3zd (P112): Quests, die ein Item in der Tasche startet, fuer die Route merken (ns.bagStartQ[qid] = itemID)
  local bagQ = {}
  -- 1.4zzk (M38 Halskette, Pr BER 02:15: Item 7666 startet 2198 nur fuer Allianz): Volk/Fraktion der Quest pruefen, sonst
  -- weder "startet die Quest" im Tip noch in der Route
  local raceID = UnitRace and select(3, UnitRace("player"))
  local function VolkOK(q)
    local rr = QQ(qdb, q, "requiredRaces")
    if ns.DKRaces then rr = ns.DKRaces(q, rr) end
    return not (type(rr) == "number" and rr > 0 and raceID and ns.RaceOK and not ns.RaceOK(rr, raceID))
  end
  Bags(function(id)
    local q = QI(qdb, id, "startQuest")
    if type(q) == "number" and q > 0 and not complete[q] and not log[q] and VolkOK(q) then
      bagQ[q] = bagQ[q] or id
      if not need[id] then need[id] = TR"startet die Quest " .. (QQ(qdb, q, "name") or q) end
    end
  end)
  local changed = false
  for q in pairs(bagQ) do if not (ns.bagStartQ and ns.bagStartQ[q]) then changed = true end end
  ns.bagStartQ = bagQ
  if changed and next(bagQ) and ns.OffRouteReplan then ns.OffRouteReplan("item") end
  -- Items fuer spaetere Quests aus der Route (unterwegs gesammelt oder zu kaufen)
  local later = {}
  local db = ns.db
  local opt = db and db.optMode and db.opt
  if opt and opt.steps then
    local cur = opt.idx or 1
    local accAt = {}
    for k = cur, #opt.steps do
      for _, a in ipairs(opt.steps[k].acts or {}) do
        if a.k == "A" and a.qid and not accAt[a.qid] then accAt[a.qid] = k end
      end
    end
    for k = cur, #opt.steps do
      for _, a in ipairs(opt.steps[k].acts or {}) do
        local items = {}
        if a.k == "O" and a.item and not (a.qid and log[a.qid]) then table.insert(items, a.item) end
        if a.k == "A" then for _, b in ipairs(a.buy or {}) do table.insert(items, b.item) end end
        for _, it in ipairs(items) do
          if it and not need[it] then
            local n = (a.qid and accAt[a.qid] or k) - cur
            later[it] = math.max(n, 0)
            if n > 0 then
              need[it] = (TR"für spätere Quest %s, annehmen in %d %s"):format(a.quest or "?", n, n == 1 and TR"Schritt" or TR"Schritten")
            else
              need[it] = (TR"für die Quest %s, gleich annehmen"):format(a.quest or "?")
            end
          end
        end
      end
    end
  end
  ns.laterItems = later
  ns.neededItems = need
  neededNames = {}
  for id, why in pairs(need) do
    local name = ns.Api.GetItemInfo and ns.Api.GetItemInfo(id)
    if name then neededNames[name] = why end
  end
end

local pending
local function Later()
  if pending then return end
  pending = true
  C_Timer.After(3, function() pending = false; Rebuild() end)
end
ns.RebuildNeeded = Rebuild

-- Taschen Markierung: kleines Ausrufezeichen auf gebrauchten Items,
-- bei spaeteren Quests die Zahl der Schritte bis zum Annehmen
local marks = {}
local function SlotOf(btn)
  local slot = btn.GetID and btn:GetID()
  local bag = btn.bagID or btn.BagID or btn.bag
  if bag == nil and btn.GetBagID then local ok, v = pcall(btn.GetBagID, btn); if ok then bag = v end end
  if bag == nil then local p = btn.GetParent and btn:GetParent(); bag = p and p.GetID and p:GetID() end
  return bag, slot
end
local function Mark(btn, idf)
  if not (btn and btn.IsVisible and btn:IsVisible()) then if btn and marks[btn] then marks[btn].tex:Hide(); marks[btn].txt:Hide() end return end
  local bag, slot = SlotOf(btn)
  local id = bag and slot and slot > 0 and idf(bag, slot)
  local on = ns.db and ns.db.markBags ~= false and ns.db.protectItems ~= false
  local why = on and id and ns.neededItems[id]
  local m = marks[btn]
  if not why then if m then m.tex:Hide(); m.txt:Hide() end return end
  if not m then
    if InCombatLockdown and InCombatLockdown() then return end
    m = {}
    m.tex = btn:CreateTexture(nil, "OVERLAY", nil, 7)
    m.tex:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
    m.tex:SetSize(14, 14)
    m.tex:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
    m.txt = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    m.txt:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 2, 2)
    m.txt:SetTextColor(0.75, 0.55, 1)
    marks[btn] = m
  end
  local n = ns.laterItems and ns.laterItems[id]
  if n then m.tex:SetVertexColor(0.75, 0.55, 1) else m.tex:SetVertexColor(1, 1, 1) end
  m.tex:Show()
  if n and n > 0 then m.txt:SetText(n); m.txt:Show() else m.txt:Hide() end
end
function ns.MarkBags()
  local idf = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
  if not idf then return end
  for f = 1, 13 do
    local fr = _G["ContainerFrame" .. f]
    if fr and fr:IsShown() then
      for i = 1, 36 do local b = _G["ContainerFrame" .. f .. "Item" .. i]; if not b then break end Mark(b, idf) end
    end
  end
  local elv = _G.ElvUI_ContainerFrame
  if elv and elv:IsShown() then
    for bag = 0, 4 do
      for i = 1, 36 do local b = _G["ElvUI_ContainerFrameBag" .. bag .. "Slot" .. i]; if not b then break end Mark(b, idf) end
    end
  end
  local bb = _G.ContainerFrameCombinedBags
  if bb and bb:IsShown() and bb.EnumerateValidItems then
    for _, b in bb:EnumerateValidItems() do Mark(b, idf) end
  end
end
local function AnyBagOpen()
  if _G.ElvUI_ContainerFrame and _G.ElvUI_ContainerFrame:IsShown() then return true end
  if _G.ContainerFrameCombinedBags and _G.ContainerFrameCombinedBags:IsShown() then return true end
  for f = 1, 13 do local fr = _G["ContainerFrame" .. f]; if fr and fr:IsShown() then return true end end
end
-- leicht: nur wenn Taschen offen sind, und Route Schritt Wechsel neu einlesen
local lastIdx, lastOpt, wasOpen
if C_Timer and C_Timer.NewTicker then
  ns.Ticker(0.7, function()
    local opt = ns.db and ns.db.opt
    local idx = opt and opt.idx
    if opt ~= lastOpt or idx ~= lastIdx then lastOpt, lastIdx = opt, idx; Rebuild() end
    local open = AnyBagOpen()
    if open then ns.MarkBags() end
    wasOpen = open
  end)
end

-- Tooltip
-- 1.3w (P106): pro Quest im Log eine Zeile "Quest: Name (3/8)" in Addon Farbe. Ist das Item fuer keine offene Quest mehr da,
-- aber war es fuer eine (db.questItemSeen): "Nicht mehr benötigt (Quest abgegeben)" bzw "(Quest abgebrochen)". Zeigt
-- Questie die Quest schon im Tooltip, kommt unsere Zeile nicht doppelt. Im Kampf nur die gemerkten Daten, kein Questlog Lesen
local function QuestDone(qid)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, qid)
    if ok and v then return true end
  end
  local c = Questie and Questie.db and Questie.db.char and Questie.db.char.complete
  return c and c[qid] and true or false
end
local function Progress(qid, itemName)
  if not (itemName and C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
  if InCombatLockdown and InCombatLockdown() then return nil end
  local ok, objs = pcall(C_QuestLog.GetQuestObjectives, qid)
  if not ok or type(objs) ~= "table" then return nil end
  for _, o in ipairs(objs) do
    if type(o.text) == "string" and o.text:find(itemName, 1, true) and o.numRequired and o.numRequired > 0 then
      return ("%d/%d"):format(o.numFulfilled or 0, o.numRequired)
    end
  end
end
local function TipHas(tt, txt)
  local nm = tt.GetName and tt:GetName()
  if not (nm and txt) then return false end
  for i = 2, math.min(30, tt:NumLines() or 0) do
    local fs = _G[nm .. "TextLeft" .. i]
    local t = fs and fs:GetText()
    if t and t:find(txt, 1, true) then return true end
  end
  return false
end
local function OnTipId(tt, id)
  if not id then return end
  local db = ns.db
  local acc = (ns.T and ns.T.AccHex and ns.T.AccHex()) or "7fd1b9"
  if type(acc) == "string" and #acc > 6 then acc = acc:sub(-6) end
  local list = db and db.questItemTip ~= false and ns.itemQuests[id]
  local name = ns.Api and ns.Api.GetItemInfo and ns.Api.GetItemInfo(id)
  if list and #list > 0 then
    for _, e in ipairs(list) do
      if not TipHas(tt, e.title) then
        local pr = Progress(e.qid, name)
        tt:AddLine(("|cff%s%s%s%s|r"):format(acc, TR"Quest: ", e.title or "?", pr and (" (" .. pr .. ")") or ""), 1, 1, 1, true)
      end
    end
  elseif db and db.questItemTip ~= false and not ns.neededItems[id] then
    local s = db.questItemSeen and db.questItemSeen[id]
    if s and s.qid and not (ns.logProgress and ns.logProgress[s.qid]) then
      local why = QuestDone(s.qid) and TR"Quest abgegeben" or TR"Quest abgebrochen"
      tt:AddLine(("|cffff9030%s (%s)|r"):format(TR"Nicht mehr benötigt", why), 1, 0.6, 0.2, true)
      tt:AddLine(("|cff9d9d9d%s|r"):format(s.title or ""), 0.6, 0.6, 0.6, true)
    end
  end
  -- alter Schutz Hinweis: nur fuer Gruende ausserhalb vom Questlog (spaetere Quest der Route, Start Item in der Tasche)
  local why = db and db.protectItems ~= false and ns.neededItems[id]
  if why and not (list and #list > 0) then tt:AddLine(TR"|cffff5050Keine Zeit Leveling Guide: nicht verkaufen, " .. why .. "|r", 1, 0.3, 0.3, true) end
end
local function OnTip(tt)
  if not (tt and tt.GetItem) then return end
  local _, link = tt:GetItem()
  local id = link and tonumber(link:match("item:(%d+)"))
  OnTipId(tt, id)
end
-- neuere Clients: TooltipDataProcessor (kein OnTooltipSetItem mehr), sonst der alte Hook. Nur einer von beiden
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
    if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
    local id = data and type(data.id) == "number" and data.id or nil
    if id then pcall(OnTipId, tt, id) else pcall(OnTip, tt) end
  end)
elseif GameTooltip and GameTooltip.HookScript then
  pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tt) pcall(OnTip, tt) end)
end

-- beim Haendler: verschwindet ein gebrauchtes Item, sofort warnen (Rueckkauf moeglich)
local atMerchant, snapshot = false, {}
local function Snap()
  snapshot = {}
  Bags(function(id) if ns.neededItems[id] then snapshot[id] = (snapshot[id] or 0) + 1 end end)
end

local function Warn(text)
  ns.Print("|cffff5050" .. text .. "|r")
  if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.2, 0.2) end
  if SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
end

------------------------------------------------------------
-- Ausruestung: Belohnung vorschlagen
------------------------------------------------------------
local W = { -- Gewichte pro Klasse fuers Leveln
  WARRIOR = { STR = 2, AGI = 1, STA = 1.2, AP = 0.5, ARM = 0.03, DPS = 6 },
  PALADIN = { STR = 2, AGI = 0.6, STA = 1.2, INT = 0.6, SPI = 0.3, AP = 0.5, ARM = 0.02, DPS = 5 },
  HUNTER  = { AGI = 2, STA = 1, INT = 0.5, AP = 0.4, RAP = 0.6, ARM = 0.01, DPS = 3, RDPS = 6 },
  ROGUE   = { AGI = 2, STR = 1, STA = 1, AP = 0.5, ARM = 0.01, DPS = 6 },
  PRIEST  = { INT = 2, SPI = 1.5, STA = 1, SP = 1.5, ARM = 0.005, DPS = 0.5 },
  MAGE    = { INT = 2, SPI = 1, STA = 1, SP = 1.5, ARM = 0.005, DPS = 0.5 },
  WARLOCK = { INT = 1.5, SPI = 1, STA = 1.5, SP = 1.5, ARM = 0.005, DPS = 0.5 },
  DRUID   = { STR = 1, AGI = 1, INT = 1.2, SPI = 1, STA = 1, AP = 0.4, ARM = 0.01, DPS = 2 },
  SHAMAN  = { STR = 1.2, AGI = 0.8, INT = 1.2, SPI = 0.6, STA = 1, AP = 0.4, ARM = 0.015, DPS = 4 },
}
local STAT = {
  ITEM_MOD_STRENGTH_SHORT = "STR", ITEM_MOD_AGILITY_SHORT = "AGI", ITEM_MOD_STAMINA_SHORT = "STA",
  ITEM_MOD_INTELLECT_SHORT = "INT", ITEM_MOD_SPIRIT_SHORT = "SPI", ITEM_MOD_ATTACK_POWER_SHORT = "AP",
  ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "RAP", RESISTANCE0_NAME = "ARM", ITEM_MOD_SPELL_POWER_SHORT = "SP",
  ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "DPS",
  -- 1.4q (P163): weitere Werte, die die Daten Datei gewichten kann (fehlt ein Schluessel im Client, zaehlt er einfach nicht)
  ITEM_MOD_CRIT_RATING_SHORT = "CRIT", ITEM_MOD_HIT_RATING_SHORT = "HIT", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "SCRIT",
  ITEM_MOD_HIT_SPELL_RATING_SHORT = "SHIT", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "HEAL", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SP",
  ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "DEF",
}
-- 1.4q (P163, M7 M15): Gewichte aus der Daten Datei Daten\FWW_Stat_Gewichte.lua (FWW_STAT_GEWICHTE, von K), im Code nur gelesen.
-- W oben bleibt nur, falls die Datei fehlt. db.gearFilter = ein Stat aus der Datei (filter), dann zaehlt nur dieser Stat
local DKEY = { str = "STR", agi = "AGI", sta = "STA", int = "INT", spi = "SPI", ap = "AP", rap = "RAP", sp = "SP", heal = "HEAL",
  crit = "CRIT", hit = "HIT", spell_crit = "SCRIT", spell_hit = "SHIT", armor = "ARM", dps = "DPS", ranged_dps = "RDPS", def = "DEF" }
local function Weights(cls)
  local D = FWW_STAT_GEWICHTE
  local f = ns.db and ns.db.gearFilter
  if f and DKEY[f] then return { [DKEY[f]] = 1 } end
  local d = type(D) == "table" and D[cls]
  if type(d) == "table" then
    local w = {}
    for k, v in pairs(d) do if DKEY[k] and type(v) == "number" then w[DKEY[k]] = v end end
    w.OFF = type(d.offhand) == "number" and d.offhand or nil
    return w
  end
  return W[cls] or W.WARRIOR
end
ns.GearWeights = Weights
-- Filter Liste fuers Fenster: { {key, code} } aus der Daten Datei
function ns.GearFilters()
  local out = {}
  local f = type(FWW_STAT_GEWICHTE) == "table" and FWW_STAT_GEWICHTE.filter
  for k, code in pairs(type(f) == "table" and f or {}) do if DKEY[code] then out[#out + 1] = { key = k, code = code } end end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end
-- hoechste Ruestungsart: 1 Stoff, 2 Leder, 3 Kette, 4 Platte
local function MaxArmor(cls, L)
  if cls == "WARRIOR" or cls == "PALADIN" then return L >= 40 and 4 or 3 end
  if cls == "HUNTER" or cls == "SHAMAN" then return L >= 40 and 3 or 2 end
  if cls == "ROGUE" or cls == "DRUID" then return 2 end
  return 1
end
local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
  INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
}

-- Waffen, die die Klasse tragen kann (Classic, Untertyp der Waffe)
local WEAPONS = {
  WARRIOR = { [0]=1, [1]=1, [2]=1, [3]=1, [4]=1, [5]=1, [6]=1, [7]=1, [8]=1, [10]=1, [13]=1, [15]=1, [16]=1, [18]=1 },
  PALADIN = { [0]=1, [1]=1, [4]=1, [5]=1, [6]=1, [7]=1, [8]=1 },
  HUNTER  = { [0]=1, [1]=1, [2]=1, [3]=1, [6]=1, [7]=1, [8]=1, [10]=1, [13]=1, [15]=1, [16]=1, [18]=1 },
  ROGUE   = { [2]=1, [3]=1, [4]=1, [7]=1, [13]=1, [15]=1, [16]=1, [18]=1 },
  PRIEST  = { [4]=1, [10]=1, [15]=1, [19]=1 },
  SHAMAN  = { [0]=1, [1]=1, [4]=1, [5]=1, [10]=1, [13]=1, [15]=1 },
  MAGE    = { [7]=1, [10]=1, [15]=1, [19]=1 },
  WARLOCK = { [7]=1, [10]=1, [15]=1, [19]=1 },
  DRUID   = { [4]=1, [5]=1, [10]=1, [13]=1, [15]=1 },
}

local function Score(link)
  if not link then return 0, nil end
  local _, cls = UnitClass("player")
  local w = Weights(cls)
  local stats = ns.Api.GetItemStats and ns.Api.GetItemStats(link) or {}
  local s = 0
  local _, _, _, _, _, _, _, _, loc, _, _, classID, subID = ns.Api.GetItemInfo(link)
  for k, v in pairs(stats) do
    local key = STAT[k]
    if key == "DPS" and (loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT" or loc == "INVTYPE_THROWN") and w.RDPS then key = "RDPS" end
    if key and w[key] then
      local f = (key == "DPS" and loc == "INVTYPE_WEAPONOFFHAND" and w.OFF) or 1
      s = s + v * w[key] * f
    end
  end
  -- Ruestung, die du nicht tragen kannst oder die schwaecher ist als deine
  if classID == 4 and subID and subID >= 1 and subID <= 4 then
    local mx = MaxArmor(cls, UnitLevel("player"))
    if subID > mx then return -1, loc end
    if subID < mx and loc ~= "INVTYPE_CLOAK" then s = s * 0.85 end
  end
  if classID == 4 and subID == 6 and not (cls == "WARRIOR" or cls == "PALADIN" or cls == "SHAMAN") then return -1, loc end
  if classID == 2 and subID and WEAPONS[cls] and not WEAPONS[cls][subID] then return -1, loc end
  return s, loc
end

local function Equipped(slot)
  local l = GetInventoryItemLink and GetInventoryItemLink("player", slot)
  return (Score(l))
end

-- Zweihaender in der Haupthand? Beidhaendig kaempfen gelernt?
local function MainIs2H()
  local l = GetInventoryItemLink and GetInventoryItemLink("player", 16)
  local eq = l and select(9, ns.Api.GetItemInfo(l))
  return eq == "INVTYPE_2HWEAPON"
end
local function CanDW()
  if CanDualWield then local ok, v = pcall(CanDualWield); if ok and v ~= nil then return v and true or false end end
  return IsSpellKnown and IsSpellKnown(674) or false
end

-- Gewinn fuer ein Teil mit Wertung s und Slot Typ loc gegen das Angelegte (nil: kein Upgrade moeglich)
local function SlotGain(s, loc)
  local slots = loc and SLOTS[loc]
  if not (s and s >= 0 and slots) then return nil end
  if loc == "INVTYPE_2HWEAPON" then
    return s - (Equipped(16) + math.max(0, Equipped(17))), 16
  end
  local two = MainIs2H()
  if loc == "INVTYPE_WEAPON" then
    -- Einhand: mit Zweihaender oder ohne Beidhaendig nur gegen die Haupthand
    if two or not CanDW() then return s - Equipped(16), 16 end
  elseif loc == "INVTYPE_WEAPONMAINHAND" then
    return s - Equipped(16), 16
  elseif loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_WEAPONOFFHAND" then
    -- Nebenhand geht nicht neben einem Zweihaender, Nebenhand Waffen nur mit Beidhaendig
    if two then return nil end
    if loc == "INVTYPE_WEAPONOFFHAND" and not CanDW() then return nil end
  end
  local worst, ws
  for _, sl in ipairs(slots) do local e = Equipped(sl); if not worst or e < worst then worst, ws = e, sl end end
  return s - (worst or 0), ws
end
-- leerer Platz: ein Teil dort bringt mehr als nur die Zahl (gar nichts an ist schlecht), darum bevorzugen
local function SlotGainEmptyFirst(s, loc)
  local g, sl = SlotGain(s, loc)
  if g and sl and GetInventoryItemLink then
    local empty = not GetInventoryItemLink("player", sl)
    if loc == "INVTYPE_2HWEAPON" then empty = empty and not GetInventoryItemLink("player", 17) end
    if empty and g > 0 then return g * 1.3, sl, true end
  end
  return g, sl, false
end
ns.SlotGain = SlotGainEmptyFirst

-- Verbesserung gegenueber dem angelegten Teil: Gewinn (Wertung), Slot Typ, Nummer des schlechtesten Slots
function ns.UpgradeGain(link)
  local s, loc = Score(link)
  -- Waffenfertigkeit nicht gelernt und Aehnliches: kein Upgrade
  if s and s >= 0 and ns.LinkUsable and not ns.LinkUsable(link) then return nil, loc end
  local g, sl, empty = SlotGainEmptyFirst(s, loc)
  if not g then return nil, loc end
  return g, loc, sl, empty
end
ns.ItemScore = Score

-- kannst du das Teil wirklich tragen? Im Tooltip steht dann nichts in Rot (Waffenfertigkeit fehlt,
-- Ruestungsart, Level, Klasse). Das ist genauer als jede eigene Liste.
local scan
local minLvlPat = ITEM_MIN_LEVEL and ("^" .. ITEM_MIN_LEVEL:gsub("%%d", "%%d+") .. "$")
local function RedLine(tip, skipLevel)
  for k = 2, tip:NumLines() do
    for _, side in ipairs({ "Left", "Right" }) do
      local fs = _G["ForeverWegweiserScanTipText" .. side .. k]
      local txt = fs and fs:IsShown() and fs:GetText()
      if txt then
        local r, g, b = fs:GetTextColor()
        if r and r > 0.9 and g < 0.2 and b < 0.2 and not (skipLevel and minLvlPat and txt:find(minLvlPat)) then return true end
      end
    end
  end
  return false
end
-- fuer geplante Belohnungen (Seite Ausruestung): Level spaeter ist ok, alles andere Rote nicht
function ns.LinkUsable(link)
  if not (link and CreateFrame) then return true end
  if not scan then
    scan = CreateFrame("GameTooltip", "ForeverWegweiserScanTip", UIParent, "GameTooltipTemplate")
  end
  scan:SetOwner(UIParent, "ANCHOR_NONE")
  scan:ClearLines()
  if not pcall(scan.SetHyperlink, scan, link) then return true end
  return not RedLine(scan, true)
end
local function UsableChoice(i)
  if not CreateFrame then return true end
  if not scan then
    scan = CreateFrame("GameTooltip", "ForeverWegweiserScanTip", UIParent, "GameTooltipTemplate")
    scan:SetOwner(UIParent, "ANCHOR_NONE")
  end
  scan:ClearLines()
  scan:SetOwner(UIParent, "ANCHOR_NONE")
  local ok = pcall(scan.SetQuestItem, scan, "choice", i)
  if not ok then return true end
  return not RedLine(scan, false)
end

-- beste Belohnung: Verbesserung gegenueber dem angelegten Teil (nur was du tragen kannst), sonst die teuerste zum Verkaufen
-- 19.31 (Saschas Runde: als Jaeger Level 2 und 5 Kette vorgeschlagen, die Handschuhe waeren besser gewesen): ein Teil fuer
-- einen leeren Platz zaehlt als Verbesserung, auch mit wenig Werten (bei Level 5 haben Handschuhe oft nur Ruestung).
-- Nur was du jetzt tragen kannst (Ruestungsart: Jaeger und Schamane Kette ab 40, Krieger und Paladin Platte ab 40).
-- Zum Verkaufen zuerst ein Teil, das du tragen kannst, wenn es gleich viel bringt. Jede Wahl kommt ins Test Log
local ARMOR_NAME = { [1] = "Stoff", [2] = "Leder", [3] = "Kette", [4] = "Platte", [6] = "Schild" }
local function ArmorOf(link)
  local _, _, _, _, _, _, _, _, loc, _, _, classID, subID = ns.Api.GetItemInfo(link)
  if classID == 4 then return ARMOR_NAME[subID] or ("Art " .. tostring(subID)), loc end
  if classID == 2 then return "Waffe", loc end
  return "anderes", loc
end
function ns.BestReward()
  local n = GetNumQuestChoices and GetNumQuestChoices() or 0
  if n <= 1 then return end
  local best, bestGain, bestSell, sellIdx
  local info = {}
  for i = 1, n do
    local link = GetQuestItemLink and GetQuestItemLink("choice", i)
    if link then
      local s, loc = Score(link)
      local gain, _, empty = SlotGainEmptyFirst(s, loc)
      local use = s and s >= 0 and UsableChoice(i)
      local ok = gain and use and (gain > 0.5 or (empty and gain > 0))
      if ok and (not bestGain or gain > bestGain) then best, bestGain = i, gain end
      local price = select(11, ns.Api.GetItemInfo(link)) or 0
      if not bestSell or price > bestSell or (price == bestSell and use) then bestSell, sellIdx = price, i end
      local art = ArmorOf(link)
      info[#info + 1] = ("%d %s (%s, Wertung %.1f, Gewinn %s%s%s)"):format(i, (ns.Api.GetItemInfo(link)) or "?", art, s or 0,
        gain and ("%.1f"):format(gain) or "-", empty and ", Platz leer" or "", use and "" or ", kann nicht tragen")
    end
  end
  if ns.TestLog then
    local qid = GetQuestID and GetQuestID() or 0
    ns.TestLog("BELOHNUNG", ("Quest %d: %s, vorgeschlagen %s | %s"):format(qid or 0, best and "Verbesserung" or "zum Verkaufen",
      tostring(best or sellIdx), table.concat(info, "; ")))
  end
  if best then return best, "upgrade", bestGain end
  return sellIdx, "sell", bestSell
end

local glow
-- Rahmen um die beste Belohnung: gruen mit kleinem Pfeil = Verbesserung, gold mit Muenze = teuerste zum Verkaufen
local ARROW_ELV = { "Interface\\AddOns\\ElvUI\\Core\\Media\\Textures\\ArrowUp", "Interface\\AddOns\\ElvUI\\Media\\Textures\\ArrowUp" }
local function SetArrow(tex)
  tex:SetTexCoord(0, 1, 0, 1)
  tex:SetDesaturated(false)
  if ns.T and ns.T.IsElv and ns.T.IsElv() then
    for _, f in ipairs(ARROW_ELV) do
      if tex:SetTexture(f) ~= false then tex:SetVertexColor(0.25, 1, 0.3, 1); return end
    end
  end
  -- Classic: der kleine Pfeil aus dem Spiel, gruen eingefaerbt
  tex:SetTexture("Interface\\Buttons\\Arrow-Up-Up")
  tex:SetTexCoord(0, 1, 0, 1)
  tex:SetDesaturated(true)
  tex:SetVertexColor(0.3, 1, 0.3, 1)
end
local function Highlight(i, kind)
  local btn = _G["QuestInfoRewardsFrameQuestInfoItem" .. i] or _G["QuestInfoItem" .. i]
  if not btn then return end
  if not glow then
    glow = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if glow.SetBackdrop then
      glow:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
    end
    glow.badge = glow:CreateTexture(nil, "OVERLAY", nil, 7)
    glow.badgeBg = glow:CreateTexture(nil, "OVERLAY", nil, 6)
    glow.badgeBg:SetColorTexture(0, 0, 0, 0.75)
  end
  local up = kind == "upgrade"
  if glow.SetBackdropBorderColor then
    if up then glow:SetBackdropBorderColor(0.25, 1, 0.25, 1) else glow:SetBackdropBorderColor(1, 0.8, 0.15, 1) end
  end
  glow:SetParent(btn)
  glow:ClearAllPoints()
  glow:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
  glow:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
  glow:SetFrameLevel(btn:GetFrameLevel() + 5)
  -- Abzeichen oben rechts am Symbol der Belohnung
  local icon = btn.Icon or _G[(btn:GetName() or "") .. "IconTexture"] or btn
  local b, bg = glow.badge, glow.badgeBg
  b:ClearAllPoints()
  b:SetSize(14, 14)
  b:SetPoint("TOPRIGHT", icon, "TOPRIGHT", 3, 3)
  if up then
    SetArrow(b)
  elseif not (ns.T and ns.T.PinTex and ns.T.PinTex(b, "gold")) then
    b:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
    b:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
  bg:ClearAllPoints()
  bg:SetPoint("TOPLEFT", b, "TOPLEFT", -1, 1); bg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, -1)
  b:Show(); bg:Show()
  glow:Show()
end

------------------------------------------------------------
-- Events
------------------------------------------------------------
local f = CreateFrame("Frame")
ns.RegEv(f, "PLAYER_LOGIN")
ns.RegEv(f, "QUEST_LOG_UPDATE")
ns.RegEv(f, "BAG_UPDATE_DELAYED")
ns.RegEv(f, "MERCHANT_SHOW")
ns.RegEv(f, "MERCHANT_CLOSED")
ns.RegEv(f, "DELETE_ITEM_CONFIRM")
ns.RegEv(f, "QUEST_COMPLETE")
ns.RegEv(f, "QUEST_FINISHED")
f:SetScript("OnEvent", function(_, event, a1)
  if not ns.db then return end
  if event == "PLAYER_LOGIN" then
    C_Timer.After(12, Rebuild)
  elseif event == "QUEST_LOG_UPDATE" then
    Later()
  elseif event == "MERCHANT_SHOW" then
    atMerchant = true
    ns.lastMerchantAt = time()
    Snap()
  elseif event == "MERCHANT_CLOSED" then
    atMerchant = false
  elseif event == "BAG_UPDATE_DELAYED" then
    if atMerchant and ns.db.protectItems ~= false then
      local now = {}
      Bags(function(id) if ns.neededItems[id] then now[id] = (now[id] or 0) + 1 end end)
      for id, n in pairs(snapshot) do
        if (now[id] or 0) < n then
          local name = ns.Api.GetItemInfo(id) or (TR"Item " .. id)
          Warn((TR"Achtung: %s verkauft, %s. Beim Händler unter Rückkauf zurückholen!"):format(name, ns.neededItems[id]))
        end
      end
      snapshot = now
    else
      Later()
    end
  elseif event == "DELETE_ITEM_CONFIRM" then
    local why = a1 and neededNames[a1]
    if why and ns.db.protectItems ~= false then Warn((TR"Achtung: %s wird gebraucht, %s. Wirklich löschen?"):format(a1, why)) end
  elseif event == "QUEST_FINISHED" then
    if glow then glow:Hide() end
  elseif event == "QUEST_COMPLETE" then
    if ns.db.gearHints == false then return end
    C_Timer.After(0.3, function()
      local i, kind, v = ns.BestReward()
      if not i then return end
      local link = GetQuestItemLink("choice", i)
      if kind == "upgrade" then
        ns.Print((TR"Belohnung: nimm %s, besser für dich (+%d Punkte)"):format(link or (TR"Nummer " .. i), math.floor(v + 0.5)))
      else
        ns.Print((TR"Belohnung: keine Verbesserung dabei, %s bringt beim Händler am meisten (%s)"):format(link or (TR"Nummer " .. i), ns.Money and ns.Money(v) or v))
      end
      Highlight(i, kind)
    end)
  end
end)

-- freie Taschenplaetze (nur normale Taschen)
function ns.FreeSlots()
  local fn = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  if not fn then return 99 end
  local free = 0
  for bag = 0, 4 do
    local n, typ = fn(bag)
    if n and (typ == nil or typ == 0) then free = free + n end
  end
  return free
end

-- alle Taschenplaetze (nur normale Taschen)
-- Wie schnell fuellen sich die Taschen? Belegte Plaetze pro Kill, aus deinen eigenen Kills gelernt
-- (Plaetze, die nach einem Kill neu belegt sind, solange kein Haendler offen ist). Ohne Messung: auf
-- tiefen Level fast jeder zweite Kill ein neuer Platz (Troll Krieger: Taschen schon auf Level 3 voll)
local bagFree, bagVendor
function ns.BagKill()
  local db = ns.db
  if not db then return end
  local b = db.bagLearn or { k = 0, u = 0 }
  db.bagLearn = b
  b.k = b.k + 1
  -- belegt seit dem letzten Kill (kurz danach gemessen, nach dem Pluendern)
  local before = bagFree or ns.FreeSlots()
  C_Timer.After(4, function()
    if bagVendor then bagFree = ns.FreeSlots(); return end
    local now = ns.FreeSlots()
    if now < before then b.u = b.u + (before - now) end
    bagFree = now
    -- nur die letzten ca 200 Kills zaehlen
    if b.k > 200 then b.k, b.u = b.k / 2, b.u / 2 end
  end)
end
do
  local vf = CreateFrame("Frame")
  ns.RegEv(vf, "MERCHANT_SHOW"); ns.RegEv(vf, "MERCHANT_CLOSED"); ns.RegEv(vf, "BAG_UPDATE")
  vf:SetScript("OnEvent", function(_, e)
    if e == "MERCHANT_SHOW" then bagVendor = true
    elseif e == "MERCHANT_CLOSED" then bagVendor = false; bagFree = ns.FreeSlots and ns.FreeSlots() or nil
    elseif bagVendor then bagFree = nil end
  end)
end
function ns.BagRate(L)
  local b = ns.db and ns.db.bagLearn
  if b and b.k >= 20 then return math.max(0.15, math.min(1.2, b.u / b.k)) end
  L = L or UnitLevel("player") or 1
  if L < 10 then return 0.5 elseif L < 30 then return 0.42 end
  return 0.36
end

function ns.TotalSlots()
  local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local ff = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  if not fn then return nil end
  local n = 0
  for bag = 0, 4 do
    local _, typ
    if ff then _, typ = ff(bag) end
    if typ == nil or typ == 0 then n = n + (fn(bag) or 0) end
  end
  return n
end

-- Taschen fast voll: nie neu rechnen. Liegt ein Haendler direkt am Weg zum naechsten Ziel (kaum Umweg), kommt er
-- als Schritt dazu. Sonst nur ein Hinweis: jeder entscheidet selbst (Menue Haendler fuegt ihn ein).
-- 1.2a (P44): ab so wenigen freien Plaetzen kommt der Haendler Hinweis
ns.BAG_HINT_FREE = 3
do
  local last = -1000
  -- 1.4j (M13 Teil 2, Pr CHAT_DOPPELT: "Taschen fast voll" mehrfach in 10 Min): der Hinweis kommt einmal je Taschen Stand,
  -- wieder erst, wenn die Taschen dazwischen geleert waren oder ns.BAG_HINT_AGAIN_S vorbei sind
  ns.BAG_HINT_AGAIN_S = 900
  local armed = true
  local bf = CreateFrame("Frame")
  ns.RegEv(bf, "BAG_UPDATE_DELAYED")
  bf:SetScript("OnEvent", function()
    local db = ns.db
    if not (db and db.bagPlan ~= false and db.optMode and db.opt and db.opt.steps) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    local free = ns.FreeSlots()
    if free > ns.BAG_HINT_FREE then armed = true; return end
    if not armed and GetTime() - last < ns.BAG_HINT_AGAIN_S then return end
    -- kommt in den naechsten 3 Schritten schon ein Haendler?
    local opt = db.opt
    for i = opt.idx or 1, math.min(#opt.steps, (opt.idx or 1) + 3) do
      for _, a in ipairs(opt.steps[i].acts or {}) do if a.k == "V" then return end end
    end
    last, armed = GetTime(), false
    local map = ns.PlayerMap and ns.PlayerMap()
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    local v, dv
    if pos and ns.NearestSvc then
      local px, py = pos:GetXY()
      v, dv = ns.NearestSvc("vendor", map, px, py, true)
      -- Umweg: zum Haendler und von dort zum naechsten Ziel, gegen direkt zum Ziel
      local st = opt.steps[opt.idx or 1]
      if v and st and st.map and ns.WorldDist and not (ns.OptSpecial and ns.OptSpecial(opt)) then
        local direct = ns.WorldDist({ map, px, py }, { st.map, st.x, st.y })
        local via = ns.WorldDist({ v.map, v.x, v.y }, { st.map, st.x, st.y })
        if direct and via and dv and (dv + via - direct) <= 80 then
          -- 1.2a (P44): nur als Hinweis Schritt (Mini Fenster mit Knopf Ueberspringen), nicht fest in der Route
          if ns.OptInsertService then ns.OptInsertService("vendor", TR"Taschen fast voll: Händler am Weg (nur Hinweis)") end
          return
        end
      end
    end
    if v then
      ns.Print((TR"Taschen fast voll. Nächster Händler: %s, ca %d Yards. Im Menü auf Händler klicken, dann kommt er als Schritt dazu."):format(v.name or "?", math.floor(dv or 0)))
    else
      ns.Print(TR"Taschen fast voll. Beim nächsten Händler verkaufen.")
    end
  end)
end

------------------------------------------------------------
-- Vorraete: Essen, Wasser, Munition
------------------------------------------------------------
local MANA = { PRIEST = true, MAGE = true, WARLOCK = true, DRUID = true, SHAMAN = true, PALADIN = true, HUNTER = true }
function ns.SupplyNeeds()
  local db = ns.db
  if not db or db.supplyPlan == false then return nil end
  local food, water = 0, 0
  local info = (C_Container and C_Container.GetContainerItemInfo) or nil
  Bags(function(id, bag, slot)
    local _, _, _, _, _, _, _, _, _, _, _, classID, subID = ns.Api.GetItemInfo(id)
    if classID == 0 and subID == 5 then
      local count = 1
      if info then
        local t = info(bag, slot)
        count = (type(t) == "table" and t.stackCount) or 1
      elseif ns.Api.GetContainerItemInfo then
        local _, c = ns.Api.GetContainerItemInfo(bag, slot)
        count = c or 1
      end
      local spell = ns.Api.GetItemSpell and ns.Api.GetItemSpell(id) or ""
      if spell:find("Trinken") or spell:find("Drink") then water = water + count else food = food + count end
    end
  end)
  local _, cls = UnitClass("player")
  local L = UnitLevel("player")
  local need, parts = {}, {}
  if L >= 5 and food < 5 then need.food = true; table.insert(parts, TR"Essen") end
  if L >= 5 and MANA[cls] and water < 5 then need.water = true; table.insert(parts, TR"Wasser") end
  if cls == "HUNTER" and GetInventoryItemCount then
    local ammo = GetInventoryItemCount("player", 0) or 0
    if ammo < 200 then need.ammo = true; table.insert(parts, TR"Munition") end
  end
  if #parts == 0 then return nil end
  need.text = table.concat(parts, ", ")
  return need
end

------------------------------------------------------------
-- Waffenfertigkeit: neue Waffe noch schwach geskillt?
------------------------------------------------------------
local warned = {}
local function CheckWeapon()
  if not (ns.db and ns.db.weaponHint ~= false and GetSkillLineInfo and GetNumSkillLines) then return end
  local link = GetInventoryItemLink and GetInventoryItemLink("player", 16)
  if not link then return end
  local _, _, _, _, _, _, sub = ns.Api.GetItemInfo(link)
  if type(sub) ~= "string" then return end
  local want = sub:lower()
  -- erst genau gleich ("Zweihandschwerter" nicht als "Schwerter" erkennen), dann Teilstring
  local exact = false
  for i = 1, GetNumSkillLines() do
    local name, header = GetSkillLineInfo(i)
    if not header and name and name:lower() == want then exact = true; break end
  end
  for i = 1, GetNumSkillLines() do
    local name, header, _, rank, _, _, max = GetSkillLineInfo(i)
    if not header and name and rank and max and max > 1 then
      local n = name:lower()
      if n == want or (not exact and (want:find(n, 1, true) or n:find(want, 1, true))) then
        if rank < max - 25 then
          local key = link .. rank
          if not warned[link] or warned[link] < rank - 20 then
            warned[link] = rank
            ns.Print((TR"|cffffd100Waffenfertigkeit:|r %s erst %d von %d. An leichten Mobs (grau oder grün) hochziehen, bevor es schwer wird."):format(name, rank, max))
          end
        end
        return
      end
    end
  end
end
local wf = CreateFrame("Frame")
ns.RegEv(wf, "PLAYER_EQUIPMENT_CHANGED")
ns.RegEv(wf, "PLAYER_LEVEL_UP")
ns.RegEv(wf, "PLAYER_LOGIN")
wf:SetScript("OnEvent", function() C_Timer.After(3, CheckWeapon) end)

------------------------------------------------------------
-- Einkaufsliste: Quest Items, die nirgends droppen (Handwerk, Haendler, Auktionshaus)
-- Kommt im Chat, sobald du in einer Hauptstadt bist, und mit /klg einkaufen
------------------------------------------------------------
local CITIES = { [1454] = true, [1456] = true, [1458] = true, [1453] = true, [1455] = true, [1457] = true }

function ns.ShoppingList()
  local qdb = QDB()
  if not qdb then return {} end
  local out, seen = {}, {}
  local function NI(id, k) if not qdb.QueryNPCSingle then return end local ok, v = pcall(qdb.QueryNPCSingle, id, k); if ok then return v end end
  local function Add(item, name, need, quest, qid, step)
    if not item or seen[item .. quest] then return end
    seen[item .. quest] = true
    local drops = QI(qdb, item, "npcDrops")
    local odrops = QI(qdb, item, "objectDrops")
    if (type(drops) == "table" and #drops > 0) or (type(odrops) == "table" and #odrops > 0) then return end
    local have = (ns.Api.GetItemCount and ns.Api.GetItemCount(item)) or 0
    if need and have >= need then return end
    local vend = QI(qdb, item, "vendors")
    local where = TR"im Auktionshaus oder herstellen"
    if type(vend) == "table" and vend[1] then
      where = TR"beim Händler " .. (NI(vend[1], "name") or "?")
    end
    table.insert(out, { item = item, name = name or ns.Api.GetItemInfo(item) or (TR"Item " .. item), need = need, have = have, quest = quest, where = where,
      qid = qid, step = step, ah = not (type(vend) == "table" and vend[1]) })
  end
  -- Quests im Log
  for qid, p in pairs(ns.logProgress or {}) do
    local objs = QQ(qdb, qid, "objectives")
    for _, c in ipairs(type(objs) == "table" and objs[3] or {}) do
      local nm = QI(qdb, c[1], "name")
      local need
      for _, o in ipairs(p.objs or {}) do
        if nm and o.text and o.text:find(nm, 1, true) then
          local a, b = o.text:match("(%d+)%s*/%s*(%d+)")
          if b then need = tonumber(b) end
        end
      end
      Add(c[1], nm, need, p.title or (TR"Quest " .. qid), qid, 0)
    end
  end
  -- Quests, die die Route noch annehmen will
  local opt = ns.db and ns.db.opt
  if opt and opt.steps then
    for k = opt.idx or 1, #opt.steps do
      for _, a in ipairs(opt.steps[k].acts) do
        -- buy ist bei Quests eine Liste, beim Haendler Halt nur ein Text ("Essen, Wasser")
        if type(a.buy) == "table" then
          for _, b in ipairs(a.buy) do if type(b) == "table" then Add(b.item, b.name, nil, a.quest or "?", a.qid, k - (opt.idx or 1)) end end
        end
      end
    end
  end
  return out
end

function ns.PrintShopping(quiet)
  local list = ns.ShoppingList()
  if #list == 0 then
    if not quiet then ns.Print(TR"Einkaufsliste: nichts nötig, alle Quest Items kommen von Mobs oder Objekten.") end
    return
  end
  ns.Print(TR"|cffffd100Einkaufsliste für deine Quests:|r")
  for _, e in ipairs(list) do
    local cnt = e.need and (" " .. math.max(0, e.need - e.have) .. "x") or ""
    ns.Print((TR"  %s%s für %s: %s"):format(e.name, cnt, e.quest, e.where))
  end
end

-- 17.9: pro Stadt hoechstens alle 30 Min, und rein und raus aus einem Dungeon zaehlt nicht als neue Stadt
-- (Dungeon Test: Ragefire, Verlies, Ruinen von Lordaeron haben den Eingang in der Stadt, nach jedem Wipe kam die Liste)
local lastCity
local cityAt = {}
local cf = CreateFrame("Frame")
ns.RegEv(cf, "ZONE_CHANGED_NEW_AREA")
ns.RegEv(cf, "ZONE_CHANGED")
cf:SetScript("OnEvent", function()
  if not ns.db or ns.db.shopHint ~= true or ns.db.paused then return end   -- 1.5.00030 (A221 a): nicht in der Pause
  C_Timer.After(2, function()
    if ns.InInstance and ns.InInstance() then return end
    local map = ns.PlayerMap and ns.PlayerMap()
    if map and CITIES[map] then
      local now = GetTime and GetTime() or 0
      -- 1.5.00024 (A164, S 18:22): keine Chat Zeilen mehr beim Betreten der Stadt (Hinweis Fenster am Auktionshaus, unten)
      if ns.SHOP_CHAT == true and lastCity ~= map and now - (cityAt[map] or -9999) > 1800 then cityAt[map] = now; ns.PrintShopping(true) end
      lastCity = map
    else
      lastCity = nil
    end
  end)
end)

------------------------------------------------------------
-- 1.5.00024 (A164, S 18:22): Material fuer Quests als Hinweis Fenster statt Chat. Kommt, wenn du nah an einem Auktionshaus
-- bist (bis SHOP.NAH_YD) und die Quest im Log ist oder ihr Schritt in der Route bald kommt (bis SHOP.NAH_STEPS Schritte).
-- Nur Sachen, die kein Haendler hat (Haendler Sachen plant die Route selbst ein). Knopf Auslassen nimmt die Quest raus
-- (wie Quest auslassen, Route ohne sie). Je Item und Quest einmal pro Sitzung. Aus mit db.shopHint = false
------------------------------------------------------------
local SHOP = { TICK_S = 8, NAH_YD = 100, NAH_STEPS = 10 }
ns.SHOP_HINWEIS = SHOP
local shopShown = {}
local shopPop
local function ShopPopup(e)
  local T = ns.T
  local cnt = e.need and math.max(0, e.need - (e.have or 0)) or nil
  local txt = (TR"%s%s für %s: hier im Auktionshaus kaufen oder herstellen lassen. Willst du die Quest nicht machen, lass sie aus."):format(
    e.name or "?", cnt and cnt > 0 and (" x" .. cnt) or "", e.quest or "?")
  if not (T and T.Popup and T.Button) then ns.Print(txt); return end
  if not shopPop then
    shopPop = T.Popup("ForeverWegweiserMaterial", 380, TR"Material für eine Quest")
    shopPop.ok = T.Button(shopPop, TR"Alles klar", 110, 22, true)
    shopPop.ok:SetPoint("BOTTOMRIGHT", -14, 12)
    shopPop.ok:SetScript("OnClick", function() shopPop:Hide() end)
    shopPop.skip = T.Button(shopPop, TR"Auslassen", 110, 22)
    shopPop.skip:SetPoint("RIGHT", shopPop.ok, "LEFT", -8, 0)
  end
  shopPop.body:SetText(txt)
  shopPop.skip:SetShown(e.qid ~= nil and ns.OptDropQuest ~= nil)
  shopPop.skip:SetScript("OnClick", function()
    shopPop:Hide()
    local ok, n = pcall(ns.OptDropQuest, e.qid, "material")
    -- 1.5.00027 (A189 1, S Bild: "Kühlaufsätze setzen sich durch ausgelassen"): Quest Name in Anfuehrung, sonst liest es sich kaputt
    ns.Print((TR"Quest \"%s\" ausgelassen, die Route geht ohne sie weiter."):format(e.quest or "?"))
    if ns.TestLog then ns.TestLog("PLAN", ("Material Hinweis: Quest %s ausgelassen (%s)"):format(tostring(e.qid), tostring(ok and n or n))) end
  end)
  shopPop:SetHeight(math.max(120, (shopPop.body.GetStringHeight and shopPop.body:GetStringHeight() or 60) + 90))
  shopPop:Show()
end
local function ShopCheck()
  -- 1.5.00027 (A189 1, S 04:24: "auf 60 nervt mich das"): Kauf Hinweis Standard aus, an in den Einstellungen (db.shopHint = true)
  if not ns.db or ns.db.shopHint ~= true or not ns.NearestSvc or not ns.WorldDistXY then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if ns.InInstance and ns.InInstance() then return end
  if shopPop and shopPop:IsShown() then return end
  -- 1.5.00030 (S Meldung 21.11. 19:57, A221 a): nicht im Pause Modus
  if ns.db.paused then return end
  local map = ns.PlayerMap and ns.PlayerMap()
  local pos = map and C_Map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return end
  local x, y = pos:GetXY()
  local okA, ah = pcall(ns.NearestSvc, "auction", map, x, y, true)
  if not (okA and type(ah) == "table" and ah.map) then return end
  local d = ns.WorldDistXY(map, x, y, ah.map, ah.x, ah.y)
  if not d or d > SHOP.NAH_YD then return end
  for _, e in ipairs(ns.ShoppingList()) do
    local key = tostring(e.item) .. ":" .. tostring(e.qid or e.quest)
    if e.ah and not shopShown[key] and (e.step or 99) <= SHOP.NAH_STEPS then
      shopShown[key] = true
      ShopPopup(e)
      if ns.TestLog then ns.TestLog("PLAN", ("Material Hinweis am Auktionshaus: %s fuer %s"):format(tostring(e.name), tostring(e.quest))) end
      return
    end
  end
end
local sf = CreateFrame("Frame")
ns.RegEv(sf, "PLAYER_LOGIN")
sf:SetScript("OnEvent", function()
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(SHOP.TICK_S, function() pcall(ShopCheck) end) end
end)
