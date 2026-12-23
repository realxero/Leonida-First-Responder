-- Leonida First Responder: fixed data of the patrol car shop. It used to be learned in game (colours of passing cars, parts of cars
-- the player saw); since 2026-12-21 the shop learns nothing and these values (the learned state of 2026-12-21) are shipped.
-- paints: the PAINT1 items of the 16 colours; items: model -> { slot = item } the shop knows besides the kits.
return {
    paints = {
        { name = "WHITE", item = "BF536A49", r = 255, g = 255, b = 255 },
        { name = "SILVER", item = "7AE9878C", r = 178, g = 178, b = 183 },
        { name = "GREY", item = "0CE57BBB", r = 111, g = 114, b = 120 },
        { name = "BEIGE", item = "E4E3B01A", r = 191, g = 183, b = 160 },
        { name = "BROWN", item = "BF296D8C", r = 69, g = 51, b = 40 },
        { name = "DARK RED", item = "F0C0647B", r = 51, g = 0, b = 0 },
        { name = "RED", item = "D03471E1", r = 125, g = 0, b = 23 },
        { name = "ORANGE", item = "1C5BBF5A", r = 230, g = 162, b = 22 },
        { name = "YELLOW", item = "4177F85D", r = 217, g = 166, b = 0 },
        { name = "GREEN", item = "2696908F", r = 125, g = 166, b = 116 },
        { name = "DARK GREEN", item = "27E2751E", r = 4, g = 69, b = 26 },
        { name = "TEAL", item = "903994B7", r = 14, g = 75, b = 79 },
        { name = "BLUE", item = "94FC6378", r = 154, g = 186, b = 197 },
        { name = "DARK BLUE", item = "0A5CB938", r = 17, g = 45, b = 105 },
        { name = "PURPLE", item = "360CC493", r = 80, g = 57, b = 139 },
        { name = "PINK", item = "0640CAF8", r = 179, g = 82, b = 134 },
    },
    items = {
        ["0225A12A"] = { ["8AC08784"] = "118EC0A0", ["FDB508CB"] = "686A9B65" },
        ["2349C98F"] = { ["216993EA"] = "6714C937", ["805D8F10"] = "BFAA7DA1", ["8AC08784"] = "623B70B6", ["FDB508CB"] = "75C3687D" },
        ["3405B7E9"] = { ["805D8F10"] = "BAB23FD2", ["8AC08784"] = "623B70B6", ["FDB508CB"] = "E5516571" },
        ["3FEF4C16"] = { ["FDB508CB"] = "07446F7B" },
        ["5D528CAE"] = { ["216993EA"] = "D50A2E64", ["8AC08784"] = "08A9C1B0", ["FDB508CB"] = "E99C8FA2" },
        ["9079F6FE"] = { ["8AC08784"] = "08A9C1B0", ["FDB508CB"] = "E99C8FA2" },
        ["9626C217"] = { ["216993EA"] = "8DD2C3F7", ["7057084C"] = "F6D9884D", ["8AC08784"] = "08A9C1B0", ["FDB508CB"] = "3942E5ED" },
        ["D376E60B"] = { ["8AC08784"] = "3FA393C3", ["FDB508CB"] = "CD483452" },
        ["FE63D53A"] = { ["805D8F10"] = "3B016380", ["8AC08784"] = "EFF664BE", ["FDB508CB"] = "7EDEED60" },
    },
}
