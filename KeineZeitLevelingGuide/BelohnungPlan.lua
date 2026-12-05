local ADDON, ns = ...
-- 1.5.10042 (A161, S 17:49): Belohnungen einplanen auch ohne den Reiter Ausruestung. Vorher suchte das Addon Upgrade Quests
-- (ns.GearScan, Questie Belohnungen gegen deine Ausruestung) nur, wenn du die Seite Ausruestung offen hattest. Jetzt
-- nach dem Einloggen und bei jedem Level Aufstieg von selbst, die Route nimmt sie dann mit (q.upgrade, Kettenschutz).
-- 1.5.00025 Standard an (A172/A174: Belohnungs Vorschlag hat immer Daten). Aus mit ns.BELOHNUNG_PLAN = false
local BP = { LOGIN_S = 25, LEVEL_S = 6 }
ns.BELOHNUNG_PLAN_T = BP
local function Scan(why)
  if ns.BELOHNUNG_PLAN == false or not ns.GearScan then return end
  if ns.GearBusy and ns.GearBusy() then return end
  ns.GearScan(function(out)
    if ns.TestLog then ns.TestLog("AUSRUESTUNG", ("Belohnungen fuer die Route (%s): %d Quests"):format(why, out and #out or 0)) end
  end)
end
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_LEVEL_UP")
f:SetScript("OnEvent", function(_, ev)
  if not (C_Timer and C_Timer.After) then return end
  if ev == "PLAYER_LOGIN" then C_Timer.After(BP.LOGIN_S, function() pcall(Scan, "Login") end)
  else C_Timer.After(BP.LEVEL_S, function() pcall(Scan, "Level") end) end
end)
