local _, ns = ...
local TR = ns.TR
-- 1.5.00016 (A116, S 16:41): "Level Route deaktiviert" je Charakter, nur mit dem Test Addon (KZLG_TEST), Schalter im Minimap
-- Menue. Deaktiviert: Pause an (keine Route, kein Navi, keine Rechnungen) und beim Einloggen eine Zeile im Chat.
-- Gespeichert in KeineZeitLevelingGuideDB.levelAus[GUID]. Andere Charaktere: die Pause, die nur von hier kam, geht wieder weg
local function Key() return UnitGUID and UnitGUID("player") end
local function Print(t) if ns.Print then ns.Print(t) end end
function ns.LevelAusOn()
  local db, k = ns.db, Key()
  return (db and k and type(db.levelAus) == "table" and db.levelAus[k]) and true or false
end
function ns.LevelAusToggle()
  local db, k = ns.db, Key()
  if not (db and k) then return end
  if type(db.levelAus) ~= "table" then db.levelAus = {} end
  local on = not db.levelAus[k]
  db.levelAus[k] = on or nil
  if on then
    db.pausedByLevelAus = true
    if ns.SetPaused then ns.SetPaused(true) end
    Print(TR"Level Route deaktiviert (nur dieser Charakter). Keine Route, kein Navi, keine Rechnung.")
  else
    db.pausedByLevelAus = nil
    if ns.SetPaused then ns.SetPaused(false) end
    Print(TR"Level Route aktiviert.")
  end
  if ns.TestLog then ns.TestLog("EINSTELLUNG", on and "Level Route deaktiviert (Minimap Menue, Test Addon)" or "Level Route aktiviert (Minimap Menue, Test Addon)") end
end
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
  C_Timer.After(3, function()
    local db = ns.db
    if not db then return end
    if ns.LevelAusOn() and ns.TestAvailable and ns.TestAvailable() then
      db.pausedByLevelAus = true
      if ns.SetPaused and not db.paused then ns.SetPaused(true) end
      Print(TR"Level Route deaktiviert fuer diesen Charakter (Minimap Menue: Level Route aktivieren).")
    elseif db.pausedByLevelAus then
      -- die Pause kam nur vom Charakter mit deaktivierter Route: hier wieder normal
      db.pausedByLevelAus = nil
      if ns.SetPaused and db.paused then ns.SetPaused(false) end
    end
  end)
end)
