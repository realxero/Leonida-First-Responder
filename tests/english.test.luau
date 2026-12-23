local T = require("vise_test")

-- Lines seen in French in an English game on 2026-12-22, and the reasons they were missed.
T.test("english: capitals, amounts, nested items and prompt updates", function()
    local L = require("leonida_responder/langues/locale")
    T.truthy(L.select("en"))
    -- templates in capitals
    T.equal(L.text("PLAQUE YWX N28"), "PLATE YWX N28")
    -- a label followed by its amount
    T.equal(L.text("Passer un feu rouge ($150)"), "Running a red light ($150)")
    T.equal(L.text("Permis de conduire expire ($120)"), "Expired driver's license ($120)")
    -- a document status that is the same word in both languages
    T.equal(L.text("EXPIRE"), "EXPIRED")
    -- prompts whose text changes after they are made
    T.equal(L.text("PRENDRE SON SERVICE"), "GO ON DUTY")
    T.equal(L.text("Conducteur, sortez du vehicule"), "Driver, step out of your vehicle")
    T.equal(L.text("Montrez vos mains"), "Show me your hands")
    -- a court line: charge -> item, three levels deep
    local court = L.text("Kayla LaRue charge de delit de fuite. Abandonne faute de preuves : possession: a bag of pills with no prescription (pas de vehicle search).")
    T.truthy(string.find(court, "Dropped for lack of evidence", 1, true) ~= nil)
    T.truthy(string.find(court, "pas de", 1, true) == nil)
end)

-- From the vise.log of the first English session (2026-12-22).
T.test("english: license lines, XP reasons, double translation", function()
    local L = require("leonida_responder/langues/locale")
    T.truthy(L.select("en"))
    T.equal(L.text("Tammy Ortega. Permis : SUSPENDU. Aucun antecedent."), "Tammy Ortega. License: SUSPENDED. No priors.")
    T.equal(L.text("Tammy Rourke. Permis : VALIDE. Antecedents : 3."), "Tammy Rourke. License: VALID. Priors: 3.")
    -- a row translated once, then again by the panel that draws it, keeps its capital
    T.equal(L.text(L.text("Test de depistage")), "Drug test")
    T.equal(L.text("witnessed speed, la voiture s'est arretee"), "witnessed speed, the car stopped")
    T.equal(L.text("NOOSE: sur place."), "NOOSE: on scene.")
end)
