-- Leonida First Responder: agencies, stations and impound lots, as data.
--
-- Edit this file to rename agencies, move or add stations; a callout pack can add its own with the API
-- (register_agencies, register_stations: CALLOUT-API.md). Coordinates come from the game (build 1.0.2.1).
--
-- agencies   id, name, short (badge text), kind ("police" | "sheriff"), uniforms (names from the locker's list,
--            the first is the agency's own; carriere/uniform.luau C.UNIFORMS), backup (the officer group backup
--            units come from in this agency's area: vice_city, vice_beach, vice_dale, leonida, west_side, kalaga;
--            renforts/backup_crew.luau; none = any)
-- stations   builtin (a unique id), agency, kind, x, y, z; name and label (a game text label the map name borrows)
--            are optional: without them the station takes the name of the nearest impound lot's area
-- impounds   place, label (game text label hash), x, y (VISE world POI catalog), agency (whose area it is: backup
--            and radio badges follow the nearest station or impound lot, so the whole map has an agency)
return {
    agencies = {
        { id = "klpd", name = "Key Lento Police Department", short = "KLPD", kind = "police", backup = "kalaga",
            uniforms = { "Key Lento Patrol", "Key Lento Marine" } },
        { id = "hpd", name = "Hamlet Police Department", short = "HPD", kind = "police",
            uniforms = { "Hamlet Patrol", "Hamlet Patrol 2" } },
        { id = "wbpd", name = "Watson Bay Police Department", short = "WBPD", kind = "police",
            uniforms = { "KC Patrol" } },
        { id = "vcpd", name = "Vice City Police Department", short = "VCPD", kind = "police", backup = "vice_city",
            uniforms = { "Vice City Patrol", "Vice City Bike", "Vice City Pilot" } },
        { id = "vbpd", name = "Vice Beach Police Department", short = "VBPD", kind = "police", backup = "vice_beach",
            uniforms = { "Vice Beach Patrol", "Vice Beach Patrol 2" } },
        { id = "mcso", name = "Mariana County Sheriff's Department", short = "MCSO", kind = "sheriff", backup = "leonida",
            uniforms = { "Leonard Sheriff Patrol", "Leonard Sheriff Patrol 2" } },
        { id = "lcso", name = "Leonard County Sheriff's Department", short = "LCSO", kind = "sheriff", backup = "leonida",
            uniforms = { "Leonard Sheriff Patrol", "Leonard Sheriff Marine", "Leonard Sheriff Pilot" } },
        { id = "uscg", name = "Southwind National Coast Guard", short = "USCG", kind = "police", backup = "kalaga",
            uniforms = { "Key Lento Marine" } },
        { id = "vdpd", name = "Vice-Dale Police Department", short = "VDPD", kind = "police", backup = "vice_dale",
            uniforms = { "Vice City Patrol" } },
        { id = "lhp", name = "Leonida Highway Patrol", short = "LHP", kind = "police", backup = "leonida",
            uniforms = { "Leonard Sheriff Patrol" } },
        { id = "pgpd", name = "Port Gellhorn Police Department", short = "PGPD", kind = "police",
            uniforms = { "KC Patrol" } },
        { id = "noose", name = "NOOSE", short = "NOOSE", kind = "police",
            uniforms = { "NOOSE SWAT - lourd", "NOOSE SWAT - leger" } },
    },
    stations = {
        -- Key Lento Police Dept., at the entrance arcade
        { builtin = "key_lento_pd", agency = "klpd", kind = "police", x = -2770.49, y = -6238.07, z = 3.83 },
        { builtin = "coast_guard_southwind", agency = "uscg", name = "Southwind National Coast Guard", label = 0x6D169DCE,
            kind = "police", x = -6233.28, y = -6804.36, z = 3.03 },
        { builtin = "watson_bay_pd", agency = "wbpd", name = "Watson Bay Police Department", label = 0x293960CF,
            kind = "police", x = -4980.97, y = -3367.13, z = 4.10 },
        { builtin = "mariana_county_so", agency = "mcso", name = "Mariana County Sheriff's Department", label = 0x0BFA5526,
            kind = "sheriff", x = -3979.07, y = -2426.96, z = 26.52 },
        { builtin = "hamlet_pd", agency = "hpd", kind = "police", x = -2662.40, y = -3541.31, z = 10.45 },
    },
    impounds = {
        { place = "Ambrosia", label = 0x6D169DCE, x = -2888.3, y = 4299.7, agency = "lcso" },
        { place = "Capri", label = 0x293960CF, x = -7095.4, y = 248.7, agency = "mcso" },
        { place = "Hamlet", label = 0x1A2BB80F, x = -2678.0, y = -3583.6, agency = "hpd" },
        { place = "Key Lento", label = 0x89928CB0, x = -2779.9, y = -6201.7, agency = "klpd" },
        { place = "Leonard County", label = 0x49D69AD9, x = 146.1, y = 4096.9, agency = "lcso" },
        { place = "Leonida", label = 0xD3BDF462, x = -2546.4, y = 7919.4, full = "Leonida Highway Patrol", agency = "lhp" },
        { place = "Port Gellhorn", label = 0xBBCE07EB, x = -6246.4, y = 3168.4, agency = "pgpd" },
        { place = "Vice Beach", label = 0x0BFA5526, x = 1344.9, y = 2573.6, agency = "vbpd" },
        { place = "Vice Beach", label = 0x1765E4E1, x = 1464.0, y = 381.6, agency = "vbpd" },
        { place = "Vice City", label = 0x6F84BD46, x = -1253.7, y = -1382.9, agency = "vcpd" },
        { place = "Vice-Dale", label = 0x1AFC6C9A, x = -743.0, y = 719.2, agency = "vdpd" },
    },
}
