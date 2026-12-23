// Police uniform on the player's own body: which items leave and enter the outfit copy.
// Same rules as "op uniform" of leonida_native 0.4.23 (its source is not in this repository, the rules were read from
// the shipped plugin). No game access here: everything goes through `Ops`, so tests/own_body_test.cpp runs offline.
#pragma once

#include "scarlett.hpp"

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <string>
#include <vector>

namespace ln {

struct Piece {
    std::uint32_t coll = 0u;          // the officer copy it comes from, 0 = wear nothing in these slots
    std::vector<std::uint32_t> slots; // category hashes
};

struct BodyResult {
    bool changed = false; // false: a list was empty, nothing touched
    int in = 0, refused = 0, out = 0;
};

// "65607:9925C067,119F1244;0:D49A5421" -> pieces
inline std::vector<Piece> parse_pieces(const std::string& text)
{
    std::vector<Piece> pieces;
    std::size_t at = 0u;
    while (at < text.size()) {
        std::size_t end = text.find(';', at);
        if (end == std::string::npos) end = text.size();
        const std::string one = text.substr(at, end - at);
        at = end + 1u;
        const auto colon = one.find(':');
        if (colon == std::string::npos) continue;
        Piece p;
        p.coll = static_cast<std::uint32_t>(std::strtoul(one.c_str(), nullptr, 10));
        const char* c = one.c_str() + colon + 1u;
        while (*c != 0) {
            char* stop = nullptr;
            const auto slot = static_cast<std::uint32_t>(std::strtoul(c, &stop, 16));
            if (stop == c) break;
            p.slots.push_back(slot);
            c = *stop == ',' ? stop + 1 : stop;
            if (*stop != ',') break;
        }
        pieces.push_back(std::move(p));
    }
    return pieces;
}

inline bool has_slot(const std::vector<std::uint32_t>& slots, std::uint32_t slot)
{
    return std::find(slots.begin(), slots.end(), slot) != slots.end();
}

inline bool has_item(const std::vector<OutfitItem>& items, std::uint32_t item)
{
    return std::any_of(items.begin(), items.end(), [item](const OutfitItem& it) { return it.item == item; });
}

// Tops, trousers and shoes: when the game refuses one of these, the player keeps the own clothes in the free slots.
inline bool essential_slot(std::uint32_t slot)
{
    switch (slot) {
    case 0x1B3E549Cu: // shirts
    case 0xB7174333u: // tshirts
    case 0x1D4C528Au: // pants
    case 0x917311A8u: // shorts
    case 0x777EC6EFu: // boots
    case 0xD7C6BADDu: // shoes
        return true;
    default:
        return false;
    }
}

// own = the player's own outfit (says what is body), current = the copy being changed, officer = the clothes.
// Ops: bool insert(item, variant), bool remove(item)                         on the copy
//      bool piece(coll, items&)                                              an officer copy
//      bool now(items&)                                                      the copy as it is now
//      void left_out(const OutfitItem&), void refused(const OutfitItem&)     log
template <typename Ops>
BodyResult dress_own_body(const std::vector<OutfitItem>& own, const std::vector<OutfitItem>& current,
                          const std::vector<OutfitItem>& officer, const std::vector<Piece>& pieces, Ops& ops)
{
    BodyResult r;
    const auto kind = [](const OutfitItem& it) {
        const char* name = "";
        return item_kind(it, &name);
    };
    std::vector<OutfitItem> body;
    for (const auto& it : own)
        if (kind(it) != Kind::Clothing && it.slot != 0u) body.push_back(it);
    if (body.empty() || current.empty() || officer.empty()) return r;
    r.changed = true;

    std::vector<OutfitItem> taken_off;
    for (const auto& it : current) {
        if (has_item(body, it.item) || !ops.remove(it.item)) continue;
        ++r.out;
        if (kind(it) == Kind::Clothing) taken_off.push_back(it);
    }
    for (const auto& it : body)
        if (!has_item(current, it.item) && !ops.insert(it.item, it.variant)) ++r.refused;

    std::vector<std::uint32_t> worn;
    bool missing = false;
    for (const auto& it : officer) {
        const Kind k = kind(it);
        if (k == Kind::Body) continue;
        if (k == Kind::Unknown) {
            ops.left_out(it);
        } else if (ops.insert(it.item, it.variant)) {
            ++r.in;
            worn.push_back(it.slot);
        } else {
            ++r.refused;
            missing = missing || essential_slot(it.slot);
            ops.refused(it);
        }
    }
    if (missing)
        for (const auto& it : taken_off)
            if (!has_slot(worn, it.slot)) (void)ops.insert(it.item, it.variant);

    for (const Piece& p : pieces) {
        std::vector<OutfitItem> put, now;
        if (p.coll != 0u) {
            if (!ops.piece(p.coll, put)) continue;
            std::erase_if(put, [&p](const OutfitItem& it) { return !has_slot(p.slots, it.slot); });
            if (put.empty()) continue;
        }
        if (!ops.now(now)) continue;
        std::vector<OutfitItem> swapped;
        for (const auto& it : now) {
            if (!has_slot(p.slots, it.slot) || !ops.remove(it.item)) continue;
            swapped.push_back(it);
            ++r.out;
        }
        bool all = true;
        for (const auto& it : put) {
            if (ops.insert(it.item, it.variant)) {
                ++r.in;
            } else {
                ++r.refused;
                all = false;
            }
        }
        if (!all)
            for (const auto& it : swapped) (void)ops.insert(it.item, it.variant);
    }
    return r;
}

} // namespace ln
