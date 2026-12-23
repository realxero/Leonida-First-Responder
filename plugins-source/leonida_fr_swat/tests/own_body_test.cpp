// Offline test of the uniform operation: rules (own_body.hpp) and catalog reading (scarlett.cpp) on a fake game image.
// Run by tools/build-plugins.ps1 before leonida_fr_swat.asi is kept.
#include "../src/own_body.hpp"
#include "fake_game.hpp"

#include <chrono>

namespace {

int g_failed = 0;
void check(bool ok, const char* what)
{
    if (ok) return;
    ++g_failed;
    std::printf("ECHEC %s\n", what);
}

using Items = std::vector<ln::OutfitItem>;
constexpr std::uint32_t kShirt = 0x1B3E549Cu, kPants = 0x1D4C528Au, kBoots = 0x777EC6EFu, kHat = 0x9925C067u,
                        kHead = 0x378AD10Cu, kSkin = 0xE4AC7830u, kRig = 0x44925BFDu;

ln::OutfitItem item(std::uint32_t id, std::uint32_t slot, std::uint32_t variant = 1u)
{
    ln::OutfitItem it;
    it.item = id;
    it.slot = slot;
    it.variant = variant;
    return it;
}

struct FakeOutfit {
    Items worn;
    std::vector<std::uint32_t> refuse;
    std::vector<std::pair<std::uint32_t, Items>> officers;
    Items universe; // to give inserted items their slot
    int left = 0, no = 0;

    bool insert(std::uint32_t id, std::uint32_t variant)
    {
        if (ln::has_slot(refuse, id)) return false;
        for (const auto& u : universe)
            if (u.item == id) {
                worn.push_back(item(id, u.slot, variant));
                return true;
            }
        return false;
    }
    bool remove(std::uint32_t id) { return std::erase_if(worn, [id](const auto& it) { return it.item == id; }) != 0u; }
    bool piece(std::uint32_t coll, Items& out)
    {
        for (const auto& o : officers)
            if (o.first == coll) {
                out = o.second;
                return true;
            }
        return false;
    }
    bool now(Items& out) { out = worn; return true; }
    void left_out(const ln::OutfitItem&) { ++left; }
    void refused(const ln::OutfitItem&) { ++no; }
    bool has(std::uint32_t id) const { return ln::has_item(worn, id); }
};

const Items kOwn{item(1, kHead), item(2, kSkin), item(3, kRig), item(10, kShirt), item(11, kPants), item(12, kBoots)};
const Items kOfficer{item(101, kHead), item(103, kRig), item(110, kShirt), item(111, kPants), item(112, kBoots), item(113, kHat)};
const Items kTac{item(210, kShirt), item(213, kHat)};

FakeOutfit outfit()
{
    FakeOutfit o;
    o.worn = kOwn;
    o.officers = {{65607u, kOfficer}, {65608u, kTac}};
    for (const Items* l : {&kOwn, &kOfficer, &kTac}) o.universe.insert(o.universe.end(), l->begin(), l->end());
    return o;
}

void test_rules()
{
    {
        FakeOutfit o = outfit();
        const auto r = ln::dress_own_body(kOwn, Items(o.worn), kOfficer, {}, o);
        check(r.changed && r.in == 4 && r.out == 3 && r.refused == 0, "tenue complete : comptes");
        check(o.has(1) && o.has(2) && o.has(3), "le corps du joueur reste");
        check(!o.has(101) && !o.has(103) && o.left == 1, "ni tete ni element inconnu de l'agent");
        check(!o.has(10) && !o.has(11) && !o.has(12) && o.has(110) && o.has(113), "vetements echanges");
    }
    {   // the copy already wears a uniform: the body still comes from `own`
        FakeOutfit o = outfit();
        o.worn = {item(1, kHead), item(110, kShirt), item(111, kPants), item(113, kHat)};
        const auto r = ln::dress_own_body(kOwn, Items(o.worn), kTac, {}, o);
        check(r.out == 3 && r.in == 2 && o.has(2) && o.has(3) && o.has(210) && !o.has(110), "changement d'une tenue a l'autre");
    }
    {
        FakeOutfit o = outfit();
        o.refuse = {111u};
        const auto r = ln::dress_own_body(kOwn, Items(o.worn), kOfficer, {}, o);
        check(r.refused == 1 && o.no == 1 && o.has(11) && !o.has(10), "pantalon refuse : celui du joueur revient, seul");
    }
    {
        FakeOutfit o = outfit();
        o.refuse = {113u};
        (void)ln::dress_own_body(kOwn, Items(o.worn), kOfficer, {}, o);
        check(!o.has(10) && !o.has(11), "coiffe refusee : rien d'autre ne bouge");
    }
    {
        FakeOutfit o = outfit();
        const auto pieces = ln::parse_pieces("65608:1B3E549C,B7174333;0:9925C067;999:777EC6EF");
        check(pieces.size() == 3u && pieces[0].coll == 65608u && pieces[0].slots.size() == 2u && pieces[1].coll == 0u &&
                  pieces[1].slots[0] == kHat, "lecture des pieces");
        const auto r = ln::dress_own_body(kOwn, Items(o.worn), kOfficer, pieces, o);
        check(o.has(210) && !o.has(110), "haut pris sur l'autre service");
        check(!o.has(113) && !o.has(213), "coiffe : aucune");
        check(o.has(112), "service absent : les chaussures restent");
        check(r.in == 5 && r.out == 5, "pieces : comptes");
    }
    {
        FakeOutfit o = outfit();
        o.refuse = {210u};
        (void)ln::dress_own_body(kOwn, Items(o.worn), kOfficer, ln::parse_pieces("65608:1B3E549C"), o);
        check(o.has(110), "piece refusee : la precedente revient");
    }
    {
        FakeOutfit o = outfit();
        check(!ln::dress_own_body(kOwn, Items(o.worn), {}, {}, o).changed && o.worn.size() == kOwn.size(), "agent illisible : rien ne change");
        check(ln::parse_pieces("").empty() && ln::parse_pieces("abc;;").empty(), "pieces vides ou abimees");
    }
}

void test_reading()
{
    FakeGame game(256u);
    std::vector<FakeItem> own, officer;
    for (std::uint32_t i = 0; i < 48u; ++i) own.push_back({0x51000000u + i * 0x01010107u, i, i == 0u ? kShirt : 0x70000000u + i, {0x2D497CDBu, 0x3A57A0FCu, i + 1u}});
    for (std::uint32_t i = 0; i < 25u; ++i) officer.push_back({0x0A000000u + i * 0x03010509u, i, i == 0u ? kPants : 0x60000000u + i, {0x2D497CDBu, i == 1u ? kHead : 5u}});
    for (const auto& f : own) game.add_item(f);
    for (const auto& f : officer) game.add_item(f);
    std::vector<ln::OutfitRead> read(4);
    read[0].collection = game.set_outfit(3u, own);
    read[1].collection = game.set_outfit(4u, own);
    read[2].collection = game.set_outfit(5u, officer);
    read[3].collection = 0x00090006u; // nothing there
    const auto t0 = std::chrono::steady_clock::now();
    ln::read_outfits(read);
    const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
    check(read[0].ok && read[1].ok && read[2].ok && !read[3].ok, "tenues lisibles");
    check(read[0].items.size() == 48u && read[2].items.size() == 25u, "nombre d'articles");
    bool same = true;
    for (std::size_t i = 0; i < 48u && read[0].items.size() == 48u; ++i) {
        const auto& it = read[0].items[i];
        same = same && it.item == own[i].item && it.variant == i && it.slot == own[i].slot && it.tag_count == 3u && it.tags[2] == i + 1u;
    }
    check(same, "categories et etiquettes");
    const char* name = "";
    check(read[2].items.size() == 25u && ln::item_kind(read[2].items[0], &name) == ln::Kind::Clothing &&
              ln::item_kind(read[2].items[1], &name) == ln::Kind::Body, "vetement et corps reconnus");
    Items again;
    (void)game.set_outfit(4u, officer);
    check(ln::reread_outfit(read[1].collection, read, again) && again.size() == 25u && again[0].slot == kPants, "relecture apres echange");
    std::printf("lecture de 3 tenues : %.1f ms\n", ms);
}

} // namespace

int main()
{
    test_rules();
    test_reading();
    std::printf(g_failed == 0 ? "Plugin tenue : tout est bon\n" : "Plugin tenue : %d echec(s)\n", g_failed);
    return g_failed == 0 ? 0 : 1;
}
