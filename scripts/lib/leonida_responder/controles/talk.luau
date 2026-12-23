-- Leonida First Responder: what people say and how they behave when they are stopped.
-- Every person gets a personality (polite, annoyed, panicked, cocky, tired, chatty,
-- drunk) the first time they talk. It colours every answer. A person who lies tells
-- a different story when asked twice; an honest one sticks to it. More questions than
-- before, answers drawn from bigger pools, an opening line when a person on foot stops,
-- and a chance that a guilty person on foot runs (see lib/leonida_responder/suspects/foot.luau).
-- Replaces V.answer (checks module) and V.foot_answer (foot module); loaded after both.

type Record = any

return function(M: any)
    local C: any, V: any = M.C, M.V
    local pick, rand, log = M.pick, M.rand, M.log

    -- ---------------------------------------------------------------------
    -- Personalities
    -- ---------------------------------------------------------------------
    C.PERSONAS = {
        polite = {
            pre = { "", "", "Bien sur, officier. ", "Oui monsieur. ", "Bien sur. " },
            tell = { "" },
            open = { "Oui, officier ? Puis-je vous aider?", "Bonsoir, officier.", "Bonsoir. Quelque chose ne va pas ?" },
            flee = 0.6,
        },
        annoyed = {
            pre = { "Serieusement ? ", "Pouah. ", "Allez... ", "Est-ce qu'on fait vraiment ca ? ", "" },
            tell = { " (roule les yeux)", " (croise les bras)", "" },
            open = { "Et maintenant ?", "Y a-t-il un probleme ?", "J'ai des endroits ou aller, officier." },
            flee = 0.9,
        },
        panicked = {
            pre = { "Je-je... ", "Oh mon Dieu, ", "S'il vous plait, ", "Euh, euh, ", "" },
            tell = { " (les mains tremblent)", " (la voix craque)", " (continue de regarder autour de lui)", " (transpiration)" },
            open = { "Je n'ai rien fait ! ...Je jure.", "Ah non. Ah non, non, non.", "Est-ce a propos de... non, ce n'est pas possible." },
            flee = 1.6,
        },
        cocky = {
            pre = { "He. ", "Ecoute, mon pote, ", "Detendez-vous, officier. ", "Tu sais qui je suis ? Non? ", "" },
            tell = { " (sourit)", " (se recule)", " (hausse les epaules)" },
            open = { "Quelque chose que je peux faire pour toi ?", "Tu as un probleme avec moi ?", "Faites vite." },
            flee = 0.8,
        },
        tired = {
            pre = { "*soupire* ", "Longue journee... ", "Honnetement ? ", "Mm. ", "" },
            tell = { " (se frotte les yeux)", " (baille)", "" },
            open = { "Qu'est-ce que c'est ?", "Faites vite, s'il vous plait.", "Ouais ? Que se passe-t-il?" },
            flee = 0.3,
        },
        chatty = {
            pre = { "Oh, ", "Alors, histoire drole, ", "Eh bien, ", "Tu vois, ", "" },
            tell = { "", "" },
            tail = { " Quoi qu'il en soit, comment se passe votre nuit, officier ?", " Il fait beau ce soir, hein ?", " Je parle beaucoup quand je suis nerveux, desole.",
                "", "" },
            open = { "He, officier ! Super soiree, n'est-ce pas ?", "Ah salut ! Je pensais juste a vous les gars. Pas comme ca!" },
            flee = 0.5,
        },
        drunk = {
            pre = { "Hic- ", "He, officier... ", "Chut, ", "Ahh, ", "" },
            tell = { " (balancements, insultes)", " (s'appuie sur quelque chose)", " (rires de rien)" },
            open = { "Heeey... officier...", "Waouh. Salut.", "Est-ce... est-ce deja si tard ?" },
            flee = 0.5,
        },
    }

    local function persona_of(r: Record): string
        if r.persona ~= nil and C.PERSONAS[r.persona] ~= nil then
            return r.persona
        end
        local p: string
        if r.bac ~= nil and r.bac >= 0.05 and rand() < 0.7 then
            p = "drunk"
        else
            local nervous = r.nervous == true
            local bag = {
                { "polite", 0.24 }, { "annoyed", 0.18 }, { "panicked", if nervous then 0.30 else 0.06 },
                { "cocky", 0.14 }, { "tired", 0.12 }, { "chatty", 0.12 },
            }
            local total = 0.0
            for _, e in bag do
                total += e[2]
            end
            local roll = rand() * total
            p = "polite"
            for _, e in bag do
                roll -= e[2]
                if roll < 0 then
                    p = e[1]
                    break
                end
            end
        end
        r.persona = p
        return p
    end
    V.persona_of = persona_of

    -- wraps an answer in the person's manner
    local function style(r: Record, text: string): string
        local P = C.PERSONAS[persona_of(r)]
        local tr = if V.locale ~= nil then V.locale.text else function(value) return value end
        local pre = pick(P.pre)
        local tail = if P.tail ~= nil then pick(P.tail) else ""
        r.last_pieces = { pre, text, tail } -- spoken by radio/npc_voice.luau
        local out = tr(pre) .. tr(text)
        if P.tail ~= nil then
            out ..= tr(tail)
        end
        local tell = pick(P.tell)
        if tell == "" and r.nervous and rand() < 0.5 then
            tell = " (avoids eye contact)"
        end
        return out .. tr(tell)
    end

    -- what the person said before about `key`; an honest person repeats it, a liar
    -- often tells something else (the officer can catch that)
    local function memo(r: Record, key: string, pool: { string }): (string, boolean)
        r.said = r.said or {}
        local prev = r.said[key]
        if prev ~= nil and (r.honest or rand() < 0.35) then
            return prev, false
        end
        local choice = pick(pool)
        for _ = 1, 4 do
            if choice ~= prev then
                break
            end
            choice = pick(pool)
        end
        r.said[key] = choice
        return choice, prev ~= nil and choice ~= prev
    end

    local SLIP = " (hesitates, the story changes)"

    -- ---------------------------------------------------------------------
    -- Car stops
    -- ---------------------------------------------------------------------
    C.QUESTIONS = {
        "Sais-tu pourquoi je t'ai arrete ?",
        "Ou vas-tu ?",
        "As-tu bu ce soir ?",
        "Y a-t-il quelque chose d'illegal dans la voiture ?",
        "Est-ce votre voiture ?",
        "D'ou viens-tu ?",
        "Avec qui etais-tu ce soir ?",
        "En etes-vous sur ?",
    }

    local DEST = { "Just heading home.", "Going to work.", "Picking up a friend.", "Grabbing some food.", "To the gym.",
        "My sister's place.", "To the store, we're out of milk.", "Meeting someone downtown.", "The late shift starts soon.",
        "Nowhere in particular, just driving." }
    local FROM = { "From work.", "From a friend's place.", "The gym.", "I was at dinner.", "From my parents' house.",
        "A restaurant downtown.", "The beach.", "I was visiting someone.", "Church, believe it or not.",
        "From the mall." }
    local WITH = { "Nobody, just me.", "A couple of friends.", "My girlfriend.", "Coworkers.", "My brother.",
        "Nobody you know.", "My kid was with me earlier.", "A guy from work." }
    local WHY_NO = { "No idea, officer.", "Was I speeding?", "I didn't do anything wrong.",
        "Is it my taillight? It's been acting up.", "I honestly have no clue.", "Did I miss a sign?",
        "Is something wrong with the car?", "Everyone was driving like that." }
    local WHY_YES = { "Yeah... I know, I messed up.", "The light was already red. I know.",
        "I saw your lights too late, sorry.", "Probably the way I was driving, yeah." }
    local DRINK_YES = { "A couple of beers.", "Two... maybe three drinks.", "Just wine with dinner.", "A few at a friend's place." }
    local DRINK_NO = { "No, nothing, I swear.", "Just water.", "Not a drop.", "I'm the designated driver tonight." }
    local DRINK_LITE = { "One beer with dinner, hours ago.", "A glass of wine, long ago.", "A beer, around lunch." }
    local DRINK_CLEAN = { "No, officer.", "Never when I drive.", "Only coffee.", "I don't drink." }
    local NOTHING = { "No, nothing.", "Check if you want, there is nothing.", "Of course not.", "What? No." }
    local OWN_YES = { "Yes, it's mine.", "Yes. The registration is in the glove box.", "Yes, I've had it for years.",
        "It's mine, why?" }
    local OWN_STOLEN_HONEST = { "It's... a friend's car.", "I borrowed it. Sort of.", "It's my cousin's. He said it's fine." }
    local OWN_STOLEN_LIE = { "Yeah, it's mine.", "Of course it's mine.", "Bought it last year." }

    function V.answer(r: Record, kind: any, q: number): string
        r.said = r.said or {}
        local text: string
        local slip = false
        if q == 1 then
            if kind.violation and r.honest then
                text = pick(WHY_YES)
            else
                text = pick(WHY_NO)
            end
        elseif q == 2 then
            text, slip = memo(r, "dest", DEST)
        elseif q == 3 then
            if r.bac >= 0.05 then
                text = pick(if r.honest then DRINK_YES else DRINK_NO) .. " (probleme d'elocution, odeur d'alcool)"
            elseif r.bac > 0 then
                text = pick(DRINK_LITE)
            else
                text = pick(DRINK_CLEAN)
            end
        elseif q == 4 then
            local item = r.contraband or r.carry
            if item ~= nil and r.honest then
                text = pick({ "...there's %s.", "D'accord, d'accord. %s. Ce n'est pas le mien.", "Je devrais vous dire : %s la-dedans." })
                text = string.format(text, item.text)
            else
                text = pick(NOTHING)
            end
        elseif q == 5 then
            if r.stolen then
                text = pick(if r.honest then OWN_STOLEN_HONEST else OWN_STOLEN_LIE) .. " (je ne peux pas nommer le proprietaire)"
            else
                text = pick(OWN_YES)
            end
        elseif q == 6 then
            text, slip = memo(r, "from", FROM)
        elseif q == 7 then
            text, slip = memo(r, "with", WITH)
        else
            -- "Are you sure about that?" asks the last question again
            local last = r.last_q
            if last == nil or last == 8 then
                text = "Sur de quoi ?"
            elseif r.honest or rand() < 0.5 then
                text = pick({ "Oui, j'en suis sur.", "Oui. Pourquoi continuez-vous a demander ?", "Je te l'ai deja dit." })
            else
                -- a liar wavers: the memo draws a new story for destination / origin / company
                local key = if last == 2 then "dest" elseif last == 6 then "from" elseif last == 7 then "with" else nil
                if key ~= nil then
                    r.said[key] = nil
                    local pool = if key == "dest" then DEST elseif key == "from" then FROM else WITH
                    text = "... En fait, " .. pick(pool)
                    slip = true
                else
                    text = pick({ "Oui, j'en suis sur.", "Ouais. Ouais, je pense que oui." }) .. " (regarde ailleurs)"
                end
            end
        end
        if q ~= 8 then
            r.last_q = q
        end
        return style(r, text) .. (if slip then (if V.locale ~= nil then V.locale.text(SLIP) else SLIP) else "")
    end

    -- ---------------------------------------------------------------------
    -- People on foot
    -- ---------------------------------------------------------------------
    C.FOOT_QUESTIONS = {
        "Que fais-tu ici ?",
        "As-tu bu ?",
        "Avez-vous pris quelque chose dans un magasin ?",
        "Y a-t-il quelque chose d'illegal sur vous ?",
        "Ou habites-tu ?",
        "Avez-vous vu ce qui s'est passe ici ?",
        "En etes-vous sur ?",
    }

    local DOING = {
        default = { "Rien, monsieur l'agent.", "Je me promene.", "Je vaque a mes occupations.", "Je vais retrouver un ami.",
            "J'attends le bus.", "Je prends l'air." },
        suspicious = { "J'attends un ami.", "Je cherche ma voiture.", "Je fais un tour.", "J'ai perdu mes cles par ici.",
            "C'est interdit de rester ici ?" },
        disturbance_honest = { "C'est lui qui a commence. Je me defendais.", "Il l'a bien cherche.",
            "D'accord, j'ai hausse le ton. Pardon." },
        disturbance = { "Je ne criais pas. Je parle comme ca.", "Il ne s'est rien passe.", "Demandez-leur." },
        drunk = { "Je profite de la soiree.", "Je vais rentrer... plus tard.", "Je m'amuse, c'est tout." },
        theft = { "Je fais mes courses, comme tout le monde.", "Je sors du magasin.", "Je cherchais quelque chose." },
    }
    local STORE_NO = { "Non, je n'ai rien pris.", "Verifiez les cameras, j'ai paye.", "Bien sur que non.", "J'ai juste regarde." }
    local STORE_YES = { "J'allais payer...", "C'est tombe dans mon sac, je vous jure.", "D'accord. Je n'avais pas l'argent." }
    local SAW = { "Je n'ai rien vu.", "Ca criait, puis plus rien.", "Quelqu'un est parti en courant par la.",
        "Je viens d'arriver.", "Je ne veux pas d'ennuis." }
    local FOOT_LIE_LIVE = { "Dans le coin.", "Pas loin.", "A quelques rues d'ici.", "Euh, chez un ami en ce moment." }

    function V.foot_answer(r: Record, q: number): string
        r.said = r.said or {}
        local text: string
        local slip = false
        if q == 1 then
            local crime = r.crime
            if crime == "disturbance" then
                text = pick(if r.honest then DOING.disturbance_honest else DOING.disturbance)
            elseif crime == "suspicious" then
                text = pick(DOING.suspicious)
            elseif crime == "drunk" then
                text = pick(DOING.drunk)
            elseif crime == "theft" then
                text = pick(DOING.theft)
            else
                text = pick(DOING.default)
            end
        elseif q == 2 then
            if r.bac >= 0.05 then
                text = pick(if r.honest then { "Quelques verres au bar, et alors ?", "Un couple. C'est un pays libre.",
                    "Peut-etre un de trop." } else { "Pas une goutte.", "Juste un soda.", "Non." }) .. " (probleme d'elocution, odeur d'alcool)"
            else
                text = pick({ "Non, officier.", "Seulement du cafe.", "Pas ce soir.", "Non. Pourquoi, j'ai l'air ivre ?" })
            end
        elseif q == 3 then
            if r.carry ~= nil and r.carry.theft then
                text = pick(if r.honest then STORE_YES else STORE_NO)
            else
                text = pick(STORE_NO)
            end
        elseif q == 4 then
            if r.carry ~= nil and r.honest then
                text = pick({ "... J'ai %s.", "D'accord. %s. N'en faites pas une grosse affaire.", "Dans ma poche : %s." })
                text = string.format(text, r.carry.text)
            else
                text = pick({ "Non, rien.", "Cherchez-moi si vous voulez.", "Je suis propre.", "Qu'est-ce que tu insinues ?" })
            end
        elseif q == 5 then
            if r.honest ~= false and (r.honest or r.warrant ~= true) then
                text = "j'habite a " .. tostring(r.address) .. "."
            else
                text, slip = memo(r, "live", FOOT_LIE_LIVE)
            end
        elseif q == 6 then
            text, slip = memo(r, "saw", SAW)
        else
            local last = r.last_q
            if last == nil or last == 7 then
                text = "Sur de quoi ?"
            elseif r.honest or rand() < 0.5 then
                text = pick({ "Oui, j'en suis sur.", "Oui. Pourquoi continuez-vous a demander ?", "Je te l'ai deja dit." })
            else
                local key = if last == 5 then "live" elseif last == 6 then "saw" else nil
                if key ~= nil then
                    r.said[key] = nil
                    local pool = if key == "live" then FOOT_LIE_LIVE else SAW
                    text = "... En fait, " .. pick(pool)
                    slip = true
                else
                    text = pick({ "Oui, j'en suis sur.", "Ouais. Ouais, je pense que oui." }) .. " (regarde ailleurs)"
                end
            end
        end
        if q ~= 7 then
            r.last_q = q
        end
        return style(r, text) .. (if slip then (if V.locale ~= nil then V.locale.text(SLIP) else SLIP) else "")
    end

    -- the first words of a person on foot who stops for the officer
    function V.opener(r: Record): string
        return pick(C.PERSONAS[persona_of(r)].open)
    end

    -- ---------------------------------------------------------------------
    -- Does a person on foot run? Guilty and scared people do, now and then.
    -- ---------------------------------------------------------------------
    -- readiness to run, 0..0.65 (used by lib/leonida_responder/suspects/mind.luau as the person's stress limit)
    function V.foot_flee_will(r: Record): number
        local guilty = r.carry ~= nil or r.crime_arrest == true or (r.bac ~= nil and r.bac >= C.LEGAL_BAC)
            or r.crime == "disturbance" or r.warrant == true
        local chance = if guilty then 0.3 else 0.03
        if r.warrant == true then
            chance += 0.2
        end
        if r.crime_arrest == true then
            chance += 0.15
        end
        chance *= C.PERSONAS[persona_of(r)].flee
        return math.min(chance, 0.65)
    end

    function V.roll_foot_flee(r: Record): boolean
        local guilty = r.carry ~= nil or r.crime_arrest == true or (r.bac ~= nil and r.bac >= C.LEGAL_BAC)
            or r.crime == "disturbance" or r.warrant == true
        local chance = if guilty then 0.3 else 0.03
        if r.warrant == true then
            chance += 0.2
        end
        if r.crime_arrest == true then
            chance += 0.15
        end
        chance *= C.PERSONAS[persona_of(r)].flee
        local run = rand() < math.min(chance, 0.65)
        log(string.format("foot flee roll: %s, persona %s, chance %.2f", tostring(run), tostring(r.persona), chance))
        return run
    end
end
