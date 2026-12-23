-- Leonida First Responder: the dispatch calls, as data. Loaded by leonida_responder.luau
-- with require(); add a call here, no code needed.
--
-- Fields of a call:
--   id            unique word; the radio plays "kind_<id>" if that clip exists
--   title, brief  what dispatch says (brief ending " near you." / " in your area."
--                 is rewritten to name the place when the call is across the map)
--   weight        how often it comes up compared to the others (default 1)
--   voice         a dispatch clip to borrow when the call has none of its own: "disturbance_2" plays kind_disturbance_2
--   flee          chance the driver does not simply comply (see moods)
--   moods         optional exact chances { flee_early, flee_late, stall }; the rest
--                 complies. Without it the moods come from flee.
--   warrant, contraband   chances for the driver's record
--   stolen, dui, violation  flags the record and the citation checks use
--   start_pursuit the chase starts as soon as the suspect is found
--   record        fixed record fields, e.g. { license = "Suspended" }
--   far           false = always near the player (default: a place 300 m - 1.5 km away)
--   places        kinds of place the call happens at: gas, shop, bank, bar, auto, gym
--   require_place do not offer the call without finding a matching point of interest
--   shootout      { team one, team two }; zero in team two means hostility toward the officer
--   high_risk     reported armed threat eligible for SWAT; shootouts are always eligible
--   weapons       repeating list of native weapon IDs for the scripted actors
--   day, night    weight factor by the game clock (night = 21:00 - 5:00)
--   twists        { { chance, after, text, record, mood } }: dispatch passes on a new
--                 report while you look for the suspect (one per call)
-- scene        "accident": no suspect; two traffic cars are staged as a crash (lib/leonida_responder/missions/scene.luau)
-- Calls on foot (lib/leonida_responder/suspects/foot.luau):
--   on_foot       the suspect is a pedestrian; walk up and talk
--   crime         "theft" | "drunk" | "disturbance" | "suspicious"
--   drunk         the person has been drinking (like dui, without the car)
--   carry_item    { text, arrest, theft, chance }: what a frisk finds
--   arrest_chance chance the crime alone justifies an arrest (e.g. threats)
--   other_party   a second person near the suspect gives a statement (lib/leonida_responder/suspects/other_party.luau)
--   fight         the two fight until the officer arrives
--   party_title, party_says  { guilty = {..}, clean = {..} }: what they say, by whether the suspect can be arrested
local calls = {
    {
        id = "traffic", title = "Infraction au code de la route", weight = 3,
        brief = "Un conducteur vient de griller un feu rouge.",
        flee = 0.08, warrant = 0.08, contraband = 0.2, violation = true,
        twists = { { chance = 0.2, text = "L'appelant ajoute : le conducteur avait l'air ivre.", record = { bac = 0.11, dui = true } } },
    },
    {
        id = "reckless", title = "Conducteur imprudent", weight = 2,
        brief = "Un conducteur accelere et se faufile dans la circulation a proximite de chez vous.",
        moods = { flee_early = 0.2, flee_late = 0.1, stall = 0.2 },
        warrant = 0.1, contraband = 0.25, violation = true,
    },
    {
        id = "stolen", title = "Vehicule vole", weight = 2,
        brief = "Une voiture declaree volee a ete apercue.",
        flee = 0.5, warrant = 0.15, contraband = 0.3, stolen = true, night = 1.5,
        twists = { { chance = 0.3, text = "Mise a jour : la voiture volee a ete utilisee dans un vol. Attendez-vous a ce que le suspect s'enfuie.",
            mood = "flee_early", record = { warrant = true, warrant_for = "Vol a main armee" } } },
    },
    {
        id = "dui", title = "Conducteur possiblement ivre", weight = 2,
        brief = "Les appelants signalent une voiture qui traverse une voie.",
        moods = { flee_early = 0.1, flee_late = 0.1, stall = 0.25 },
        warrant = 0.05, contraband = 0.15, dui = true, night = 3, day = 0.5,
    },
    {
        id = "hitrun", title = "Delit de fuite", weight = 1.5,
        brief = "Une voiture est partie apres un accident.",
        moods = { flee_early = 0.35, flee_late = 0.2, stall = 0.1 },
        warrant = 0.15, contraband = 0.2, violation = true,
        twists = { { chance = 0.3, text = "Temoin : le conducteur sentait l'alcool.", record = { bac = 0.13, dui = true } } },
    },
    {
        id = "suspended", title = "Permis suspendu", weight = 1.5,
        brief = "Un lecteur de plaque a signale un conducteur dont le permis a ete suspendu.",
        moods = { flee_early = 0.1, flee_late = 0.15, stall = 0.15 },
        warrant = 0.1, contraband = 0.15, record = { license = "Suspended" },
    },
    {
        id = "expired", title = "Immatriculation expiree", weight = 1.5,
        brief = "Un lecteur de plaques a signale une voiture dont l'immatriculation est expiree.",
        moods = { flee_early = 0.05, flee_late = 0.05, stall = 0.2 },
        warrant = 0.05, contraband = 0.1, record = { registration = "Expired" },
    },
    {
        id = "fugitive", title = "Fugitif recherche", weight = 1.2,
        brief = "Un conducteur muni d'un mandat d'arret actif a ete repere.",
        flee = 0.4, warrant = 1.0, contraband = 0.4,
    },
    {
        id = "pursuit", title = "Poursuite en cours", weight = 1.8,
        brief = "Les unites ont besoin d'aide : un suspect s'enfuit a grande vitesse.",
        flee = 1.0, warrant = 0.5, contraband = 0.5, start_pursuit = true,
    },
    {
        id = "pursuit_join", title = "10-80 - Renfort poursuite", weight = 2.4, high_risk = true,
        brief = "Deux patrouilles poursuivent deja un vehicule en fuite. Rejoignez les unites engagees.",
        flee = 1.0, warrant = 0.8, contraband = 0.35, start_pursuit = true, join_pursuit = true,
        stolen = true,
    },
    {
        id = "robbery", title = "Suspect de vol a main armee", weight = 1, night = 1.5, high_risk = true,
        brief = "Un magasin vient d'etre cambriole. Le suspect est parti a bord d'une voiture et pourrait etre arme.",
        moods = { flee_early = 0.55, flee_late = 0.25, stall = 0.05 },
        warrant = 0.7, contraband = 0.6, stolen = true,
        record = { warrant = true, warrant_for = "Vol a main armee", carry = { text = "une arme de poing chargee", arrest = true } },
        twists = { { chance = 0.5, text = "Mise a jour : le suspect serait arme. Soyez prudent.", mood = "flee_early" } },
    },
    {
        -- Always ends in a shoot-out: the driver pulls over, gets a pistol from the native plugin and shoots at you
        -- (record.shoots, see lib/leonida_responder/suspects/armed.luau). Without the plugin it is a fist fight.
        id = "shooter", title = "Tireur : coups de feu", weight = 0.7, night = 1.3, high_risk = true,
        brief = "Des coups de feu ont ete tires depuis une voiture. Le conducteur est arme et dangereux. Abordez avec prudence.",
        flee = 0.0, warrant = 1.0, contraband = 0.0,
        record = { warrant = true, warrant_for = "Agression avec une arme mortelle", armed = true, shoots = true,
            carry = { text = "une arme de poing chargee", arrest = true } },
    },
    {
        id = "roadrage", title = "Agression au volant", weight = 1.2,
        brief = "Deux conducteurs se battent sur la route.",
        moods = { flee_early = 0.1, flee_late = 0.3, stall = 0.3 },
        warrant = 0.05, contraband = 0.2, violation = true,
        twists = { { chance = 0.35, text = "Appelant : le conducteur a sorti quelque chose qui ressemblait a une arme a feu.",
            record = { contraband = { text = "une arme de poing non enregistree", arrest = true } } } },
    },
    {
        id = "racing", title = "Course sauvage", weight = 1.25, night = 3, day = 0.55,
        brief = "Des appelants signalent deux voitures en course dans la rue.",
        moods = { flee_early = 0.55, flee_late = 0.15, stall = 0.1 },
        warrant = 0.1, contraband = 0.2, violation = true,
    },
    {
        id = "driveoff", title = "Carburant impaye", weight = 1.3, places = { "gas" },
        brief = "Un chauffeur a fait le plein et est reparti sans payer.",
        moods = { flee_early = 0.25, flee_late = 0.2, stall = 0.25 },
        warrant = 0.1, contraband = 0.15, violation = true,
    },
    {
        id = "accident", title = "Accident de la route", weight = 1.6, scene = "accident",
        brief = "Une collision entre deux voitures a ete signalee pres de chez vous. Quelqu'un pourrait etre blesse.",
        warrant = 0.05, contraband = 0.05,
    },

    {
        id = "getaway", title = "Vehicule de fuite", weight = 1.15, night = 1.8,
        brief = "Une voiture quitte les lieux d'un vol. Retrouvez-la avant que le conducteur ne disparaisse.",
        places = { "bank", "shop" }, violation = true, warrant = 0.3,
        moods = { flee_early = 0.3, flee_late = 0.35, stall = 0.15 },
        twists = { { chance = 0.65, text = "Mise a jour : le proprietaire confirme que la voiture a ete volee.",
            record = { stolen = true }, mood = "flee_late" } },
    },
    {
        id = "road_hazard", title = "Carambolage au carrefour", weight = 1.0, scene = "accident",
        brief = "Deux vehicules bloquent un carrefour. Interrogez les conducteurs et demandez les secours necessaires.",
        places = { "gas", "shop", "auto" }, warrant = 0.05, contraband = 0.05,
    },
    {
        id = "bag_snatch", title = "Vol a l'arrache", weight = 1.3, on_foot = true, crime = "theft",
        brief = "Un temoin signale un vol de sac. Le suspect est parti a pied. Interceptez-le et retrouvez le sac.",
        places = { "shop", "bank", "gym" }, moods = { stall = 0.35 }, warrant = 0.15,
        carry_item = { text = "un sac signale vole", arrest = true, theft = true, chance = 0.8 },
    },

    {
        id = "gang_crossfire", title = "Fusillade entre bandes", weight = 1.55, night = 1.7,
        brief = "Deux groupes se tirent dessus. Rendez-vous sur place et securisez le secteur.",
        places = { "bar", "auto" }, require_place = true, shootout = { 2, 2 },
        weapons = { "pistol", "smg", "pistol", "shotgun" }, warrant = 0.6,
    },
    {
        id = "parking_ambush", title = "Embuscade au parking", weight = 1.35,
        brief = "Trois suspects armes ont ete signales sur un parking. Plusieurs temoins ont entendu des tirs.",
        places = { "shop", "auto", "gas" }, require_place = true, shootout = { 3, 0 },
        weapons = { "shotgun", "pistol", "smg" }, warrant = 0.6,
    },
    {
        id = "gang_reckoning", title = "Reglement de comptes", weight = 1.15, night = 1.6,
        brief = "Deux bandes s'affrontent. Plusieurs suspects armes ont ete vus a l'exterieur.",
        places = { "bar", "bank", "auto" }, require_place = true, shootout = { 3, 2 },
        weapons = { "smg", "pistol", "shotgun", "smg", "pistol" }, warrant = 0.6,
    },

    {
        id = "gas_exchange", title = "Echange de tirs a la station-service", weight = 1.35,
        brief = "Plusieurs temoins signalent des tirs entre deux groupes sur le parking d'une station-service.",
        places = { "gas" }, require_place = true, shootout = { 3, 3 },
        weapons = { "pistol", "smg", "pistol", "shotgun", "pistol", "smg" },
    },
    {
        id = "shop_hold_up", title = "Tirs devant un commerce", weight = 1.35,
        brief = "Un vol a main armee a degenere. Le central signale plusieurs suspects armes a l'exterieur du commerce.",
        places = { "shop" }, require_place = true, shootout = { 4, 0 }, warrant = 0.7,
        weapons = { "shotgun", "pistol", "smg", "pistol" },
    },
    {
        id = "workshop_clash", title = "Affrontement pres d'un atelier", weight = 1.15, night = 1.4,
        brief = "Deux groupes armes s'affrontent pres d'un atelier automobile. Rendez-vous sur place.",
        places = { "auto" }, require_place = true, shootout = { 4, 4 },
        weapons = { "smg", "pistol", "shotgun", "pistol", "shotgun", "pistol", "smg", "pistol" },
    },
    {
        id = "bar_exchange", title = "Coups de feu a la sortie d'un bar", weight = 1.2, night = 1.6,
        brief = "Une altercation a la sortie d'un bar s'est transformee en fusillade. Des temoins sont encore dans le secteur.",
        places = { "bar" }, require_place = true, shootout = { 3, 2 },
        weapons = { "pistol", "smg", "shotgun", "pistol", "smg" },
    },
    {
        id = "bank_alert", title = "Alerte armee a la banque", weight = 1.2,
        brief = "L'alarme d'une banque a retenti. Le central confirme des coups de feu a l'exterieur.",
        places = { "bank" }, require_place = true, shootout = { 5, 0 }, warrant = 0.7,
        weapons = { "smg", "pistol", "shotgun", "pistol", "smg" },
    },
    {
        id = "street_clash", title = "Fusillade dans le quartier", weight = 1.55,
        brief = "Le central recoit plusieurs appels pour des coups de feu. Deux groupes sont encore sur place.",
        places = { "shop", "bar", "auto", "gas" }, require_place = true, shootout = { 4, 3 },
        weapons = { "shotgun", "pistol", "smg", "pistol", "smg", "shotgun", "pistol" },
    },

    -- on foot ------------------------------------------------------------------
    {
        id = "wrongway", title = "Conducteur a contresens", weight = 1.1, night = 2,
        brief = "Un conducteur circule a contresens sur une voie a sens unique.",
        moods = { flee_early = 0.15, flee_late = 0.1, stall = 0.2 },
        warrant = 0.08, contraband = 0.15, violation = true,
        twists = { { chance = 0.3, text = "Le conducteur semble confus, possible ivresse.", record = { bac = 0.12, dui = true } } },
    },
    {
        id = "officerdown", title = "11-99 - Policier en detresse", weight = 1.1, high_risk = true, officerdown = true,
        brief = "Alarme de detresse ! Des policiers essuient des tirs. Renfort immediat demande.",
        shootout = { 5, 0 }, weapons = { "rifle", "smg", "shotgun", "pistol" }, require_place = true,
    },
    {
        id = "patrol_ambush", title = "Embuscade contre une patrouille", weight = 1.35, high_risk = true,
        brief = "Une patrouille est prise sous le feu de plusieurs suspects. Portez assistance aux policiers pieges.",
        require_place = true, shootout = { 5, 0 }, weapons = { "rifle", "smg", "shotgun", "pistol" }, scene_support = "police",
        places = { "auto", "gas", "shop", "bar" },
    },
    {
        id = "swat_assist", title = "Renfort tactique NOOSE", weight = 1.25, high_risk = true,
        brief = "Des agents du NOOSE sont engages contre un groupe lourdement arme. Renforcez leur dispositif.",
        require_place = true, shootout = { 6, 0 }, weapons = { "rifle", "smg", "shotgun", "rifle", "pistol" }, scene_support = "swat",
        places = { "bank", "auto", "shop", "bar" },
    },
    {
        id = "shoplift", title = "Vol a l'etalage", weight = 2, on_foot = true, day = 1.5, night = 0.6,
        brief = "Un magasin signale un voleur a l'etalage qui vient de sortir.",
        places = { "shop" }, require_place = true, crime = "theft",
        moods = { stall = 0.3 }, warrant = 0.15, contraband = 0.1,
        carry_item = { text = "marchandises impayees du magasin", arrest = true, theft = true, chance = 0.8 },
    },
    {
        id = "drunk", title = "Ivresse publique", weight = 1.5, on_foot = true, night = 2.5, day = 0.4,
        brief = "Une personne ivre derange les gens.",
        places = { "bar" }, crime = "drunk", drunk = true,
        moods = { stall = 0.4 }, warrant = 0.05, contraband = 0.1,
        twists = { { chance = 0.3, text = "Appelant : la personne vient de bousculer quelqu'un.", record = { crime_arrest = true } } },
    },
    {
        id = "disturbance", title = "Trouble a l'ordre public", weight = 1.5, on_foot = true, night = 1.5,
        brief = "Quelqu'un crie et menace les gens.",
        places = { "bar", "shop", "gas" }, crime = "disturbance", arrest_chance = 0.4,
        moods = { stall = 0.5 }, warrant = 0.1, contraband = 0.15,
    },
    {
        id = "suspicious", title = "Personne suspecte", weight = 1.2, on_foot = true, night = 1.5,
        brief = "Les appelants signalent que quelqu'un fouille dans les voitures garees.",
        places = { "bank", "shop", "gas", "auto" }, crime = "suspicious",
        moods = { stall = 0.3 }, warrant = 0.3, contraband = 0.35,
        carry_item = { text = "un slim jim et un tournevis", arrest = false, chance = 0.4 },
    },
    {
        id = "weapon", title = "Individu arme", weight = 0.9, on_foot = true, night = 1.5, high_risk = true,
        brief = "Les appelants signalent un homme montrant une arme de poing.",
        places = { "bar", "shop", "gas" }, crime = "disturbance", arrest_chance = 0.6,
        moods = { stall = 0.5 }, warrant = 0.2, contraband = 0.2,
        carry_item = { text = "une arme de poing chargee sans permis", arrest = true, chance = 0.85 },
        twists = { { chance = 0.4, text = "Mise a jour : l'homme est agite et toujours arme. Abordez avec precaution.", record = { crime_arrest = true } } },
    },
    {
        id = "dealing", title = "Trafic de stupefiants presume", weight = 1, on_foot = true, night = 2, day = 0.5,
        brief = "Les appelants signalent des personnes echangeant des colis.",
        places = { "bank", "shop", "gas", "bar" }, crime = "suspicious",
        moods = { stall = 0.4 }, warrant = 0.25, contraband = 0.3,
        carry_item = { text = "un sachet de pilules sans ordonnance", arrest = true, chance = 0.6 },
    },
    {
        id = "trespass", title = "Intrusion", weight = 1, on_foot = true,
        brief = "Le proprietaire signale une personne sur une propriete privee proche de chez vous.",
        places = { "auto", "shop", "bank" }, crime = "disturbance", arrest_chance = 0.25,
        moods = { stall = 0.4 }, warrant = 0.1, contraband = 0.1,
    },
    {
        id = "domestic", title = "Violence conjugale", weight = 1.3, night = 1.6, voice = "disturbance_2",
        on_foot = true, crime = "disturbance", arrest_chance = 0.55, other_party = true, far = false,
        brief = "Un voisin signale des cris et une dispute violente entre deux personnes pres de chez vous.",
        moods = { stall = 0.5, flee_late = 0.1 }, warrant = 0.15, contraband = 0.1,
        party_title = "VICTIME",
        party_says = {
            guilty = { "Il m'a frappee quand j'ai voulu partir. Je veux porter plainte.",
                "Elle m'a jete une bouteille dessus. Regardez mon bras.",
                "Il m'a pousse contre la voiture et m'a pris mon telephone." },
            clean = { "On s'est disputes, c'est tout. Personne n'a ete touche.",
                "C'etait juste des cris, on se calmait deja. Je ne porte pas plainte." },
        },
    },
    {
        id = "fight", title = "Bagarre en cours", weight = 1.4, night = 1.8, day = 0.7, voice = "disturbance_2",
        on_foot = true, crime = "disturbance", arrest_chance = 0.6, other_party = true, fight = true,
        brief = "Deux personnes se battent sur la voie publique.",
        places = { "bar", "gas", "shop" }, moods = { stall = 0.4, flee_early = 0.15 }, warrant = 0.15, contraband = 0.15,
        party_title = "AUTRE PARTIE",
        party_says = {
            guilty = { "Il m'a frappe le premier, sans raison. Je veux porter plainte.",
                "Elle m'est tombee dessus a la sortie. Tout le monde l'a vue." },
            clean = { "On s'est bouscules, ca va. Je ne porte pas plainte.",
                "C'etait une bagarre entre nous deux, on est quittes." },
        },
    },
    {
        id = "burglary", title = "Cambriolage", weight = 1.2, night = 2, day = 0.6, voice = "trespass",
        on_foot = true, crime = "theft",
        brief = "Une alarme s'est declenchee et un temoin voit quelqu'un sortir par une fenetre.",
        places = { "shop", "auto", "bank" }, require_place = true,
        moods = { stall = 0.3, flee_early = 0.25 }, warrant = 0.25, contraband = 0.2,
        carry_item = { text = "un pied-de-biche et des bijoux voles", arrest = true, theft = true, chance = 0.75 },
        twists = { { chance = 0.35, text = "Mise a jour : le proprietaire confirme qu'il manque de l'argent et des bijoux.", record = { crime_arrest = true } } },
    },
    {
        id = "vandalism", title = "Degradations", weight = 1.1, night = 1.7, voice = "disturbance",
        on_foot = true, crime = "disturbance", arrest_chance = 0.5,
        brief = "Quelqu'un tague des facades et casse des vitres.",
        places = { "shop", "gas", "auto" }, moods = { stall = 0.4, flee_early = 0.2 }, warrant = 0.1, contraband = 0.1,
        carry_item = { text = "des bombes de peinture et un marteau", arrest = false, chance = 0.7 },
    },
}

local variants = {
    traffic = { "Un automobiliste vient de bruler un feu rouge.", "Signalement d'un vehicule qui ne respecte pas les feux." },
    reckless = { "Des temoins signalent une conduite dangereuse.", "Un vehicule coupe la route aux autres conducteurs a vive allure." },
    stolen = { "Un vehicule vole vient d'etre repere.", "Un lecteur de plaque signale une voiture volee dans le secteur." },
    dui = { "Un conducteur ne tient pas sa voie. Ivresse possible.", "Un automobiliste signale un conducteur possiblement alcoolise." },
    hitrun = { "Delit de fuite confirme dans le secteur.", "Un conducteur a quitte les lieux d'un accident." },
    suspended = { "Un conducteur sous suspension de permis a ete repere.", "Controle de plaque positif pour permis suspendu." },
    expired = { "Un vehicule circule avec une immatriculation expiree.", "Le controle de plaque signale des papiers perimes." },
    fugitive = { "Un individu recherche par la justice a ete localise en voiture.", "Mandat actif sur un conducteur dans le secteur." },
    pursuit = { "Une unite signale un refus d'obtemperer en cours.", "Un vehicule en fuite necessite une patrouille supplementaire." },
    robbery = { "Vol a main armee confirme. Un suspect a pris la fuite en voiture.", "Une unite recherche le vehicule d'un braquage." },
    shooter = { "Des tirs sont signales depuis une voiture.", "Un tireur mobile menace les passants. Intervention prioritaire." },
    roadrage = { "Une altercation entre conducteurs a ete signalee.", "Deux automobilistes se disputent sur la chaussee." },
    racing = { "Des voitures participent a une course illegale.", "Signalement de vehicules en course a grande vitesse." },
    driveoff = { "Le gerant signale un depart sans payer a la pompe.", "Carburant impaye. Le suspect a quitte la station." },
    accident = { "Collision signalee, une unite est demandee.", "Deux vehicules sont impliques dans un accident." },
    shoplift = { "Un commercant signale un vol a l'etalage.", "Un suspect a quitte un magasin sans payer." },
    drunk = { "Une personne alcoolisee perturbe les passants.", "Ivresse manifeste sur la voie publique." },
    disturbance = { "Des temoins signalent une altercation a proximite.", "Un trouble a l'ordre public necessite une unite." },
    suspicious = { "Une personne au comportement suspect est signalee.", "Des habitants demandent un controle d'individu suspect." },
    weapon = { "Des temoins ont apercu une personne munie d'une arme.", "Individu arme dans le secteur. Intervention prioritaire." },
    dealing = { "Activite de trafic de stupefiants signalee.", "Un temoin signale un echange de produits suspects." },
    trespass = { "Un proprietaire signale une intrusion.", "Presence non autorisee sur une propriete privee." },
    domestic = { "Dispute violente entre deux personnes signalee par un voisin.", "Un appelant entend des coups et des cris a cote." },
    fight = { "Plusieurs temoins signalent une bagarre.", "Deux individus en viennent aux mains dans le secteur." },
    burglary = { "Alarme d'intrusion declenchee dans le secteur.", "Un temoin signale un cambrioleur en train de fuir a pied." },
    vandalism = { "Des degradations sont en cours sur des facades.", "Un commercant signale quelqu'un qui casse des vitres." },
}
for _, c in calls do
    c.more = variants[c.id] or { "Le central confirme le signalement. " .. c.brief, c.title .. ". Une unite est demandee." }
end
return calls
