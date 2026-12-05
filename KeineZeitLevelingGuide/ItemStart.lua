local ADDON, ns = ...
local TR = ns.TR
-- 1.5.00008 (A067 Stufe 2, S Ja 18:47): Drop Schritt im Spiel und Lernen fuer die Daten.
-- Drop Schritt: Kills an den Droppern zaehlen (nur eigene oder vom Begleiter, dann hast du Loot Recht). Kommt das Item
-- nach den geplanten Kills oder der Zeit nicht, ist der Schritt fertig, die Quest kommt in db.dropMiss und wird nicht mehr
-- als eigener Schritt geplant (nur noch als Hinweis "nebenbei"). Log Zeilen DROP (fuer die Raten, K fuehrt sie zusammen).
-- Geber Lernen: Quests ohne Geber in Questie und ohne Daten Korrektur: beim Annehmen NPC oder Objekt und Ort ins Log
-- (Zeile GEBER), K fuehrt sie in die Daten Korrektur (DKGiver).

local function Log(kind, txt) if ns.TestLog then ns.TestLog(kind, txt) end end
local function Now() return GetTime and GetTime() or 0 end

-- ---------- Drop Schritt ----------
local watch = CreateFrame and CreateFrame("Frame") or nil
local function NpcId(guid)
  if type(guid) ~= "string" then return nil end
  local typ, _, _, _, _, id = strsplit("-", guid)
  return (typ == "Creature" or typ == "Vehicle") and tonumber(id) or nil, typ, tonumber(id)
end
-- 1.5.00016 (A114, S 16:36 "Blizzard hat eine Aktion blockiert: RegisterEvent"): das Kampflog ist auf Forever fuer
-- Addons gesperrt (siehe DebugLog 1.1 P57). Kill jetzt ueber die XP Meldung (CHAT_MSG_COMBAT_XP_GAIN) und das Ziel,
-- das gerade tot ist (target oder mouseover). Kein Kampflog mehr
local function WatchOn(on)
  if not watch then return end
  if on then watch:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN") else watch:UnregisterEvent("CHAT_MSG_COMBAT_XP_GAIN") end
end
if watch then
  watch:SetScript("OnEvent", function()
    local a = ns.dropAct
    if not a then WatchOn(false); return end
    local id
    for _, u in ipairs({ "target", "mouseover" }) do
      -- 1.5.00019 (A121): Unit Abfragen ueber ns.Api.U (geheime Werte = nil)
      local AU = ns.Api and ns.Api.U
      if AU and AU(UnitExists, u) and AU(UnitIsDead, u) then id = NpcId((AU(UnitGUID, u))); if id then break end end
    end
    if not id then return end
    for _, n in ipairs(a.npcs or {}) do
      if n == id then a.kills = (a.kills or 0) + 1; return end
    end
  end)
end
-- vom Optimizer gerufen, wenn der Drop Schritt der aktuelle ist
function ns.DropStart(a)
  if ns.dropAct == a then return end
  ns.dropAct = a
  a.t0 = a.t0 or Now()
  WatchOn(true)
end
local function Ende(a)
  if ns.dropAct == a then ns.dropAct = nil; WatchOn(false) end
end
function ns.DropGot(a)
  if a.dropLogged then return end
  a.dropLogged = true
  Log("DROP", ("bekommen | q %s | item %s | kills %d | plan %d | sek %d | npcs %s"):format(tostring(a.qid), tostring(a.item),
    a.kills or 0, a.dropN or 0, math.floor(Now() - (a.t0 or Now())), table.concat(a.npcs or {}, ",")))
  Ende(a)
end
function ns.DropMissed(a)
  if not a.t0 then return false end
  local n = a.dropN or 10
  local zeit = math.max(120, (a.pdur or n * 30) * 1.5)
  if (a.kills or 0) < n and Now() - a.t0 < zeit then return false end
  if ns.db then
    ns.db.dropMiss = ns.db.dropMiss or {}
    ns.db.dropMiss[a.qid] = time and time() or 1
  end
  if not a.dropLogged then
    a.dropLogged = true
    Log("DROP", ("kein Drop | q %s | item %s | kills %d | plan %d | sek %d | npcs %s"):format(tostring(a.qid), tostring(a.item),
      a.kills or 0, n, math.floor(Now() - a.t0), table.concat(a.npcs or {}, ",")))
    if ns.Print then ns.Print(TR"Kein Drop, weiter. Die Quest kommt später vielleicht nochmal nebenbei.") end
  end
  Ende(a)
  return true
end

-- ---------- Geber Lernen ----------
local geb = CreateFrame and CreateFrame("Frame") or nil
local last
if geb then
  geb:RegisterEvent("QUEST_DETAIL")
  geb:RegisterEvent("QUEST_ACCEPTED")
  geb:SetScript("OnEvent", function(_, ev, a1, a2)
    if ev == "QUEST_DETAIL" then
      local guid = UnitGUID("npc") or UnitGUID("questnpc")
      local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
      local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
      local x, y = nil, nil
      if pos then x, y = pos:GetXY() end
      last = { guid = guid, name = UnitName("npc") or UnitName("questnpc"), map = map, x = x, y = y, t = Now() }
      return
    end
    local qid = (type(a2) == "number" and a2) or (type(a1) == "number" and a1 > 100 and a1) or nil
    if not (qid and last and Now() - last.t < 120) then return end
    if not (ns.GeberFehlt and ns.GeberFehlt(qid)) then return end
    ns.geberGelernt = ns.geberGelernt or {}
    if ns.geberGelernt[qid] then return end
    ns.geberGelernt[qid] = true
    local _, typ, id = NpcId(last.guid)
    Log("GEBER", ("q %d | %s %s | %s | map %s | x %.4f | y %.4f"):format(qid, tostring(typ or "?"), tostring(id or "?"),
      tostring(last.name or "?"), tostring(last.map or "?"), last.x or 0, last.y or 0))
  end)
end
