local _, ns = ...
-- 1.5.00012 (A099, S 02:03): Elite Schwelle lernt aus dem Spiel. Wer Gegner leicht besiegt, bekommt Elite Quests frueher,
-- wer oft stirbt, spaeter (und rote Kill Ziele strenger). Nur allein (Gruppe zaehlt nicht), nur PvE, Fall und Wasser zaehlen
-- nicht. Langsam: erst ab 20 Kaempfen, hoechstens 1 Level Aenderung je Stunde Spielzeit, hoechstens 2 Level weg vom Standard.
-- Schalter ns.ELITE_LERNEN = false = immer Standard (2). Sim: ns.STAERKE_SIM = "stark" (0) oder "schwach" (4), /klgstaerke
local ST = {
  BASE = 2,          -- Standard Abstand: Elite Gegner Level plus 2 bis du allein planst (wie ELITE_FIX)
  MIN = 0, MAX = 4,  -- hoechstens 2 Level weg vom Standard
  MIN_FIGHTS = 20,   -- erst ab so vielen Kaempfen (allein, mit Kill)
  STEP_S = 3600,     -- hoechstens eine Aenderung je Stunde Spielzeit
  EMA = 0.05,        -- gleitender Wert je Kampf
  DECAY_S = 3600,    -- Tode und Elite Zaehler: je Stunde Spielzeit mal 0.8
  GAP_MAX_S = 90,    -- 1.5.00021 (A136): Abstand zwischen Kaempfen und Pause nur bis so lang zaehlen
  REST_PCT = 90,     -- Pause endet, wenn das Leben wieder so hoch ist
}
ns.STAERKE = ST
-- Klasse: wieviel Leben je Kampf verloren normal ist (Krieger und Schurke ohne Heilung verlieren mehr, Jaeger und Hexer
-- haben Begleiter, die tanken). leicht = hoechstens so viel, schwer = ab so viel
local CLS = {
  WARRIOR = { 40, 70 }, ROGUE = { 40, 70 },
  HUNTER = { 25, 55 }, WARLOCK = { 25, 55 },
}
local CLS_STD = { 30, 60 }

local function DB()
  local db = ns.db
  if not db then return end
  -- je Charakter (die Datei gilt fuer alle Charaktere), Schluessel ist die Spieler GUID
  local key = UnitGUID and UnitGUID("player")
  if not key then return end
  if type(db.staerke) ~= "table" then db.staerke = {} end
  local s = db.staerke[key]
  if type(s) ~= "table" then
    s = { gap = ST.BASE, fights = 0, lost = 30, killT = 15, deaths = 0, playT = 0, eW = 0, eL = 0, changeT = 0, decayT = 0 }
    db.staerke[key] = s
  end
  return s
end
-- 1.5.00019 (A121, S 20:15 Lua Fehler Staerke.lua:40 "secret number value"): alle Unit Abfragen ueber ns.Api.U (geheim oder
-- Fehler = nil), Zahlen nur, wenn sie normal sind. Fehlt ein Wert, zaehlt der Kampf nicht
local function U(f, ...) if ns.Api and ns.Api.U then return ns.Api.U(f, ...) end end
local function Num(v) if ns.Api and ns.Api.Num then return ns.Api.Num(v) end return type(v) == "number" and v or nil end
local function Solo() return not U(IsInGroup) end
local function HpPct()
  local h, m = Num((U(UnitHealth, "player"))), Num((U(UnitHealthMax, "player")))
  if h and m and m > 0 then return h * 100 / m end
  return nil
end

function ns.EliteGap()
  if ns.ELITE_LERNEN == false then return ST.BASE end
  if ns.STAERKE_SIM == "stark" then return ST.MIN end
  if ns.STAERKE_SIM == "schwach" then return ST.MAX end
  local s = DB()
  return s and s.gap or ST.BASE
end
-- rote Kill Ziele: bei schwachem Spiel strenger (Standard V11.FOE_KILL_UP 2, bei Abstand 3 dann 1, bei 4 dann 0)
local function ApplyFoe()
  local V11 = ns.V11
  if not V11 then return end
  V11.FOE_KILL_UP0 = V11.FOE_KILL_UP0 or V11.FOE_KILL_UP or 2
  local g = ns.EliteGap()
  V11.FOE_KILL_UP = math.max(0, V11.FOE_KILL_UP0 - math.max(0, g - ST.BASE))
end

local function Log(s, why)
  if not ns.TestLog then return end
  local dph = s.playT > 600 and s.deaths * 3600 / s.playT or 0
  ns.TestLog("STAERKE", ("Wert Leben %.0f%%, Kill %.0f s, Tode/h %.2f, Elite %d/%d, Kaempfe %d | %s | Elite Grenze jetzt plus %d | Pause %.0f s (%d), Abstand %.0f s (%d), Level %d")
    :format(s.lost, s.killT, dph, s.eW, s.eL, s.fights, why, ns.EliteGap(), s.pauseT or 0, s.pauseN or 0, s.gapT or 0, s.gapN or 0, UnitLevel and UnitLevel("player") or 0))
end

local function Decide(s)
  if ns.ELITE_LERNEN == false or ns.STAERKE_SIM then return end
  if s.fights < ST.MIN_FIGHTS or s.playT < 1800 then return end
  if s.playT - (s.changeT or 0) < ST.STEP_S then return end
  local _, cls = UnitClass("player")
  local lim = CLS[cls or ""] or CLS_STD
  local dph = s.deaths * 3600 / s.playT
  local old = s.gap
  local why
  if dph >= 1.0 or s.lost >= lim[2] or s.eL >= s.eW + 2 then
    if s.gap < ST.MAX then s.gap = s.gap + 1; why = "schwer (Tode, Leben oder Elite verloren), Grenze hoch" end
  elseif dph <= 0.2 and s.lost <= lim[1] and s.eL <= s.eW then
    if s.gap > ST.MIN then s.gap = s.gap - 1; why = "leicht (wenig Leben verloren, kaum Tode), Grenze runter" end
  end
  if s.gap ~= old then
    s.changeT = s.playT
    ApplyFoe()
    Log(s, why)
  end
end

-- Kampf verfolgen
local fight
local lastEnv = -99
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("UNIT_HEALTH")
f:RegisterEvent("PLAYER_TARGET_CHANGED")
-- 1.5.00016 (A114): Fall und Wasser ohne Kampflog: beim Tod gerade am Fallen oder unter Wasser (Atem Leiste) = Umwelt
f:RegisterEvent("MIRROR_TIMER_START")
f:RegisterEvent("MIRROR_TIMER_STOP")
f:RegisterEvent("PLAYER_DEAD")
f:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
f:RegisterEvent("PLAYER_LOGIN")
local function EliteTarget()
  if not (U(UnitExists, "target") and U(UnitCanAttack, "player", "target")) then return false end
  if U(UnitIsPlayer, "target") then return false end
  local c = U(UnitClassification, "target")
  return c == "elite" or c == "rareelite" or c == "worldboss"
end
f:SetScript("OnEvent", function(_, ev, a1)
  if ns.ELITE_LERNEN == false then return end
  if ev == "PLAYER_LOGIN" then C_Timer.After(5, ApplyFoe); return end
  if ev == "MIRROR_TIMER_START" then if a1 == "BREATH" then ST.breath = true end return end
  if ev == "MIRROR_TIMER_STOP" then if a1 == "BREATH" then ST.breath = nil end return end
  if ev == "PLAYER_REGEN_DISABLED" then
    -- 1.5.00021 (A136: Krieger Kill Zeit und Pause echt messen): Abstand vom letzten Kampf Ende bis hier (Suchen plus
    -- Pause), nur bis ST.GAP_MAX_S (laengere Luecken sind Laufen oder Quests). Pause laeuft noch: zaehlt bis hier
    local s0 = DB()
    if s0 and ST.endT then
      local gap = GetTime() - ST.endT
      if gap > 0 and gap <= ST.GAP_MAX_S then
        s0.gapN = (s0.gapN or 0) + 1
        s0.gapT = (s0.gapT or gap) + (gap - (s0.gapT or gap)) * ST.EMA
      end
      if ST.restT0 then ST.restT0 = nil end
    end
    ST.endT = nil
    local hp = HpPct()
    if Solo() and hp then fight = { t0 = GetTime(), hp0 = hp, minHp = hp, kills = 0, elite = EliteTarget(), pvp = false } else fight = nil end
  elseif ev == "UNIT_HEALTH" then
    if fight and a1 == "player" then local h = HpPct(); if h and h < fight.minHp then fight.minHp = h end end
    -- Pause: nach dem Kampf mit wenig Leben die Zeit bis wieder ST.REST_PCT Prozent (Essen, Verband, Warten)
    if not fight and a1 == "player" and ST.restT0 then
      local h = HpPct()
      if h and h >= ST.REST_PCT then
        local s1 = DB()
        local d = GetTime() - ST.restT0
        ST.restT0 = nil
        if s1 and d > 0 and d <= ST.GAP_MAX_S then
          s1.pauseN = (s1.pauseN or 0) + 1
          s1.pauseT = (s1.pauseT or d) + (d - (s1.pauseT or d)) * ST.EMA
        end
      end
    end
  elseif ev == "PLAYER_TARGET_CHANGED" then
    if fight and EliteTarget() then fight.elite = true end
    -- feindlicher Spieler als Ziel im Kampf: PvP, zaehlt nicht
    if fight and U(UnitIsPlayer, "target") and U(UnitCanAttack, "player", "target") then fight.pvp = true end
  elseif ev == "CHAT_MSG_COMBAT_XP_GAIN" then
    -- 1.5.00016 (A114): kein Kampflog (auf Forever gesperrt). Ein Kill ist eine XP Meldung im Kampf
    if fight then fight.kills = fight.kills + 1 end
  elseif ev == "PLAYER_DEAD" then
    local s = DB()
    if not s or not Solo() then fight = nil; return end
    local env = GetTime() - lastEnv < 3 or ST.breath or U(IsFalling) or not fight
    local pvp = fight and fight.pvp
    if not env and not pvp then
      s.deaths = s.deaths + 1
      if fight and fight.elite then s.eL = s.eL + 1 end
      Log(s, "Tod gezaehlt")
      Decide(s)
    end
    fight = nil
  elseif ev == "PLAYER_REGEN_ENABLED" then
    local s, fi = DB(), fight
    fight = nil
    if not (s and fi) or fi.pvp or not Solo() or U(UnitIsDeadOrGhost, "player") then return end
    if fi.kills < 1 then return end
    local dur = GetTime() - fi.t0
    local lost = math.max(0, fi.hp0 - fi.minHp)
    ST.endT = GetTime()
    local hpE = HpPct()
    ST.restT0 = (hpE and hpE < ST.REST_PCT) and GetTime() or nil
    s.fights = s.fights + 1
    s.lost = s.lost + (lost - s.lost) * ST.EMA
    s.killT = s.killT + (dur / fi.kills - s.killT) * ST.EMA
    if fi.elite then s.eW = s.eW + 1 end
    Decide(s)
  end
end)
-- Spielzeit allein zaehlen (alle 60 s), Zaehler langsam vergessen
C_Timer.After(10, function()
  C_Timer.NewTicker(60, function()
    if ns.ELITE_LERNEN == false then return end
    local s = DB()
    if not s or not Solo() then return end
    if U(UnitIsAFK, "player") then return end
    s.playT = s.playT + 60
    if s.playT - (s.decayT or 0) >= ST.DECAY_S then
      s.decayT = s.playT
      s.deaths, s.eW, s.eL = s.deaths * 0.8, s.eW * 0.8, s.eL * 0.8
      Log(s, "Stunde")
    end
  end)
end)

SLASH_KLGSTAERKE1 = "/klgstaerke"
SlashCmdList.KLGSTAERKE = function(msg)
  msg = (msg or ""):lower():gsub("%s+", "")
  if msg == "stark" or msg == "schwach" then ns.STAERKE_SIM = msg
  elseif msg == "aus" then ns.ELITE_LERNEN = false; ns.STAERKE_SIM = nil
  elseif msg == "normal" or msg == "an" then ns.ELITE_LERNEN = nil; ns.STAERKE_SIM = nil end
  ApplyFoe()
  local s = DB()
  if s then Log(s, "Befehl " .. (msg ~= "" and msg or "zeigen")) end
  if ns.Print then ns.Print(("Elite Grenze: Gegner Level plus %d (Lernen %s%s)"):format(ns.EliteGap(), ns.ELITE_LERNEN == false and "aus" or "an", ns.STAERKE_SIM and (", Sim " .. ns.STAERKE_SIM) or "")) end
end
