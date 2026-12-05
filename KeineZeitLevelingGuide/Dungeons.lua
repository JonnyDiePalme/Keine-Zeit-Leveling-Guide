local ADDON, ns = ...
local TR = ns.TR
local UnitLevel = function(u) return ns.UnitLevel(u) end

-- Dungeons: alle Dungeons mit Level, ihre Quests (mit Vorquests und Folgequests)
-- und eine optimale Route: Vorquests und Annehmen, zum Eingang, danach Abgeben.

local QDB, ZDB, QLib, QPlayer
local areaUi = {}

-- Level und deutscher Name (Questie Namen sind englisch)
-- Schlachtzuege (eigener Reiter) mit deutschen Namen
ns.RAID_KEYS = {
  ["Zul'Gurub"] = true, ["Molten Core"] = true, ["Blackwing Lair"] = true, ["Ruins of Ahn'Qiraj"] = true,
  ["Temple of Ahn'Qiraj"] = true, ["Naxxramas"] = true, ["Onyxia's Lair"] = true,
  ["Karazhan"] = true, ["Gruul's Lair"] = true, ["Magtheridon's Lair"] = true, ["Serpentshrine Cavern"] = true,
  ["Tempest Keep"] = true, ["The Eye"] = true, ["Hyjal Summit"] = true, ["Black Temple"] = true, ["Sunwell Plateau"] = true, ["Zul'Aman"] = true,
}
-- 1.5.00026 (A186, S 20:14): Raids gibt es in Forever noch nicht, Reiter grau (CharTab), bis
-- ns.FOREVER_RAIDS bzw ns.FOREVER_BG true ist. Neue Forever Raids nur hier eintragen, ohne Code Umbau:
-- { key = "Name englisch", name = TR"Name deutsch", min = 60, max = 60, map = UiMapId, x = 0.5, y = 0.5, ruf = FraktionsId, schluessel = ItemId }
ns.FOREVER_RAIDS = ns.FOREVER_RAIDS or false
-- S 21.11. 23:10: in Forever gibt es Schlachtfelder, Reiter an
if ns.FOREVER_BG == nil then ns.FOREVER_BG = true end
ns.FOREVER_RAID_DATEN = ns.FOREVER_RAID_DATEN or {}
ns.RAID_NAMES = {
  ["Molten Core"] = TR"Geschmolzener Kern", ["Blackwing Lair"] = TR"Pechschwingenhort", ["Ruins of Ahn'Qiraj"] = "Ruinen von Ahn'Qiraj",
  ["Temple of Ahn'Qiraj"] = "Tempel von Ahn'Qiraj", ["Onyxia's Lair"] = "Onyxias Hort",
}
-- Bilder: Blizzard Dungeon Symbole (Interface\LFGFrame), sonst ein Ersatz
ns.DUNGEON_ICON = {
  ["Ragefire Chasm"] = "RagefireChasm", ["Wailing Caverns"] = "WailingCaverns", ["The Deadmines"] = "Deadmines",
  ["Shadowfang Keep"] = "ShadowfangKeep", ["Blackfathom Deeps"] = "BlackfathomDeeps", ["The Stockade"] = "StormwindStockades",
  ["Gnomeregan"] = "Gnomeregan", ["Razorfen Kraul"] = "RazorfenKraul", ["Scarlet Monastery"] = "ScarletMonastery",
  ["Razorfen Downs"] = "RazorfenDowns", ["Uldaman"] = "Uldaman", ["Zul'Farrak"] = "ZulFarak", ["Maraudon"] = "Maraudon",
  ["The Temple of Atal'Hakkar"] = "SunkenTemple", ["Blackrock Depths"] = "BlackrockDepths", ["Blackrock Spire"] = "BlackrockSpire",
  ["Dire Maul"] = "DireMaul", ["Scholomance"] = "Scholomance", ["Stratholme"] = "Stratholme",
  ["Zul'Gurub"] = "ZulGurub", ["Molten Core"] = "MoltenCore", ["Blackwing Lair"] = "BlackwingLair", ["Ruins of Ahn'Qiraj"] = "AQRuins",
  ["Temple of Ahn'Qiraj"] = "AQTemple", ["Naxxramas"] = "Naxxramas", ["Onyxia's Lair"] = "OnyxiasLair",
}
ns.BG_ICON = {
  ["Warsong Gulch"] = "Interface\\Icons\\INV_Misc_Rune_07", ["Arathi Basin"] = "Interface\\Icons\\INV_Jewelry_Amulet_07",
  ["Alterac Valley"] = "Interface\\Icons\\INV_Jewelry_Necklace_21",
}
function ns.DungeonIcon(d)
  if not d then return "Interface\\Icons\\INV_Misc_Key_03", false end
  if d.pvp then return ns.BG_ICON[d.key] or "Interface\\Icons\\INV_BannerPVP_02", false end
  local n = ns.DUNGEON_ICON[d.key]
  if n then return "Interface\\LFGFrame\\LFGIcon-" .. n, true end
  return d.raid and "Interface\\Icons\\INV_Misc_Head_Dragon_01" or "Interface\\Icons\\INV_Misc_Key_03", false
end
-- Bild setzen, mit Ersatz falls das Spiel die Datei nicht hat
function ns.SetDungeonIcon(tex, d)
  local path, lfg = ns.DungeonIcon(d)
  local ok = tex:SetTexture(path)
  if ok == false then tex:SetTexture(d and d.raid and "Interface\\Icons\\INV_Misc_Head_Dragon_01" or "Interface\\Icons\\INV_Misc_Key_03"); lfg = false end
  if lfg then tex:SetTexCoord(0, 1, 0, 1) else tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
end

-- Grosse Bilder wie im Dungeon Journal: Ladebildschirme aus dem Spiel, mehrere Namen probieren
local LS = "Interface\\Glues\\LoadingScreens\\"
local DJ = "Interface\\AddOns\\ForeverDungeonJournal\\Media\\"
local ART = {
  ["Ragefire Chasm"] = { "LoadScreenRagefireChasm" }, ["Wailing Caverns"] = { "LoadScreenWailingCaverns" },
  ["The Deadmines"] = { "LoadScreenDeadmines" }, ["Shadowfang Keep"] = { "LoadScreenShadowFangKeep" },
  ["Blackfathom Deeps"] = { "LoadScreenBlackFathomDeeps" }, ["The Stockade"] = { 131870, "LoadScreenStormwindStockade" },
  ["Gnomeregan"] = { "LoadScreenGnomeregan" }, ["Razorfen Kraul"] = { 131865, "LoadScreenRazorfenKraul" },
  ["Scarlet Monastery"] = { "LoadScreenMonastery", "LoadScreenScarletMonastery" }, ["Razorfen Downs"] = { "LoadScreenRazorfenDowns" },
  ["Uldaman"] = { "LoadScreenUldaman" }, ["Zul'Farrak"] = { "LoadScreenZulFarrak" }, ["Maraudon"] = { "LoadScreenMaraudon" },
  ["The Temple of Atal'Hakkar"] = { "LoadScreenSunkenTemple" }, ["Blackrock Depths"] = { "LoadScreenBlackrockDepths" },
  ["Blackrock Spire"] = { "LoadScreenBlackrockSpire" }, ["Dire Maul"] = { "LoadScreenDireMaul" },
  ["Scholomance"] = { "LoadScreenScholomance" }, ["Stratholme"] = { "LoadScreenStrathome", "LoadScreenStratholme" },
  ["Excavation Site: Wetlands"] = { 7963777 }, ["City of Dalaran"] = { 7963775 },
  ["Molten Core"] = { "LoadScreenMoltenCore" }, ["Blackwing Lair"] = { "LoadScreenBlackwingLair" },
  ["Zul'Gurub"] = { "LoadScreenZulGurub" }, ["Onyxia's Lair"] = { "LoadScreenOnyxia", "LoadScreenOnyxiasLair" },
  ["Ruins of Ahn'Qiraj"] = { "LoadScreenAhnQiraj", "LoadScreenAQ20" },
  ["Temple of Ahn'Qiraj"] = { "LoadScreenAhnQiraj", "LoadScreenAQ40" },
  ["Naxxramas"] = { "LoadScreenNaxxramas" },
  ["Warsong Gulch"] = { "LoadScreenWarsongGulch" }, ["Arathi Basin"] = { "LoadScreenArathiBasin" },
  ["Alterac Valley"] = { "LoadScreenAlteracValley", "LoadScreenPvPBattleground" },
  -- Kontinente (Journal Stil: Bilder fuer Leveln, Reisen usw.)
  ["Kalimdor"] = { "LoadScreenKalimdor", "LoadScreenKalimdorClassic" },
  ["Eastern Kingdoms"] = { "LoadScreenEasternKingdom", "LoadScreenEasternKingdoms", "LoadScreenEasternKingdomClassic" },
}
local artCache = {}
local function HasDJ()
  local info = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
  if not info then return false end
  local ok, name = pcall(info, "ForeverDungeonJournal")
  return ok and name ~= nil
end
local function ResolveArt(key)
  if artCache[key] ~= nil then return artCache[key] end
  local found = false
  for _, c in ipairs(ART[key] or {}) do
    if type(c) == "number" then found = c; break end
    if c:find("^Interface\\AddOns") then
      if HasDJ() then found = c; break end
    else
      local path = LS .. c
      if GetFileIDFromPath then
        local ok, id = pcall(GetFileIDFromPath, path)
        if ok and type(id) == "number" and id > 0 then found = id; break end
      else
        found = path; break
      end
    end
  end
  -- sonst der Hintergrund aus dem Gruppensucher
  if not found and ns.DUNGEON_ICON[key] and GetFileIDFromPath then
    local ok, id = pcall(GetFileIDFromPath, "Interface\\LFGFrame\\UI-LFG-BACKGROUND-" .. ns.DUNGEON_ICON[key])
    if ok and type(id) == "number" and id > 0 then found = id end
  end
  artCache[key] = found
  return found
end
-- Bild setzen: Ladebildschirm, sonst das kleine Symbol gross mit Stein dahinter
-- Einheitlicher Look fuer alle Dungeon Bilder (Original bleibt, nur beim Anzeigen angepasst):
-- leicht entsaettigt, Farbton passend zur Oberflaeche, Rand und Unterkante dunkler fuer den Text
local function Grad(t, orient, a1, a2)
  t:SetColorTexture(1, 1, 1, 1)
  if CreateColor and pcall(t.SetGradient, t, orient, CreateColor(0, 0, 0, a1), CreateColor(0, 0, 0, a2)) then return end
  if t.SetGradientAlpha then pcall(t.SetGradientAlpha, t, orient, 0, 0, 0, a1, 0, 0, 0, a2); return end
  t:SetColorTexture(0, 0, 0, (a1 + a2) / 2)
end
local function Style(tex, on)
  local f = tex.fwStyle
  if not f then
    if not on then return end
    local p = tex:GetParent()
    if type(p) ~= "table" or not p.CreateTexture then return end
    local layer, sub = tex:GetDrawLayer()
    sub = math.min(7, (tonumber(sub) or 0) + 1)
    f = {}
    for _, k in ipairs({ "bot", "top", "left", "right" }) do
      local t = p:CreateTexture(nil, layer or "ARTWORK", nil, sub)
      f[k] = t
    end
    f.bot:SetPoint("BOTTOMLEFT", tex); f.bot:SetPoint("BOTTOMRIGHT", tex); f.bot:SetPoint("TOP", tex, "CENTER", 0, 0)
    Grad(f.bot, "VERTICAL", 0.8, 0)
    f.top:SetPoint("TOPLEFT", tex); f.top:SetPoint("TOPRIGHT", tex); f.top:SetHeight(18)
    Grad(f.top, "VERTICAL", 0, 0.45)
    f.left:SetPoint("TOPLEFT", tex); f.left:SetPoint("BOTTOMLEFT", tex); f.left:SetWidth(24)
    Grad(f.left, "HORIZONTAL", 0.45, 0)
    f.right:SetPoint("TOPRIGHT", tex); f.right:SetPoint("BOTTOMRIGHT", tex); f.right:SetWidth(24)
    Grad(f.right, "HORIZONTAL", 0, 0.45)
    tex.fwStyle = f
  end
  for _, t in pairs(f) do t:SetShown(on and true or false) end
  if on then
    local elv = ns.T and ns.T.IsElv and ns.T.IsElv()
    if tex.SetDesaturation then tex:SetDesaturation(elv and 0.35 or 0.15) end
    if elv then tex:SetVertexColor(0.86, 0.9, 0.95, 1) else tex:SetVertexColor(1, 0.93, 0.8, 1) end
  elseif tex.SetDesaturation then
    tex:SetDesaturation(0)
  end
end
local function Styled(tex, ok)
  pcall(Style, tex, ok)
  return ok
end

function ns.SetDungeonArt(tex, d, bottomCrop)
  local art = d and ResolveArt(d.key)
  if art and tex:SetTexture(art) ~= false then
    tex:SetTexCoord(0.02, 0.98, 0.22, bottomCrop or 0.82)
    tex:SetVertexColor(1, 1, 1, 1)
    return Styled(tex, true)
  end
  -- Original Ladebildschirm fehlt im Spiel: eigenes Bild, sonst allgemeiner Eingang
  if d and d.key and ns.TestLog and not artCache["log:" .. d.key] then
    artCache["log:" .. d.key] = true
    ns.TestLog("BILD", "kein Ladebildschirm im Spiel fuer " .. d.key)
  end
  -- eigenes Bild: so zuschneiden, dass es zur Flaeche passt (nicht verzerrt)
  local tw, th = tex:GetWidth() or 0, tex:GetHeight() or 0
  local asp = (tw > 4 and th > 4) and tw / th or nil
  if d and not d.pvp and ns.T and ns.T.DungeonArt and ns.T.DungeonArt(tex, d.key, true,  math.min(1, ((bottomCrop or 0.82) - 0.22) / 0.6), asp) then return Styled(tex, true) end
  tex:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock")
  tex:SetTexCoord(0, 1, 0, 0.4)
  tex:SetVertexColor(0.55, 0.55, 0.55, 1)
  return Styled(tex, false)
end

-- 1.4zzo (M54): Quest > Dungeon Schluessel fuer Quests, die Questie einer anderen Zone zuordnet (Pr Abgleich 08:20)
ns.DUNG_EXTRA_Q = {
  [92819] = "The Deadmines", [3765] = "Blackfathom Deeps", [6141] = "Scarlet Monastery",
  [78699] = "Scarlet Monastery", [1394] = "Scarlet Monastery", [707] = "Uldaman", [2769] = "Zul'Farrak", [93404] = "Maraudon",
  [7848] = "Blackrock Depths", [5281] = "Stratholme", [6521] = "Razorfen Kraul", [96395] = "The Hall of Thanes", [96403] = "The Hall of Thanes",
  -- 1.4zzp (Pr ANT 09:55): 1740 gehoert zu Schattenfang und Grotte (Teile aus beiden), 78307 zu Schattenfang
  [1740] = { "Shadowfang Keep", "Blackfathom Deeps" }, [78307] = "Shadowfang Keep",
  -- 1.4zzp (Pr BER 11:16): 95140 Old Fire-Eye auch Schattenfang und Grotte, Horde Strath 5961 Champion of the Banshee Queen
  [95140] = { "The Deadmines", "Shadowfang Keep", "Blackfathom Deeps" }, [5961] = "Stratholme",
}
local INFO = {
  ["Ragefire Chasm"]            = { 13, 18, TR"Flammenschlund" },
  ["Wailing Caverns"]           = { 17, 24, TR"Höhlen des Wehklagens" },
  ["The Deadmines"]             = { 17, 26, TR"Die Todesminen" },
  -- 1.4zzk (M54, Pr BER 02:15): Level der Forever Dungeons an ihre Quests angepasst (Ruinen 21/22, Ausgrabung 28 bis 31),
  -- neu The Hall of Thanes (Quests 15/16, Eingang Eisenschmiede)
  ["The Hall of Thanes"]        = { 13, 19, TR"Hallen der Thane (Forever)", TR"Quests vor Ort: An Ancient Grudge, Important Heirlooms (noch nicht in den Daten)." },
  -- 1.4zzl (M54, Pr BER 03:55 DungeonJournal Abgleich): fehlende Forever Dungeons. Questie kennt ihre Quests nicht (DJ hat nur
  -- Platzhalter, die echten Nummern kommen erst beim Annehmen), darum Feld 4 = Hinweis statt Quest Liste
  ["The Drowned City"]          = { 35, 40, TR"Die Versunkene Stadt (Forever)", TR"Die Quests gibt es vor Ort, sie sind noch nicht in den Daten." },
  ["Krol'dok Stronghold"]       = { 40, 45, TR"Festung Krol'dok (Forever)", TR"Die Quests gibt es vor Ort, sie sind noch nicht in den Daten." },
  ["Alcaz Prison"]              = { 48, 53, TR"Gefängnis von Alcaz (Forever)", TR"Quests vor Ort: Commander Folkar im Gefängnis, Sergeant Ulka auf der Insel." },
  ["Blackmaw Hold"]             = { 55, 60, TR"Die Schwarzschlundfeste (Forever)", TR"Die Quests gibt es vor Ort, sie sind noch nicht in den Daten." },
  ["Shaper's Terrace"]          = { 58, 60, TR"Die Terrasse des Formers (Forever)", TR"Die Quests gibt es vor Ort, sie sind noch nicht in den Daten." },
  ["Ruins of Lordaeron"]        = { 18, 24, TR"Ruinen von Lordaeron (Forever)" },
  ["Shadowfang Keep"]           = { 22, 30, TR"Burg Schattenfang" },
  ["Blackfathom Deeps"]         = { 24, 32, TR"Tiefschwarze Grotte" },
  ["The Stockade"]              = { 24, 32, TR"Das Verlies" },
  ["Excavation Site: Wetlands"] = { 26, 32, TR"Ausgrabung Sumpfland (Forever)" },
  ["City of Dalaran"]           = { 28, 33, TR"Stadt Dalaran (Forever)" },
  ["Gnomeregan"]                = { 29, 38, "Gnomeregan" },
  ["Razorfen Kraul"]            = { 29, 38, TR"Kral der Klingenhauer" },
  ["Scarlet Monastery"]         = { 26, 45, TR"Scharlachrotes Kloster" },
  ["Razorfen Downs"]            = { 37, 46, TR"Hügel der Klingenhauer" },
  ["Uldaman"]                   = { 41, 51, "Uldaman" },
  ["Zul'Farrak"]                = { 44, 54, "Zul'Farrak" },
  ["Maraudon"]                  = { 46, 55, "Maraudon" },
  ["The Temple of Atal'Hakkar"] = { 50, 56, "Tempel von Atal'Hakkar" },
  ["Blackrock Depths"]          = { 52, 60, TR"Schwarzfelstiefen" },
  ["Blackrock Spire"]           = { 55, 60, TR"Schwarzfelsspitze" },
  ["Dire Maul"]                 = { 55, 60, TR"Düsterbruch" },
  ["Scholomance"]               = { 58, 60, "Scholomance" },
  ["Stratholme"]                = { 58, 60, "Stratholme" },
}

-- passender Dungeon fuer einen "Level fehlt" Hinweis: ein bis zwei Namen fuer dein Level (deine Seite zuerst)
local SIDE = { ["Ragefire Chasm"] = "Horde", ["Wailing Caverns"] = "Horde", ["Razorfen Kraul"] = "Horde", ["Razorfen Downs"] = "Horde",
  ["The Deadmines"] = "Alliance", ["The Stockade"] = "Alliance", ["Gnomeregan"] = "Alliance" }
function ns.DungeonSuggest(L, one)
  L = math.floor(L or 1)
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  local list = {}
  for key, info in pairs(INFO) do
    local nm = info[3]
    local forever = type(nm) == "string" and nm:find("Forever", 1, true)
    local side = SIDE[key]
    if not forever and info[1] <= L + 1 and info[2] >= L + 2 and (not side or side == fac) then
      if ns.EN then nm = key end
      list[#list + 1] = { nm = nm, d = math.abs((info[1] + info[2]) / 2 - (L + 1)) }
    end
  end
  if #list == 0 then return nil end
  table.sort(list, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.nm < b.nm end)
  if #list >= 2 and not one then return (TR"%s oder %s"):format(list[1].nm, list[2].nm) end
  return list[1].nm
end

-- 17.9: Questie fuehrt die Tiefenbahn als Dungeon. Sie ist aber eine Bahn mit normalen Solo Quests (Monty, Nipsy):
-- nicht in die Dungeon Liste und ihre Quests nicht als Dungeon Quests (sonst fehlen sie bei Dungeon Quests aus)
local NOT_DUNGEON = { ["Deeprun Tram"] = true }
ns.NOT_DUNGEON = NOT_DUNGEON
ns.DUNG_RARE_KILLS = 10 -- 1.4zo (M38): ab so vielen Kills je Stueck gilt ein Quest Gegenstand als zu selten fuer die Dungeon Route
ns.dungeons = nil      -- Liste, nach Level sortiert
local byArea = {}      -- Dungeon Zone (areaId) -> Dungeon
local building

local function Q(id, k)
  -- 1.4zh (M30, S Log 13:23 Dungeons.lua:234 QDB nil): Questie noch nicht bereit, dann nichts. 1.4zl: das Ausruestung
  -- Fenster fragt vor dem Dungeon Index (QDB kommt sonst erst mit BuildDungeonIndex), darum hier selbst holen
  if not QDB and ns.QDBAccess then QDB, ZDB, QLib, QPlayer = ns.QDBAccess() end
  if not QDB then return end
  local ok, v = pcall(QDB.QueryQuestSingle, id, k)
  if not ok then return end
  -- 19.34 (Pruefer 09:42 LEICHT 4): Vorquest Ketten mit der Daten Korrektur (vorquest_fehlt), wie die Route
  if k == "preQuestSingle" and ns.DKPreSingle then return ns.DKPreSingle(id, v) end
  if k == "preQuestGroup" and ns.DKPreGroup then return ns.DKPreGroup(id, v) end -- 19.34 (vorquest_1934): negative Id
  -- 1.3q (Daten 13): Quest fehlt in Questie ganz, Name aus der Korrektur (Questie geht vor)
  if k == "name" and ns.DKMissQuest then
    local fq = ns.DKMissQuest(id, v ~= nil)
    if fq then return fq.name end
  end
  return v
end
-- 1.3q: Questlevel und Mindestlevel, fuer Quests ohne Questie Eintrag aus der Korrektur. Gibt ok, ql, rl wie pcall
local function QLv(qid)
  local ok, ql, rl = pcall(QLib.GetEffectiveQuestLevel, qid)
  -- 1.5.00014 (A108 4): ohne requiredLevel wie in der Route (Questlevel minus 4)
  if ok and ns.RL_FALLBACK ~= false then
    ql, rl = tonumber(ql), tonumber(rl)
    if ql and ql > 0 and (not rl or rl <= 0) then rl = math.max(1, ql - (tonumber(ns.RL_FALLBACK_N) or 4)) end
  end
  if ok and ql then return ok, ql, rl end
  local fq = ns.DKMissQuest and ns.DKMissQuest(qid, false)
  if fq and fq.level then return true, fq.level, fq.min or fq.level end
  return ok, ql, rl
end
-- 1.3q: Geber aus der Korrektur, nur wenn Questie keinen hat (by leer). Gibt Name, Zone (uiMap), x, y, innen
local function DKGiverOf(qid, by)
  local has = by and ((by[1] and by[1][1]) or (by[2] and by[2][1])) and true or false
  local g = ns.DKGiver and ns.DKGiver(qid, has)
  if not g then return nil end
  return g.name, g.map, g.x, g.y, g.innen
end
local function N(id, k) if not QDB then return end local ok, v = pcall(QDB.QueryNPCSingle, id, k); if ok then return v end end
local function O(id, k)
  if not QDB.QueryObjectSingle then return end
  if not QDB then return end
  local ok, v = pcall(QDB.QueryObjectSingle, id, k); if ok then return v end
end

local function Ui(area)
  local u = areaUi[area]
  if u == nil then
    local ok, ui = pcall(ZDB.GetUiMapIdByAreaId, ZDB, area)
    u = (ok and ui) or false
    areaUi[area] = u
  end
  return u or nil
end

-- Volk Bit pruefen ohne 32 Bit Grenze (Forever Voelker haben hohe Bits)
local function HasBit(mask, bitIndex)
  if not mask or mask == 0 then return true end
  return math.floor(mask / 2 ^ bitIndex) % 2 == 1
end

local function Allowed(qid)
  local _, _, classID = UnitClass("player")
  local _, _, raceID = UnitRace("player")
  local rc, rr = Q(qid, "requiredClasses"), ns.DKRaces(qid, Q(qid, "requiredRaces"))
  if rc and rc > 0 and classID and not HasBit(rc, classID - 1) then return false end
  if rr and rr > 0 and raceID and not ns.RaceOK(rr, raceID) then return false end
  return true
end

-- Dungeon ohne eine Quest fuer dich (andere Fraktion, Klasse): wird in den Listen ausgeblendet
function ns.DungeonHidden(d)
  -- 1.4zzl (M54): Forever Dungeons mit Quests erst vor Ort (vorOrt) trotzdem zeigen
  return d and not d.pvp and not d.vorOrt and #(d.quests or {}) == 0 and true or false
end

------------------------------------------------------------
-- Index: Dungeons und ihre Quests
------------------------------------------------------------
function ns.BuildDungeonIndex(done)
  if ns.dungeons then if done then done() end return end
  if building then return end
  if not ns.QDBAccess then return end
  QDB, ZDB, QLib, QPlayer = ns.QDBAccess()
  if not QDB then
    -- Questie braucht nach dem Start etwas: selbst nochmal versuchen statt ewig "wird geladen"
    -- nur eine Warteschleife, auch wenn die Seite jede Sekunde fragt
    if ns.dungRetry then return end
    ns.dungRetry = true
    if ns.TestLog then ns.TestLog("DUNGEON", "Questie Daten noch nicht da, neuer Versuch in 3s") end
    C_Timer.After(3, function() ns.dungRetry = false; ns.BuildDungeonIndex(done) end)
    return
  end
  local src = ZDB.private and ZDB.private.dungeons
  if type(src) ~= "table" then
    if not ns.dungWarned then ns.dungWarned = true; ns.Print(TR"Questie hat keine Dungeon Liste") end
    return
  end
  building = true
  local byName = {}
  for area, e in pairs(src) do
    local info = not NOT_DUNGEON[e[1]] and INFO[e[1]] or nil
    if NOT_DUNGEON[e[1]] then e = {} end
    -- neuer Dungeon, den ich nicht kenne (z.B. nach einem Questie Update): Name aus Questie,
    -- Level wird spaeter aus seinen Quests bestimmt
    if not info and type(e[1]) == "string" then info = { 0, 0, e[1], auto = true } end
    if info then
      local d = byName[e[1]]
      if not d then
        -- englischer Client: der Questie Schluessel ist schon der englische Name (ausser Forever Dungeons)
        local nm = info[3]
        if ns.EN and not info.auto and type(nm) == "string" and not nm:find("Forever", 1, true) then nm = e[1] end
        d = { key = e[1], name = nm, min = info[1], max = info[2], areas = {}, quests = {}, auto = info.auto, vorOrt = type(info[4]) == "string" and info[4] or nil }
        byName[e[1]] = d
        local loc = type(e[4]) == "table" and e[4][1]
        if loc then
          local ui = Ui(loc[1])
          if ui then d.entrance = { ui, loc[2] / 100, loc[3] / 100 } end
        end
      end
      byArea[area] = d
      for _, alt in ipairs(e[2] or {}) do byArea[alt] = d end
    end
  end
  -- 1.4i (P160, Pr P143): Dungeons aus der Daten Korrektur (Lueckenfueller). Fehlt er in Questie, kommt er neu dazu,
  -- sonst nur Name und Level, wenn Questie keine hat. Quests kommen weiter unten dazu (ohne Doppelte)
  local dkD = ns.DKDungeons and ns.DKDungeons() or {}
  for _, e in ipairs(dkD) do
    local d = byName[e.key]
    -- 1.4zzm (M54, Pr ANT 04:50: die 5 neuen kommen aus der Daten Korrektur, nicht aus Questie): INFO gilt auch hier
    local inf = INFO[e.key]
    if not d then
      local nm = (not ns.EN and e.name) or e.key
      d = { key = e.key, name = nm, min = e.min or 0, max = e.max or 0, areas = {}, quests = {}, auto = not (e.min and e.max), dk = true }
      if inf then
        d.min, d.max, d.auto = inf[1], inf[2], nil
        if not ns.EN and type(inf[3]) == "string" then d.name = inf[3] end
        if type(inf[4]) == "string" then d.vorOrt = inf[4] end
      end
      if e.entrance then d.entrance = { e.entrance[1], e.entrance[2], e.entrance[3] } end
      byName[e.key] = d
    else
      if d.auto and e.min and e.max then d.min, d.max, d.auto = e.min, e.max, nil end
      if d.auto and e.name and not ns.EN then d.name = e.name end
      if not d.entrance and e.entrance then d.entrance = { e.entrance[1], e.entrance[2], e.entrance[3] } end
    end
    d.dkQuests = e.quests
  end
  local list = {}
  for _, d in pairs(byName) do table.insert(list, d) end
  table.sort(list, function(a, b) return a.min < b.min end)

  -- alle Quests einmal durchgehen: zu welchem Dungeon gehoeren sie?
  local ids = {}
  local lib = LibQuestieDB
  local all = lib and lib.Quest and lib.Quest.GetAllIds and lib.Quest.GetAllIds()
  if type(all) == "table" then ids = all else for id in pairs(QDB.QuestPointers or {}) do ids[#ids + 1] = id end end
  local i = 0
  local SafeStep
  local function Step()
    local n = 0
    while i < #ids and n < 400 do
      i = i + 1
      n = n + 1
      local qid = ids[i]
      local zs = Q(qid, "zoneOrSort")
      local d = zs and byArea[zs]
      if d and Allowed(qid) then table.insert(d.quests, qid) end
    end
    if i < #ids then C_Timer.After(0, SafeStep); return end
    -- 1.4zzo (M54, Pr BER 04:25 und 08:20, DungeonJournal Abgleich): Quests, die Questie hat, aber unter einer anderen Zone
    -- fuehrt (zb 707 Ironband Wants You unter Loch Modan). Feste Zuordnung Quest > Dungeon (Datentabelle), nur wenn erlaubt
    for qid, keys in pairs(ns.DUNG_EXTRA_Q or {}) do
      for _, key in ipairs(type(keys) == "table" and keys or { keys }) do
        local d = byName[key]
        local hasN = d and Q(qid, "name")
        local ok = hasN and Allowed(qid)
        if ok then
          local dup = false
          for _, q0 in ipairs(d.quests) do if q0 == qid then dup = true; break end end
          if not dup then table.insert(d.quests, qid) end
        elseif ns.TestLog then
          -- 1.4zzp (Pr BER 11:16): warum eine Zusatz Quest fehlt (fuer djdump): kein Dungeon, Questie kennt sie nicht, oder nicht erlaubt
          ns.TestLog("DUNG_EXTRA", ("%d > %s fehlt: %s"):format(qid, tostring(key), not d and "Dungeon unbekannt" or (not hasN and "nicht in Questie" or "nicht erlaubt (Fraktion, Volk, Klasse)")))
        end
      end
    end
    -- 1.3q (Daten 13): Quests, die Questie gar nicht hat, aus der Korrektur in ihren Dungeon (nur eigene Fraktion)
    if ns.DKMissQuestIds then
      local fac = UnitFactionGroup and UnitFactionGroup("player")
      for _, qid in ipairs(ns.DKMissQuestIds()) do
        local okN, nm = false, nil
        if QDB then okN, nm = pcall(QDB.QueryQuestSingle, qid, "name") end
        local fq = ns.DKMissQuest(qid, okN and nm ~= nil)
        if fq and fq.dungeon and (not fq.fac or fq.fac == fac) then
          for _, d in ipairs(list) do
            if d.key == fq.dungeon or d.name == fq.dungeon then
              local dup = false
              for _, q0 in ipairs(d.quests) do if q0 == qid then dup = true end end
              if not dup then table.insert(d.quests, qid); d.dkQ = d.dkQ or {}; d.dkQ[qid] = true end
              break
            end
          end
        end
      end
    end
    -- 1.4i (P160): Quests aus der Daten Korrektur (Questie kennt sie, aber ohne Dungeon Zone), ohne Doppelte
    for _, d in ipairs(list) do
      if d.dkQuests then
        local have = {}
        for _, q0 in ipairs(d.quests) do have[q0] = true end
        for _, qid in ipairs(d.dkQuests) do
          if not have[qid] and Allowed(qid) then have[qid] = true; table.insert(d.quests, qid) end
        end
        if ns.TestLog then ns.TestLog("DUNGEON", ("Daten Korrektur: %s%s, %d Quests"):format(tostring(d.key), d.dk and " (neu)" or "", #d.quests)) end
      end
    end
    -- unbekannte Dungeons: Level aus den Quests, ohne Quests weglassen
    for k = #list, 1, -1 do
      local d = list[k]
      if d.auto then
        local lo, hi
        for _, qid in ipairs(d.quests) do
          local ok, ql = QLv(qid)
          if ok and ql then lo = math.min(lo or ql, ql); hi = math.max(hi or ql, ql) end
        end
        if lo then d.min, d.max = math.max(1, lo - 3), hi + 2 else table.remove(list, k) end
      end
    end
    table.sort(list, function(a, b) return a.min < b.min end)
    -- Schlachtfelder in eine eigene Liste (Reiter PvP)
    local BG = { ["Alterac Valley"] = true, ["Warsong Gulch"] = true, ["Arathi Basin"] = true }
    local bgs = {}
    for k = #list, 1, -1 do
      local d = list[k]
      if BG[d.key] or (d.name and (d.name:find("Alteractal") or d.name:find("Kriegshymnenschlucht") or d.name:find("Arathibecken"))) then
        d.pvp = true
        table.insert(bgs, 1, d)
        table.remove(list, k)
      end
    end
    ns.battlegrounds = bgs
    -- Schlachtzuege in eine eigene Liste (Reiter Raids)
    local raids = {}
    for k = #list, 1, -1 do
      local d = list[k]
      if ns.RAID_KEYS[d.key] then
        d.raid = true
        if ns.RAID_NAMES[d.key] and not ns.EN then d.name = ns.RAID_NAMES[d.key] end
        table.insert(raids, 1, d)
        table.remove(list, k)
      end
    end
    -- 1.5.00026 (A186): Forever Raids aus der Tabelle oben dazu (nur wenn noch nicht von Questie da)
    for _, e in ipairs(ns.FOREVER_RAID_DATEN or {}) do
      local have = false
      for _, d in ipairs(raids) do if d.key == e.key then have = true; break end end
      if not have and e.key then
        table.insert(raids, { key = e.key, name = e.name or e.key, min = e.min or 60, max = e.max or 60, areas = {}, quests = {}, raid = true,
          entrance = e.map and { e.map, e.x or 0.5, e.y or 0.5 } or nil, ruf = e.ruf, schluessel = e.schluessel, vorOrt = e.info })
      end
    end
    ns.raids = raids
    local both = {}
    for _, d in ipairs(list) do table.insert(both, d) end
    for _, d in ipairs(bgs) do table.insert(both, d) end
    for _, d in ipairs(raids) do table.insert(both, d) end
    for _, d in ipairs(both) do
      table.sort(d.quests, function(a, b)
        local okA, la = QLv(a)
        local okB, lb = QLv(b)
        return (okA and la or 0) < (okB and lb or 0)
      end)
    end
    ns.dungeons = list
    building = false
    if ns.TestLog then ns.TestLog("DUNGEON", (TR"Liste fertig: %d Dungeons, %d Raids, %d Schlachtfelder"):format(#list, #raids, #bgs)) end
    if done then done() end
  end
  -- Fehler beim Aufbau: nicht haengen bleiben, mitschreiben und mit dem weitermachen, was da ist
  SafeStep = function()
    local ok, err = pcall(Step)
    if not ok then
      if ns.TestLog then ns.TestLog("FEHLER", "Dungeon Liste: " .. tostring(err)) end
      building = false
      ns.dungeons = ns.dungeons or list
      if done then pcall(done) end
    end
  end
  SafeStep()
end

------------------------------------------------------------
-- Quest Status und Kette
------------------------------------------------------------
-- 1.4zp (M41, S 22:26 ZF Tour: Quest schon im Log, Route wollte trotzdem nach Donnerfels): nicht nur Questie fragen
-- (dessen Liste kann alt oder leer sein), sondern auch das echte Questlog (ns.logProgress) und das Spiel
local function Complete(qid)
  local c = Questie and Questie.db and Questie.db.char and Questie.db.char.complete
  if c and c[qid] then return true end
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, qid)
    if ok and v then return true end
  end
  return false
end
local function InLog(qid)
  if ns.logProgress and ns.logProgress[qid] then return true end
  local l = QPlayer and QPlayer.currentQuestlog
  if l and l[qid] then return true end
  if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
    local ok, i = pcall(C_QuestLog.GetLogIndexForQuestID, qid)
    if ok and i and i > 0 then return true end
  end
  -- 1.5.00020 (M41 nochmal, S: Tour flog nach Donnerfels, Quest schon im Log): auch IsOnQuest fragen
  if C_QuestLog and C_QuestLog.IsOnQuest then
    local ok, v = pcall(C_QuestLog.IsOnQuest, qid)
    if ok and v then return true end
  end
  return false
end

local function Who(by)
  local npc = by and by[1] and by[1][1]
  local obj = by and by[2] and by[2][1]
  local name, sp
  if npc then name, sp = N(npc, "name"), N(npc, "spawns")
  elseif obj then name, sp = O(obj, "name"), O(obj, "spawns") end
  local zone
  for area, coords in pairs(type(sp) == "table" and sp or {}) do
    local ui = Ui(area)
    if ui and type(coords) == "table" and coords[1] then zone = ui; break end
  end
  return name or "?", zone, npc
end

function ns.QuestReqLevel(qid)
  local ok, ql, rl = QLv(qid)
  if ok then return ql, rl end
end

function ns.QuestStatus(qid)
  if not QLib and ns.QDBAccess then QDB, ZDB, QLib, QPlayer = ns.QDBAccess() end
  if not QLib then return "open", "" end
  if Complete(qid) then return "done", TR"|cff6d6d6derledigt|r" end
  if InLog(qid) then
    local p = ns.logProgress and ns.logProgress[qid]
    if p and p.complete then return "ready", TR"|cff40ff40fertig, abgeben|r" end
    return "log", TR"|cff4dccffim Log|r"
  end
  local okL, ql, rl = QLv(qid)
  local L = UnitLevel("player")
  if okL and rl and L < rl then return "level", (TR"|cffff5050ab Level %d|r"):format(rl) end
  local repOk, repTxt = true, nil
  if ns.RepCheck then repOk, repTxt = ns.RepCheck(qid) end
  if not repOk then return "rep", (TR"|cffff5050Ruf fehlt: %s|r"):format(repTxt or "?") end
  local pre = ns.MissingPre and ns.MissingPre(qid)
  if pre then return "pre", (TR"|cffff9030Vorquest fehlt: %s|r"):format(pre.name) end
  return "open", TR"|cffffd100annehmbar|r"
end

-- Kette: Vorquests zurueck bis zum Anfang, dann diese Quest, dann Folgequests
function ns.QuestChain(qid)
  local back = {}
  local cur = qid
  for _ = 1, 8 do
    local pre = Q(cur, "preQuestSingle")
    local grp = Q(cur, "preQuestGroup")
    local p = (type(pre) == "table" and pre[1]) or (type(grp) == "table" and grp[1])
    if not p then break end
    table.insert(back, 1, p)
    cur = p
  end
  local chain = {}
  for _, id in ipairs(back) do table.insert(chain, id) end
  table.insert(chain, qid)
  local nxt = Q(qid, "nextQuestInChain")
  local seen = { [qid] = true }
  for _ = 1, 8 do
    if type(nxt) ~= "number" or nxt <= 0 or seen[nxt] then break end
    seen[nxt] = true
    table.insert(chain, nxt)
    nxt = Q(nxt, "nextQuestInChain")
  end
  return chain
end

------------------------------------------------------------
-- Zugang: lange Questreihen fuer Schluessel und Einstimmung
-- (IDs aus der Questie Forever Datenbank geprueft). Mehrere Enden = Allianz und Horde
-- oder verschiedene Rufstufen, es zaehlt das erste, das fuer dich passt.
-- need: true = ohne geht es nicht rein, sonst nur eine Abkuerzung
------------------------------------------------------------
ns.ATTUNE = {
  ["Onyxia's Lair"]     = { what = TR"Drachenfeueramulett", need = true, ends = { 6502, 6602 },
    note = TR"Ohne das Amulett kommst du nicht zu Onyxia. Lange Reihe, Teile davon in Schwarzfelstiefen und der Schwarzfelsspitze." },
  ["Molten Core"]       = { what = TR"Einstimmung auf den Kern", ends = { 7848 },
    note = TR"Danach bringt dich Lothos Riftwaker direkt in den Kern, ohne Weg durch Schwarzfelstiefen." },
  ["Blackwing Lair"]    = { what = TR"Befehl von Schwarzfaust", need = true, ends = { 7761 },
    note = TR"Der Brief droppt in der oberen Schwarzfelsspitze. Ohne ihn lässt dich die Kugel nicht in den Hort." },
  ["Naxxramas"]         = { what = "Zugang Naxxramas", need = true, ends = { 9121, 9122, 9123 },
    note = TR"Je nach Ruf bei der Argentumdämmerung brauchst du mehr oder weniger Material." },
  ["Blackrock Spire"]   = { what = TR"Siegel des Aufstiegs", need = true, ends = { 4743 },
    note = TR"Ohne Siegel geht die Tür zur oberen Schwarzfelsspitze nicht auf." },
  ["Scholomance"]       = { what = TR"Skelettschlüssel", need = true, ends = { 5505, 5511 },
    note = TR"Ohne Schlüssel kommst du nicht in die Scholomance." },
  ["Blackrock Depths"]  = { what = TR"Schattenschmiedeschlüssel", ends = { 3802 },
    note = TR"Öffnet Türen in Schwarzfelstiefen und spart viel Weg." },
  ["Maraudon"]          = { what = TR"Szepter von Celebras", ends = { 7046 },
    note = TR"Damit kommst du direkt in den inneren Teil von Maraudon." },
}

-- bei Vorquest "eine von mehreren" die nehmen, die schon erledigt ist oder fuer dich passt
local function PickOne(list)
  local first
  for _, id in ipairs(list) do
    if type(id) == "number" and Allowed(id) and Q(id, "name") then
      if Complete(id) or InLog(id) then return id end
      first = first or id
    end
  end
  return first
end

-- ganze Reihe in der richtigen Reihenfolge (Vorquests zuerst), ohne doppelte
local attuneCache = {}
function ns.AttuneChain(d)
  local a = d and ns.ATTUNE[d.key]
  if not a or not QDB then return nil end
  local fin
  -- Ende: erledigt oder im Log zuerst, sonst das erste, das du annehmen kannst
  for _, id in ipairs(a.ends) do
    if Allowed(id) and Q(id, "name") and (Complete(id) or InLog(id)) then fin = id; break end
  end
  if not fin then
    for _, id in ipairs(a.ends) do
      if Allowed(id) and Q(id, "name") then
        local st = ns.QuestStatus(id)
        if st ~= "rep" then fin = id; break end
        fin = fin or id
      end
    end
  end
  if not fin then return nil end
  local c = attuneCache[fin]
  if c then return c, a end
  local out, seen = {}, {}
  local function Add(id, depth)
    if seen[id] or depth > 40 then return end
    seen[id] = true
    local single = Q(id, "preQuestSingle")
    if type(single) == "table" and #single > 0 then
      local p = PickOne(single)
      if p then Add(p, depth + 1) end
    end
    local grp = Q(id, "preQuestGroup")
    if type(grp) == "table" then
      for _, p in ipairs(grp) do if type(p) == "number" and Allowed(p) and Q(p, "name") then Add(p, depth + 1) end end
    end
    table.insert(out, id)
  end
  Add(fin, 0)
  attuneCache[fin] = out
  return out, a
end

-- Fortschritt: erledigt, gesamt, naechste offene Quest
function ns.AttuneProgress(d)
  local chain, a = ns.AttuneChain(d)
  if not chain then return nil end
  local done, nextQ = 0, nil
  for _, id in ipairs(chain) do
    if Complete(id) then done = done + 1 elseif not nextQ then nextQ = id end
  end
  return done, #chain, nextQ, a, chain
end

-- ist diese Quest Teil einer Zugangs Reihe? (Stelle, Laenge)
function ns.AttuneIndex(d, qid)
  local chain = ns.AttuneChain(d)
  if not chain then return nil end
  for i, id in ipairs(chain) do if id == qid then return i, #chain end end
end

-- Route nur fuer die Reihe: genau in Reihenfolge, Teile im Dungeon am Eingang
function ns.AttuneRoute(d)
  local tools = ns.OptTools and ns.OptTools()
  if not tools then return nil, TR"keine Daten" end
  local chain, a = ns.AttuneChain(d)
  if not chain then return nil, TR"keine Questreihe" end
  local mapID = ns.PlayerMap()
  local pos = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
  if not pos then return nil, TR"keine Position" end
  local px, py = pos:GetXY()
  local pc, pwx, pwy = tools.World(mapID, px, py)
  if not pc then return nil, TR"keine Position" end
  local any = setmetatable({}, { __index = function() return true end })
  local speed = ns.speed or 7
  local steps, t, prev, last = {}, 0, { c = pc, wx = pwx, wy = pwy, map = mapID, x = px, y = py }, nil
  local count, stopAt = 0, nil
  local function Dist(p, q)
    if p.c ~= q.c then
      local y = ns.TravelYards and ns.TravelYards({ cont = p.c, wx = p.wx, wy = p.wy }, { cont = q.c, wx = q.wx, wy = q.wy }, speed)
      return y or 4000
    end
    -- 19.24 (Sascha Teil 1 Punkt 4): Laufweg ueber das Netz wie in der Route
    return (ns.WalkYards and ns.WalkYards(p, q)) or math.sqrt((p.wx - q.wx) ^ 2 + (p.wy - q.wy) ^ 2) * 1.2
  end
  local function Put(map, x, y, act, dur, dname)
    local c, wx, wy = tools.World(map, x, y)
    if not c then return false end
    local n = { c = c, wx = wx, wy = wy, map = map, x = x, y = y }
    if last and last.map == map and Dist(last, n) < 25 then
      table.insert(last.acts, act)
    else
      t = t + Dist(prev, n) / speed
      last = { map = map, x = x, y = y, c = c, wx = wx, wy = wy, acts = { act }, t = t, lvl = UnitLevel("player"), dungeon = dname, attune = true }
      table.insert(steps, last)
    end
    t = t + (dur or 8)
    last.t = t
    prev = n
    return true
  end
  local function Place(by)
    local npc = by and by[1] and by[1][1]
    local obj = by and by[2] and by[2][1]
    local pts = {}
    if npc then tools.Spawns(N(npc, "spawns"), any, pts, 3) end
    if #pts == 0 and obj then tools.Spawns(O(obj, "spawns"), any, pts, 3) end
    local p = pts[1]
    if p then return p[1], p[2], p[3], npc and N(npc, "name") or (obj and O(obj, "name")) end
  end
  for _, qid in ipairs(chain) do
    local st = ns.QuestStatus(qid)
    if st ~= "done" then
      -- noch zu tiefes Level oder Ruf fehlt: hier hoert die Route auf, der Rest kommt spaeter
      if st == "level" or st == "rep" then stopAt = qid; break end
      local name = Q(qid, "name") or (TR"Quest " .. qid)
      local zs = Q(qid, "zoneOrSort")
      local dd = zs and byArea[zs]
      local inD = dd and dd.entrance
      local function Inside(act)
        act.dungeon = true
        return Put(dd.entrance[1], dd.entrance[2], dd.entrance[3], act, 0, dd.name)
      end
      if st ~= "log" and st ~= "ready" then
        local m, x, y, who = Place(Q(qid, "startedBy"))
        local act = { k = "A", qid = qid, quest = name, who = who }
        if m then Put(m, x, y, act, 8)
        elseif inD then act.dungeon = nil; Put(dd.entrance[1], dd.entrance[2], dd.entrance[3], act, 0, dd.name)
        elseif (Q(qid, "startedBy") or {})[3] then act.item = true; table.insert(last and last.acts or {}, act) end
      end
      if st ~= "ready" then
        if inD then Inside({ k = "O", qid = qid, quest = name })
        else
          local bq = tools.BuildQuest(qid, any, nil, false, nil)
          for _, o in ipairs(bq and bq.objNodes or {}) do
            Put(o.map, o.x, o.y, { k = "O", qid = qid, quest = name, obj = o.obj, count = o.count }, o.dur)
          end
        end
      end
      local m, x, y, who = Place(Q(qid, "finishedBy"))
      local act = { k = "T", qid = qid, quest = name, who = who }
      if m then Put(m, x, y, act, 8)
      elseif inD then Put(dd.entrance[1], dd.entrance[2], dd.entrance[3], act, 0, dd.name) end
      count = count + 1
    end
  end
  for _, s in ipairs(steps) do s.c, s.wx, s.wy = nil, nil, nil end
  if #steps == 0 then
    if stopAt then
      local _, rl = ns.QuestReqLevel(stopAt)
      return nil, (ns.QuestStatus(stopAt) == "rep") and TR"Ruf fehlt noch" or (TR"nächster Teil ab Level " .. tostring(rl or "?"))
    end
    return nil, TR"schon alles erledigt"
  end
  local later
  if stopAt then
    local _, rl = ns.QuestReqLevel(stopAt)
    later = rl
  end
  return steps, { title = TR"Zugang: " .. a.what, quests = count, sec = t, target = UnitLevel("player") }, later
end

-- Zahlen fuer die Karten: erledigt, gesamt, offen, ab welchem Level alles annehmbar
function ns.DungeonCounts(d)
  local done, open, need = 0, 0, 0
  for _, qid in ipairs(d.quests or {}) do
    local st = ns.QuestStatus(qid)
    if st == "done" then done = done + 1 else
      open = open + 1
      local ok, _, rl = QLv(qid)
      if ok and rl and rl > need then need = rl end
    end
  end
  return done, #(d.quests or {}), open, need
end

-- Wo steht ein NPC oder Objekt (erste Stelle), fuer den Pfeil
local function Where(by)
  local npc = by and by[1] and by[1][1]
  local obj = by and by[2] and by[2][1]
  local sp = npc and N(npc, "spawns") or (obj and O(obj, "spawns"))
  for area, coords in pairs(type(sp) == "table" and sp or {}) do
    local ui = Ui(area)
    local c = type(coords) == "table" and coords[1]
    if ui and type(c) == "table" and c[1] then return ui, c[1] / 100, c[2] / 100 end
  end
end

function ns.QuestName(qid) if QDB then return Q(qid, "name") end end

-- Alles zu einer Quest fuer die Detail Seite
function ns.DungeonQuestInfo(qid)
  if not QDB then return { name = TR"Quest " .. qid } end
  local okL, ql, rl = QLv(qid)
  local st, stText = ns.QuestStatus(qid)
  local by, fin = Q(qid, "startedBy"), Q(qid, "finishedBy")
  local gName, gZone = Who(by)
  local fName, fZone = Who(fin)
  local gm, gx, gy = Where(by)
  local em, ex, ey = Where(fin)   -- 1.5.00009 (M91): Ort der Abgabe fuer den Karte Knopf
  -- 1.3q: Geber aus der Korrektur (nur wenn Questie keinen hat)
  local kn, km, kx, ky, kin = DKGiverOf(qid, by)
  local gZoneText
  if kn then
    gName, gZone = kn, km
    if km and kx then gm, gx, gy = km, kx, ky end
    if kin then gZoneText = (TR"im Dungeon %s"):format(kin) end
  end
  local chain = ns.QuestChain(qid)
  local cnames = {}
  for i, id in ipairs(chain) do cnames[i] = { id = id, name = Q(id, "name") or (TR"Quest " .. id), st = (ns.QuestStatus(id)) } end
  local text = Q(qid, "objectivesText")
  if type(text) == "table" then text = table.concat(text, " ") end
  return {
    id = qid, name = Q(qid, "name") or (TR"Quest " .. qid), level = okL and ql or 0, req = okL and rl or 0,
    st = st, stText = stText, giver = gName, giverZone = gZoneText or (gZone and ns.ZoneName(gZone)), ender = fName, enderZone = fZone and ns.ZoneName(fZone),
    gm = gm, gx = gx, gy = gy, em = em, ex = ex, ey = ey, chain = cnames, text = type(text) == "string" and text or nil,
  }
end

-- Text fuer die rechte Seite
function ns.DungeonLines(d)
  local out = {}
  local L = UnitLevel("player")
  local col = (L < d.min - 2) and "|cffff5050" or ((L > d.max) and "|cff9d9d9d" or "|cff40ff40")
  table.insert(out, (TR"|cffffd100%s|r  %sLevel %d bis %d|r"):format(d.name, col, d.min, d.max))
  -- ganz oben: ab welchem Level alle offenen Quests annehmbar sind, und was sonst noch fehlt
  local need, open, reps, pres = 0, 0, {}, 0
  for _, qid in ipairs(d.quests) do
    local st = ns.QuestStatus(qid)
    if st ~= "done" then
      open = open + 1
      local okL, _, rl = QLv(qid)
      if okL and rl and rl > need then need = rl end
      if st == "rep" and ns.RepCheck then local _, t = ns.RepCheck(qid); if t then reps[t] = true end end
      if st == "pre" then pres = pres + 1 end
    end
  end
  if open > 0 then
    if L >= need then
      table.insert(out, (TR"|cff40ff40Alle %d offenen Quests annehmbar ab Level %d, passt.|r"):format(open, need))
    else
      table.insert(out, (TR"|cffff5050Alle %d offenen Quests annehmbar ab Level %d, dir fehlen noch %d Level.|r"):format(open, need, need - L))
    end
    for t in pairs(reps) do table.insert(out, TR"|cffff5050Ruf nötig: " .. t .. "|r") end
    if pres > 0 then table.insert(out, (TR"|cffff9030%d Quests brauchen noch eine Vorquest (siehe Kette).|r"):format(pres)) end
  else
    table.insert(out, TR"|cff6d6d6dAlle Quests hier hast du schon erledigt.|r")
  end
  local zd, zt, znext, za = ns.AttuneProgress(d)
  if zd then
    if zd >= zt then table.insert(out, (TR"|cff40ff40Zugang %s: erledigt.|r"):format(za.what))
    else
      table.insert(out, (TR"|cffff9a30Zugang %s: %d von %d Quests erledigt.|r%s"):format(za.what, zd, zt, za.need and TR" Ohne geht es nicht rein." or TR" Ist eine Abkürzung."))
      if znext then table.insert(out, TR"     Weiter mit: " .. (Q(znext, "name") or "?") .. "  " .. select(2, ns.QuestStatus(znext))) end
    end
  end
  if d.entrance then
    table.insert(out, (TR"Eingang: %s (%.0f, %.0f)"):format(ns.ZoneName(d.entrance[1]), d.entrance[2] * 100, d.entrance[3] * 100))
  end
  table.insert(out, "")
  if #d.quests == 0 then
    table.insert(out, TR"Keine Quests für deine Fraktion, Klasse oder dein Volk.")
    return out
  end
  local shown = {}
  for _, qid in ipairs(d.quests) do
    if not shown[qid] then
      local okL, ql, rl = QLv(qid)
      local _, st = ns.QuestStatus(qid)
      table.insert(out, ("|cffffffff[%d] %s|r  %s"):format(okL and ql or 0, Q(qid, "name") or (TR"Quest " .. qid), st))
      local sb = Q(qid, "startedBy")
      local gName, gZone = Who(sb)
      local fName, fZone = Who(Q(qid, "finishedBy"))
      local gTxt = gZone and (" (" .. ns.ZoneName(gZone) .. ")") or ""
      -- 1.3q: Geber aus der Korrektur (nur wenn Questie keinen hat)
      local kn, km, _, _, kin = DKGiverOf(qid, sb)
      if kn then
        gName = kn
        gTxt = kin and (" (" .. (TR"im Dungeon %s"):format(kin) .. ")") or (km and (" (" .. ns.ZoneName(km) .. ")") or "")
      end
      table.insert(out, (TR"     |cff9d9d9dGeber: %s%s, Abgabe: %s%s|r"):format(gName, gTxt,
        fName, fZone and (" (" .. ns.ZoneName(fZone) .. ")") or ""))
      if d.dkQ and d.dkQ[qid] then table.insert(out, TR"     |cff9d9d9dNur aus dem Dungeon Journal: Ziele unbekannt, nicht in der Route.|r") end
      local chain = ns.QuestChain(qid)
      if #chain > 1 then
        local parts = {}
        for _, id in ipairs(chain) do
          local s = ns.QuestStatus(id)
          local c = (s == "done") and "|cff6d6d6d" or ((id == qid) and "|cffffd100" or "|cffffffff")
          table.insert(parts, c .. (Q(id, "name") or "?") .. "|r")
          shown[id] = true
        end
        table.insert(out, TR"     Kette: " .. table.concat(parts, " > "))
      end
      shown[qid] = true
    end
  end
  return out
end

------------------------------------------------------------
-- Route: Vorquests und Annehmen, Eingang, Abgeben
------------------------------------------------------------
-- 1.3zc (Pr 07:00, K 07:02): DUNGEON Zeilen kamen bei jedem Nachfuehren (alle 20 s), jetzt nur wenn sich der Text aendert
local dungLogLast = {}
local function DungLogOnce(name, key, text)
  if not ns.TestLog then return end
  local k = tostring(name) .. "|" .. key
  if dungLogLast[k] == text then return end
  dungLogLast[k] = text
  ns.TestLog("DUNGEON", text)
end

-- 1.3zg (Pr 08:15, alle Dungeons): nur Quests, die du annehmen kannst (Klasse, Volk, Beruf wie die Leveling Route), und
-- je Dungeon Quest hoechstens ns.DUNG_PRE_MAX offene Vorquests draussen (58er Dungeons hatten 25 bis 30 Quests mit Ketten)
ns.DUNG_PRE_MAX = ns.DUNG_PRE_MAX or 1
local dungProf
local function DungCanTake(qid)
  local _, _, cid = UnitClass("player")
  local _, _, rid = UnitRace("player")
  local rc = Q(qid, "requiredClasses")
  if type(rc) == "number" and rc > 0 and cid and ns.HasBit and not ns.HasBit(rc, cid - 1) then return false, "Klasse" end
  local rr = Q(qid, "requiredRaces")
  if ns.DKRaces then rr = ns.DKRaces(qid, rr) end
  if type(rr) == "number" and rr > 0 and rid and ns.RaceOK and not ns.RaceOK(rr, rid) then return false, "Volk" end
  local sk = Q(qid, "requiredSkill")
  if type(sk) == "table" and sk[1] then
    if dungProf == nil then
      local ok, m = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieProfessions")
      dungProf = ok and m or false
    end
    if dungProf and dungProf.HasProfessionAndSkillLevel then
      local ok, hp, hl = pcall(dungProf.HasProfessionAndSkillLevel, dungProf, sk)
      if ok and not (hp and hl) then return false, "Beruf" end
    end
  end
  return true
end

-- 1.5.00012 (A093 5): Flug Zeit zwischen zwei Knoten der Dungeon Route (Sekunden oder nil). Billig gerechnet: je Knoten
-- einmal die 3 naechsten bekannten Flugmeister mit Laufweg, je Paar nur noch Flugzeit nachschlagen (wie Travel.lua FlyBest)
local V11F = ns.DUNG_F or {}
ns.DUNG_F = V11F
function V11F.P(a) return { cont = a.c, wx = a.wx, wy = a.wy, map = a.map, x = a.x, y = a.y } end
function V11F.Reset()
  V11F.fps = {}
  if ns.db and ns.db.useFlights == false then return end
  for _, f in ipairs(ns.KnownFlightMasters and ns.KnownFlightMasters() or {}) do
    local c, wx, wy
    if ns.MapWorld and f.map then c, wx, wy = ns.MapWorld(f.map, f.x, f.y) end
    if c then V11F.fps[#V11F.fps + 1] = { id = f.id, c = c, wx = wx, wy = wy, map = f.map, x = f.x, y = f.y } end
  end
end
function V11F.Near(a)
  if a._fp then return a._fp end
  local t = {}
  for _, f in ipairs(V11F.fps or {}) do
    if f.c == a.c then
      t[#t + 1] = { f = f, d = math.sqrt((a.wx - f.wx) ^ 2 + (a.wy - f.wy) ^ 2) }
    end
  end
  table.sort(t, function(x, y) return x.d < y.d end)
  for i = #t, 4, -1 do t[i] = nil end
  for _, x in ipairs(t) do x.d = (ns.WalkYards and ns.WalkYards(a, x.f)) or x.d * 1.2 end
  a._fp = t
  return t
end
function V11F.Fly(a, b, speed)
  if not (a and b and a.c and a.c == b.c and a.wx and b.wx and V11F.fps and #V11F.fps > 1) then return end
  if math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) * 1.2 < 400 then return end
  speed = speed or ns.speed or 7
  local best
  for _, x in ipairs(V11F.Near(a)) do
    for _, y in ipairs(V11F.Near(b)) do
      if x.f.id ~= y.f.id then
        local air = ns.FlightTime and ns.FlightTime(x.f.id, y.f.id)
        local tx = (not air) and ns.TaxiTime and ns.TaxiTime(x.f.id, y.f.id)
        if air or tx ~= false then
          local fly = air or tx or (math.sqrt((x.f.wx - y.f.wx) ^ 2 + (x.f.wy - y.f.wy) ^ 2) * 1.15 / 32)
          local tt = x.d / speed + fly + 25 + y.d / speed
          if not best or tt < best then best = tt end
        end
      end
    end
  end
  return best
end
function ns.DungeonRoute(d)
  local tools = ns.OptTools and ns.OptTools()
  if not tools or not d.entrance then return nil, TR"keine Daten" end
  local mapID = ns.PlayerMap()
  local pos = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
  if not pos then return nil, TR"keine Position" end
  local px, py = pos:GetXY()
  local pc, pwx, pwy = tools.World(mapID, px, py)
  if not pc then return nil, TR"keine Position" end
  local any = setmetatable({}, { __index = function() return true end })
  local L = UnitLevel("player")
  local nodes, byQ = {}, {}
  -- 1.3zu (P121, S Log 19:03 bis 22:09 Stadt Dalaran: 3x "Annehmen Heart of Disruption" beim gleichen Geber): gleiche Quest
  -- (gleicher Name beim gleichen Geber) nur einmal annehmen. Die erste aus der Liste bleibt (Questie Reihenfolge), nimmst
  -- du eine andere ID davon an, zaehlt sie als dieselbe (ActDone, Zwilling)
  local seenAN = {}
  local function Node(kind, q, map, x, y, dur, extra)
    local c, wx, wy = tools.World(map, x, y)
    if not c then return nil end
    local n = { kind = kind, qid = q.id, quest = q.name, map = map, x = x, y = y, c = c, wx = wx, wy = wy, dur = dur, preds = {} }
    for k, v in pairs(extra or {}) do n[k] = v end
    table.insert(nodes, n)
    return n
  end
  local function Place(by)
    local npc = by and by[1] and by[1][1]
    local obj = by and by[2] and by[2][1]
    local pts = {}
    if npc then tools.Spawns(N(npc, "spawns"), any, pts, 3) end
    if #pts == 0 and obj then tools.Spawns(O(obj, "spawns"), any, pts, 3) end
    -- Stadt in die Zone drumherum (Stadtkarten liegen sonst ausserhalb)
    local p = pts[1]
    if p then return p[1], p[2], p[3], npc and N(npc, "name") or (obj and O(obj, "name")) end
  end
  local entrance = Node("D", { id = 0, name = d.name }, d.entrance[1], d.entrance[2], d.entrance[3], 0, { dungeon = d.name })
  if not entrance then return nil, TR"Eingang unbekannt" end
  entrance.acts = {}

  local function AddQuest(qid, isDungeonQuest)
    if byQ[qid] ~= nil then return byQ[qid] or nil end
    local st = ns.QuestStatus(qid)
    if st == "done" then return nil end
    -- jetzt nicht annehmbar (Level zu tief, Ruf fehlt): gar nicht einplanen, sonst haengt die Route am Annehmen
    if st == "level" or st == "rep" then byQ[qid] = false; return nil end
    -- 1.3q: Quest nur aus der Korrektur (Questie hat sie nicht): Ziele unbekannt, nicht in die Route
    if d.dkQ and d.dkQ[qid] then byQ[qid] = false; return nil end
    -- 1.3zu (P121): der Geber hat sie dir nicht angeboten (ns.OfferNo, Quest.lua): nicht wieder einplanen
    if st ~= "log" and st ~= "ready" and ns.OfferNo and ns.OfferNo(qid) then
      byQ[qid] = false
      DungLogOnce(d.name, "offerNo" .. qid, ("%s: Quest %d wurde nicht angeboten, nicht in der Route"):format(tostring(d.name), qid))
      return nil
    end
    if st ~= "log" and st ~= "ready" then
      local okT, why = DungCanTake(qid)
      if not okT then
        byQ[qid] = false
        -- 1.3zx (Pr 01:35: alle 20 s die gleiche Zeile aus DungTick): nur bei Aenderung ins Log
        DungLogOnce(d.name, "take" .. qid, ("%s: Quest %d nicht annehmbar (%s), nicht in der Route"):format(tostring(d.name), qid, tostring(why)))
        return nil
      end
    end
    local chain = ns.QuestChain(qid)
    if isDungeonQuest and st ~= "log" and st ~= "ready" then
      local open = 0
      for _, pid in ipairs(chain) do
        if pid == qid then break end
        if ns.QuestStatus(pid) ~= "done" then open = open + 1 end
      end
      if open > ns.DUNG_PRE_MAX then
        byQ[qid] = false
        DungLogOnce(d.name, "pre" .. qid, ("%s: Quest %d braucht %d offene Vorquests (hoechstens %d), nicht in der Route"):format(tostring(d.name), qid, open, ns.DUNG_PRE_MAX))
        return nil
      end
    end
    local q = { id = qid, name = Q(qid, "name") or (TR"Quest " .. qid) }
    local e = {}
    byQ[qid] = e
    -- Vorquests zuerst (geht eine davon noch nicht, faellt die ganze Quest weg)
    local prevT
    local preTs = {}
    for _, pid in ipairs(chain) do
      if pid == qid then break end
      local pe = AddQuest(pid, false)
      if not pe and ns.QuestStatus(pid) ~= "done" then byQ[qid] = false; return nil end
      if pe and pe.T then prevT = pe.T end
    end
    -- 1.3zg (Pr 08:15: Uldaman 726 braucht 725, Todesminen 92752 Gruppe 92751): die Kette nimmt nur die erste Vorquest.
    -- Hier alle: Gruppe = jede erledigt oder eingeplant, Einzeln = eine davon. Sonst faellt die Quest weg
    if st ~= "log" and st ~= "ready" then
      local function PreOK(pid)
        if ns.QuestStatus(pid) == "done" then return true end
        local pe = AddQuest(pid, false)
        if pe and pe.T then preTs[#preTs + 1] = pe.T end
        return pe ~= nil
      end
      local pg = Q(qid, "preQuestGroup")
      for _, pid in ipairs(type(pg) == "table" and pg or {}) do
        if type(pid) == "number" and pid > 0 and not PreOK(pid) then byQ[qid] = false; return nil end
      end
      local ps = Q(qid, "preQuestSingle")
      if type(ps) == "table" and #ps > 0 then
        local anyP = false
        for _, pid in ipairs(ps) do if type(pid) == "number" and pid > 0 and PreOK(pid) then anyP = true; break end end
        if not anyP then byQ[qid] = false; return nil end
      end
    end
    -- 1.4zo (M38, S Log 19:08 Oedland: "Zerrissene Halskette 0/1", 8 % Drop bei wenigen Gegnern draussen): eine Vorquest
    -- ausserhalb, deren Gegenstand sehr selten droppt (mehr als DUNG_RARE_KILLS Kills je Stueck laut cMaNGOS und Gelerntem),
    -- kommt nicht in die Dungeon Route, solange sie nicht schon im Log ist. Die Kette dahinter faellt mit raus
    -- 1.4zt (Pr m38t ROT: 2283 blieb in der Uldaman Tour): auch fuer Quests aus der Dungeon Liste (2283 steht dort mit
    -- drin). Draussen liegende Ziele haben objNodes, Ziele im Dungeon nicht, die Regel trifft also nur Drops draussen
    local preBQ
    if st ~= "log" and st ~= "ready" and ns.QuestDropKills then
      preBQ = tools.BuildQuest(qid, any, nil, false, nil)
      for _, o in ipairs(preBQ and preBQ.objNodes or {}) do
        -- 1.4zw: passt keiner der Gegner aus Questie zu den Drop Daten, das Mittel ueber alle Gegner mit dem Item
        local kpi = o.item and (ns.QuestDropKills(o.item, o.npcs, true) or ns.QuestDropKills(o.item, o.npcs, false))
        if o.item then
          DungLogOnce(d.name, "rareChk" .. qid .. ":" .. o.item, ("%s: Quest %d Item %d draussen, ca %s Kills je Stueck (Grenze %d)"):format(tostring(d.name), qid, o.item, kpi and tostring(math.floor(kpi + 0.5)) or "unbekannt", ns.DUNG_RARE_KILLS))
        end
        if kpi and kpi > ns.DUNG_RARE_KILLS then
          byQ[qid] = false
          DungLogOnce(d.name, "rare" .. qid, ("%s: Quest %d braucht Item %d, selten (ca %d Kills je Stueck), nicht in der Route"):format(tostring(d.name), qid, o.item, math.floor(kpi + 0.5)))
          return nil
        end
      end
    end
    if st ~= "log" and st ~= "ready" then
      local sb = Q(qid, "startedBy")
      local m, x, y, who = Place(sb)
      -- 1.3q: Geber aus der Korrektur, wenn Questie keinen hat. Geber im Dungeon: Annehmen drinnen, kein eigener Schritt
      local kn, km, kx, ky, kin = nil, nil, nil, nil, nil
      if not m then kn, km, kx, ky, kin = DKGiverOf(qid, sb) end
      if not m and kn and km and kx then m, x, y, who = km, kx, ky, kn end
      if not m and not (kn and kin and isDungeonQuest) then byQ[qid] = false; return nil end
      if m then
        local anKey = tostring(q.name) .. "|" .. tostring(who)
        local twin = seenAN[anKey]
        if twin and twin ~= qid then
          byQ[qid] = false
          DungLogOnce(d.name, "dupA" .. qid, ("%s: Quest %d gleich wie %d (%s bei %s), nur einmal in der Route"):format(tostring(d.name), qid, twin, tostring(q.name), tostring(who)))
          return nil
        end
        seenAN[anKey] = qid
        e.A = Node("A", q, m, x, y, 8, { who = who })
        if prevT and e.A then table.insert(e.A.preds, prevT) end
        for _, pt in ipairs(preTs) do if e.A and pt ~= prevT then table.insert(e.A.preds, pt) end end
      end
    end
    -- fertig im Log: nur noch abgeben, nicht nochmal zum Eingang
    if isDungeonQuest and st ~= "ready" then
      if e.A then table.insert(entrance.preds, e.A) end
      table.insert(entrance.acts, { k = "O", qid = qid, quest = q.name, dungeon = true })
    elseif st ~= "ready" and not isDungeonQuest then
      -- Vorquest ausserhalb: Ziele wie im Optimierer (dichteste Stelle)
      local bq = preBQ or tools.BuildQuest(qid, any, nil, false, nil)
      if bq then
        for _, o in ipairs(bq.objNodes or {}) do
          local on = Node("O", q, o.map, o.x, o.y, o.dur, { obj = o.obj, count = o.count })
          if on and e.A then table.insert(on.preds, e.A) end
          e.O = e.O or {}
          table.insert(e.O, on)
        end
      end
    end
    local m, x, y, who = Place(Q(qid, "finishedBy"))
    if m then
      e.T = Node("T", q, m, x, y, 8, { who = who })
      if e.T then
        if e.A then table.insert(e.T.preds, e.A) end
        for _, on in ipairs(e.O or {}) do table.insert(e.T.preds, on) end
        if isDungeonQuest and st ~= "ready" then table.insert(e.T.preds, entrance) end
      end
    end
    return e
  end

  local count = 0
  for _, qid in ipairs(d.quests) do
    local okL, ql, rl = QLv(qid)
    -- nur was bis zum Dungeon Level machbar ist
    if not (okL and rl and rl > math.max(L + 3, d.max)) then
      if AddQuest(qid, true) then count = count + 1 end
    end
  end
  if count == 0 then return nil, TR"keine offenen Quests" end

  -- Reihenfolge: immer zum naechsten Schritt, dessen Vorgaenger erledigt sind
  local speed = ns.speed or 7
  local function Dist(a, b)
    if a.c ~= b.c then -- anderer Kontinent: Schiff oder Zeppelin
      local y = ns.TravelYards and ns.TravelYards({ cont = a.c, wx = a.wx, wy = a.wy }, { cont = b.c, wx = b.wx, wy = b.wy }, speed)
      return y or 4000
    end
    -- 19.24 (Sascha Teil 1 Punkt 4): Laufweg ueber das Netz wie in der Route
    local w = (ns.WalkYards and ns.WalkYards(a, b)) or math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) * 1.2
    -- 1.5.00012 (A093 5): Flug zaehlt mit, wie in der Leveling Route (ab 400 yd Luftlinie, ns.DUNG_FLUG = false = alt)
    local ft = ns.DUNG_FLUG ~= false and V11F.Fly(a, b, speed)
    if ft and ft * speed < w then return ft * speed end
    return w
  end
  local done, order = {}, {}
  if ns.DUNG_FLUG ~= false then V11F.Reset() else V11F.fps = nil end
  local cur = { c = pc, wx = pwx, wy = pwy, map = mapID, x = px, y = py }
  local left = #nodes
  -- 1.3zu (P122, S Bild 23:22 Kloster aus Orgrimmar: Zeppelin UC, Annehmen, Zeppelin Org, Donnerfels, Zeppelin UC): erst alles,
  -- was auf dem jetzigen Kontinent bereit ist, dann einmal den Kontinent wechseln. Gilt fuer alle Dungeons
  while left > 0 do
    local best, bd, sameC = nil, nil, false
    for _, n in ipairs(nodes) do
      if not done[n] then
        local ready = true
        for _, p in ipairs(n.preds) do if not done[p] then ready = false; break end end
        if ready then
          local same = n.c == cur.c
          local dd = Dist(cur, n)
          if (same and not sameC) or (same == sameC and (not bd or dd < bd)) then best, bd, sameC = n, dd, same end
        end
      end
    end
    -- 1.3v (P102 Punkt 5, S Log Gnomeregan: nur Annehmen in der Route, Eingang, Ziele und Abgaben fehlten): bleibt die
    -- Reihenfolge haengen (Vorgaenger im Kreis oder nie erreichbar), nicht abbrechen, sondern den Knoten mit den wenigsten
    -- offenen Vorgaengern nehmen und es ins Log schreiben
    if not best then
      local bn
      for _, n in ipairs(nodes) do
        if not done[n] then
          local open = 0
          for _, p in ipairs(n.preds) do if not done[p] then open = open + 1 end end
          local dd = Dist(cur, n)
          if not best or open < bn or (open == bn and dd < bd) then best, bn, bd = n, open, dd end
        end
      end
      if not best then break end
      if ns.TestLog then
        local miss = {}
        for _, p in ipairs(best.preds) do if not done[p] then miss[#miss + 1] = tostring(p.kind) .. " " .. tostring(p.qid) end end
        DungLogOnce(d.name, "hang" .. tostring(best.kind) .. tostring(best.qid), ("%s: Reihenfolge haengt, nehme %s %s trotzdem (offen: %s)"):format(tostring(d.name), tostring(best.kind), tostring(best.qid), table.concat(miss, ", ")))
      end
    end
    done[best] = true
    table.insert(order, best)
    cur = best
    left = left - 1
  end

  -- 1.5.00021 (A129 d, beurteilung_routen 2: Reihenfolge nur gierig): danach einzelne Schritte an eine bessere Stelle
  -- schieben, solange Vorgaenger davor und Nachfolger danach bleiben (Or Opt). Schalter ns.DUNG_OPT = false = alt.
  -- Nur bis DUNG_OPT_N Schritte (Weg Rechnung je Paar), Abstaende einmal gemerkt
  if ns.DUNG_OPT ~= false and #order > 3 and #order <= (ns.DUNG_OPT_N or 30) then
    local start0 = { c = pc, wx = pwx, wy = pwy, map = mapID, x = px, y = py }
    local memo = {}
    local function D(a, b)
      if not b then return 0 end
      local ma = memo[a]; if not ma then ma = {}; memo[a] = ma end
      local v = ma[b]
      if not v then v = Dist(a, b); ma[b] = v end
      return v
    end
    local succ = {}
    for _, n in ipairs(order) do for _, p in ipairs(n.preds) do succ[p] = succ[p] or {}; table.insert(succ[p], n) end end
    local function Cost()
      local c, pr = 0, start0
      for _, n in ipairs(order) do c = c + D(pr, n); pr = n end
      return c
    end
    local c0 = Cost()
    local moved, round = 0, 0
    local better = true
    while better and round < 4 do
      better, round = false, round + 1
      for i = 1, #order do
        local n = order[i]
        local a, b = order[i - 1] or start0, order[i + 1]
        local gain = D(a, n) + D(n, b) - (b and D(a, b) or 0)
        -- erlaubter Bereich: nach dem letzten Vorgaenger, vor dem ersten Nachfolger
        local pos = {}
        for k, m in ipairs(order) do pos[m] = k end
        local lo, hi = 1, #order
        for _, p in ipairs(n.preds) do if pos[p] and pos[p] + 1 > lo then lo = pos[p] + 1 end end
        for _, q in ipairs(succ[n] or {}) do if pos[q] and pos[q] - 1 < hi then hi = pos[q] - 1 end end
        local bestJ, bestC
        for j = lo, hi do
          if j ~= i then
            -- Stelle j in der Liste ohne n: zwischen x und y
            local x, y
            if j < i then x, y = order[j - 1] or start0, order[j] else x, y = order[j], order[j + 1] end
            if x ~= n and y ~= n then
              local c = D(x, n) + D(n, y) - (y and D(x, y) or 0)
              if c < gain - 20 and (not bestC or c < bestC) then bestJ, bestC = j, c end
            end
          end
        end
        if bestJ then
          table.remove(order, i)
          table.insert(order, bestJ, n)
          moved, better = moved + 1, true
        end
      end
    end
    if moved > 0 then
      DungLogOnce(d.name, "opt", ("%s: Reihenfolge verbessert, %d Schritte verschoben, Weg %d auf %d yd"):format(tostring(d.name), moved, math.floor(c0), math.floor(Cost())))
    end
  end

  -- Schritte bauen, gleiche Orte zusammenfassen
  local steps, t, prev = {}, 0, { c = pc, wx = pwx, wy = pwy }
  local last
  for _, n in ipairs(order) do
    -- anderer Kontinent: Schiff oder Zeppelin als eigener Schritt (wie in der Leveling Route), sonst zeigt
    -- der Pfeil ins Leere (Sim 17.2: Quests fuer Flammenschlund auf beiden Kontinenten)
    if prev.c and n.c and prev.c ~= n.c and ns.TravelBest and ns.TravelDesc then
      local a0, b0 = { cont = prev.c, wx = prev.wx, wy = prev.wy }, { cont = n.c, wx = n.wx, wy = n.wy }
      local okT, tt, from, to, l, side = pcall(ns.TravelBest, a0, b0, speed)
      if okT and tt and from and to and l then
        local kind, fromName, toName = ns.TravelDesc(l, side, from, to)
        table.insert(steps, { map = from.map, x = from.x, y = from.y, t = t, lvl = L, travel = true,
          acts = { { k = "R", link = l.id, li = l.idx, side = side, kind = kind, quest = toName, dest = toName, from = fromName,
            toMap = to.map, toX = to.x, toY = to.y, toCont = to.cont, cross = true } } })
        last = nil
      end
    end
    -- 1.5.00012 (A093 5): Flug auf dem gleichen Kontinent als eigener Schritt am Flugmeister (wie in der Leveling Route)
    if ns.DUNG_FLUG ~= false and prev.c and n.c and prev.c == n.c and ns.TravelBest and ns.TravelDesc then
      local ft = V11F.Fly(prev, n, speed)
      local w = (ns.WalkYards and ns.WalkYards(prev, n)) or math.sqrt((prev.wx - n.wx) ^ 2 + (prev.wy - n.wy) ^ 2) * 1.2
      if ft and ft * speed < w then
        local okT, tt, from, to, l, side = pcall(ns.TravelBest, V11F.P(prev), V11F.P(n), speed)
        if okT and tt and from and to and l then
          local kind, fromName, toName = ns.TravelDesc(l, side, from, to)
          table.insert(steps, { map = from.map, x = from.x, y = from.y, t = t, lvl = L, travel = true,
            acts = { { k = "R", link = l.id, li = l.idx, side = side, kind = kind, quest = toName, dest = toName, from = fromName,
              toMap = to.map, toX = to.x, toY = to.y, toCont = to.cont, cross = false, spell = to.spell } } })
          last = nil
          V11F.nFly = (V11F.nFly or 0) + 1
        end
      end
    end
    t = t + Dist(prev, n) / speed + n.dur
    local acts
    if n.kind == "D" then
      acts = n.acts or {}
    elseif n.kind == "O" then
      acts = { { k = "O", qid = n.qid, quest = n.quest, obj = n.obj, count = n.count } }
    else
      acts = { { k = n.kind, qid = n.qid, quest = n.quest, who = n.who } }
    end
    if #acts == 0 then
      -- 1.3zg (Pr 08:15 Lua Fehler MiniRoute 79): Eingang ohne Ziele (alles schon fertig) wird kein eigener Schritt
    elseif last and last.map == n.map and Dist(last, n) < 25 then
      for _, a in ipairs(acts) do table.insert(last.acts, a) end
    else
      last = { map = n.map, x = n.x, y = n.y, c = n.c, wx = n.wx, wy = n.wy, acts = {}, t = t, lvl = L, dungeon = (n.kind == "D") and d.name or nil }
      for _, a in ipairs(acts) do table.insert(last.acts, a) end
      table.insert(steps, last)
    end
    prev = n
  end
  -- 1.5.00012 (A093 5): Rueckkehr in die Leveling Route. Weg vom letzten Schritt zum gemerkten Schritt der Leveling Route
  -- zaehlt in die Zeit (info.back), die Leveling Route geht danach dort weiter (ProfileBackToLevel)
  local back = 0
  if ns.DUNG_FLUG ~= false and prev and prev.c then
    local db = ns.db
    local lo = (db and db.profiles and db.profiles.level and db.profiles.level.opt) or (db and db.opt and not db.opt.extra and db.opt) or nil
    local ls = lo and lo.steps and lo.steps[lo.idx or 1]
    local lc, lwx, lwy
    if ls and ls.map and ns.MapWorld then lc, lwx, lwy = ns.MapWorld(ls.map, ls.x or 0.5, ls.y or 0.5) end
    if lc then
      local okB, yd = pcall(Dist, prev, { c = lc, wx = lwx, wy = lwy, map = ls.map, x = ls.x, y = ls.y })
      if okB and yd then back = yd / speed; t = t + back end
    end
  end
  for _, s in ipairs(steps) do s.c, s.wx, s.wy = nil, nil, nil end
  if ns.TestLog then
    DungLogOnce(d.name, "flug", ("%s: Fluege %d, Rueckkehr zur Leveling Route %d s"):format(tostring(d.name), V11F.nFly or 0, math.floor(back)))
    V11F.nFly = 0
    local kc = {}
    for _, n in ipairs(order) do kc[n.kind] = (kc[n.kind] or 0) + 1 end
    DungLogOnce(d.name, "sum", ("%s: %d Schritte, Annehmen %d, Eingang %d, Ziele draussen %d, Abgaben %d (Knoten %d, in Reihenfolge %d)"):format(
      tostring(d.name), #steps, kc.A or 0, kc.D or 0, kc.O or 0, kc.T or 0, #nodes, #order))
  end
  return steps, { title = TR"Dungeon: " .. d.name, quests = count, sec = t, target = d.max, back = back }
end

-- Route als Text
function ns.DungeonRouteLines(steps)
  local out = {}
  for i, s in ipairs(steps) do
    local parts = {}
    for _, a in ipairs(s.acts) do
      if a.dungeon then table.insert(parts, TR"|cffff66ccIm Dungeon:|r " .. (a.quest or "?"))
      elseif a.k == "O" then table.insert(parts, ("|cffff66cc%s|r x%d"):format(a.obj or a.quest or "?", a.count or 1))
      elseif a.k == "A" then table.insert(parts, (TR"|cffff9030Annehmen|r %s"):format(a.quest or "?"))
      else table.insert(parts, (TR"|cff40ff90Abgeben|r %s"):format(a.quest or "?")) end
    end
    local where = s.dungeon and (TR"|cffffd100Eingang " .. s.dungeon .. "|r") or ns.ZoneName(s.map)
    table.insert(out, ("%d. %s  |cff9d9d9d(%s)|r"):format(i, table.concat(parts, ", "), where))
  end
  return out
end

-- gehoert die Quest zu einem Dungeon? (fuer den Knopf Dungeon Quests in der normalen Route)
-- Questie legt Dungeon Quests unter die Gebiets Nummer des Dungeons ab
function ns.IsDungeonQuest(qid)
  -- 17.9: "x and f()" gab nur qdb zurueck, zdb war immer nil und keine Quest galt als Dungeon Quest
  local qdb, zdb
  if ns.QDBAccess then qdb, zdb = ns.QDBAccess() end
  if not (qdb and zdb and zdb.private and type(zdb.private.dungeons) == "table") then return false end
  local ok, z = pcall(qdb.QueryQuestSingle, qid, "zoneOrSort")
  if not ok or type(z) ~= "number" or z <= 0 then return false end
  local e = zdb.private.dungeons[z]
  if e == nil then return false end
  if type(e) == "table" and NOT_DUNGEON[e[1]] then return false end
  return true
end

-- 1.4i (P160 Punkt 2): Ort einer Quest nur auf der Karte zeigen (keine Route, kein Pfeil). Der Punkt bleibt, bis die
-- Karte zu geht. Karte oeffnet sich auf der Zone (nur ausserhalb vom Kampf)
local pinHooked = false
function ns.ShowTempPin(map, x, y, name)
  if not (map and x and y) then return end
  ns.tempPin = { map = map, x = x, y = y, name = name }
  if WorldMapFrame and not pinHooked then
    pinHooked = true
    WorldMapFrame:HookScript("OnHide", function() ns.tempPin = nil end)
  end
  if WorldMapFrame and not (InCombatLockdown and InCombatLockdown()) then
    if not WorldMapFrame:IsShown() then pcall(ShowUIPanel, WorldMapFrame) end
    pcall(WorldMapFrame.SetMapID, WorldMapFrame, map)
  end
  if ns.Draw then ns.Draw() end
  -- 1.5.00021 (A132 1, S 00:39: Markierung sehr unauffaellig): dazu ein grosser pulsierender Ring mit Namen auf der Karte
  if ns.TEMP_PIN_RING ~= false then pcall(ns.TempPinRing, map, x, y, name) end
  if ns.TestLog then ns.TestLog("KARTE", ("Punkt gezeigt: %s Karte %s %.3f,%.3f"):format(tostring(name), tostring(map), x, y)) end
end

-- Ring auf der Weltkarte: liegt auf der Karten Flaeche (zoomt mit), nur sichtbar wenn die Karte diese Zone zeigt
local ring
function ns.TempPinRing(map, x, y, name)
  local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
  local canvas = sc and sc.Child
  if not canvas then return end
  if not ring then
    ring = CreateFrame("Frame", nil, canvas)
    ring:SetSize(96, 96)
    ring:SetFrameStrata("HIGH")
    ring.glow = ring:CreateTexture(nil, "OVERLAY")
    ring.glow:SetAllPoints(); ring.glow:SetTexture("Interface\\Cooldown\\star4"); ring.glow:SetBlendMode("ADD")
    ring.glow:SetVertexColor(1, 0.85, 0.1, 1)
    ring.dot = ring:CreateTexture(nil, "OVERLAY", nil, 2)
    ring.dot:SetSize(28, 28); ring.dot:SetPoint("CENTER")
    ring.dot:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
    ring.txt = ring:CreateFontString(nil, "OVERLAY", ns.FontName and ns.FontName("GameFontNormalLarge") or "GameFontNormalLarge")
    ring.txt:SetPoint("TOP", ring, "BOTTOM", 0, 6); ring.txt:SetTextColor(1, 0.85, 0.1)
    ring.txt:SetShadowOffset(2, -2)
    local ag = ring:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local sca = ag:CreateAnimation("Scale")
    if sca.SetScaleFrom then sca:SetScaleFrom(0.7, 0.7); sca:SetScaleTo(1.3, 1.3) elseif sca.SetScale then sca:SetScale(1.6, 1.6) end
    sca:SetDuration(0.7)
    local al = ag:CreateAnimation("Alpha")
    if al.SetFromAlpha then al:SetFromAlpha(1); al:SetToAlpha(0.45) end
    al:SetDuration(0.7)
    ring.ag = ag
    ring:SetScript("OnUpdate", function(self, el)
      self.t = (self.t or 0) + el
      if self.t < 0.25 then return end
      self.t = 0
      local p = ns.tempPin
      local show = p and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID() == p.map
      if not show then self.glow:Hide(); self.dot:Hide(); self.txt:Hide(); if not p then self:Hide() end; return end
      local w, h = canvas:GetWidth(), canvas:GetHeight()
      local sc0 = 1 / math.max(0.2, canvas:GetEffectiveScale() / UIParent:GetEffectiveScale())
      self:SetScale(sc0)
      self:ClearAllPoints(); self:SetPoint("CENTER", canvas, "TOPLEFT", p.x * w / sc0, -p.y * h / sc0)
      self.glow:Show(); self.dot:Show(); self.txt:Show()
    end)
  end
  ring.txt:SetText(name or "")
  ring.t = 1
  ring:Show()
  if ring.ag and not ring.ag:IsPlaying() then ring.ag:Play() end
end

-- 1.4i (P160 Punkt 2, S: "eine Angabe wie lange die Questreihe gehen koennte"): grobe Dauer einer Kette, nur offene
-- Quests. Je Quest DCH.QUEST_S fuer die Ziele, dazu der Weg von Geber zu Geber (Luftlinie mal DCH.PATH bei deinem Tempo),
-- anderer Kontinent DCH.CONT_S. Ergebnis Sekunden (ca), nil ohne Daten
ns.DCH = { QUEST_S = 300, PATH = 1.3, CONT_S = 600 }
function ns.ChainEstimate(chain)
  if not (chain and #chain > 0) then return nil end
  local speed = (ns.PlanSpeed and ns.PlanSpeed()) or 7
  local total, prev, n = 0, nil, 0
  for _, c in ipairs(chain) do
    if c.st ~= "done" then
      n = n + 1
      total = total + ns.DCH.QUEST_S
      local q = ns.DungeonQuestInfo(c.id)
      if q.gm and prev then
        local d = ns.WorldDistXY and ns.WorldDistXY(prev[1], prev[2], prev[3], q.gm, q.gx, q.gy)
        total = total + (d and d * ns.DCH.PATH / speed or ns.DCH.CONT_S)
      end
      if q.gm then prev = { q.gm, q.gx, q.gy } end
    end
  end
  return n > 0 and total or nil, n
end

-- 1.5.00012 (A093 4, Sim Szenario Dungeon Route): Dungeon Route ohne Fenster starten, fuer Sim und Test.
-- /klgdung <Name oder Teil> laedt die Route wie der Knopf "Route folgen". Log DUNG "Start: ..."
function ns.DungeonRouteStart(name)
  name = type(name) == "string" and name:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
  if name == "" then ns.Print(TR"Dungeon Name fehlt: /klgdung <Name>"); return false end
  -- Index noch nicht gebaut (laeuft in Stuecken): erst bauen, dann nochmal
  if not ns.dungeons and ns.BuildDungeonIndex then
    ns.BuildDungeonIndex(function() if ns.dungeons then ns.DungeonRouteStart(name) end end)
    return false
  end
  local hit
  for _, d in ipairs(ns.dungeons or {}) do
    local nm = tostring(d.name or ""):lower()
    if nm == name then hit = d; break end
    if not hit and nm:find(name, 1, true) then hit = d end
  end
  if not hit then ns.Print(TR"Kein Dungeon gefunden: " .. name); return false end
  local steps, info = ns.DungeonRoute(hit)
  if not steps then ns.Print(TR"Keine Route: " .. tostring(info)); return false end
  info.dungeonRoute = true
  ns.OptLoad(steps, info)
  ns.db.opt.dungeonRoute, ns.db.opt.dungeonName = true, hit.name
  if ns.TestLog then ns.TestLog("DUNG", ("Start: %s, %d Schritte, %d s, Rueckkehr %d s"):format(tostring(hit.name), #steps, math.floor(info.sec or 0), math.floor(info.back or 0))) end
  return true
end
SLASH_KLGDUNG1 = "/klgdung"
SlashCmdList.KLGDUNG = function(msg) ns.DungeonRouteStart(msg) end
