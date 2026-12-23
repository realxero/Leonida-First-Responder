// A stand-in for the parts of the game image that scarlett.cpp reads: PE fingerprint, outfit pool, item catalogs.
// The catalogs lie in one big committed region like in the game, because the cost of a memory check grows with it.
#pragma once

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

struct FakeItem {
    std::uint32_t item, variant, slot;
    std::vector<std::uint32_t> tags;
};

class FakeGame {
public:
    static constexpr std::uint32_t kGroups = 4096u; // 16 entries each

    explicit FakeGame(std::size_t region_mb)
    {
        image_ = static_cast<std::uint8_t*>(VirtualAlloc(nullptr, 0x0B06D000u, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
        const std::size_t size = region_mb << 20u;
        heap_ = static_cast<std::uint8_t*>(VirtualAlloc(nullptr, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
        if (image_ == nullptr || heap_ == nullptr) std::exit(2);
        for (std::size_t i = 0; i < size; i += 4096u) heap_[i] = 1u; // in use, like the game's
        std::memset(heap_, 0, 32u << 20u);
        auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(image_);
        dos->e_magic = IMAGE_DOS_SIGNATURE;
        dos->e_lfanew = 0x100;
        auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(image_ + 0x100);
        nt->Signature = IMAGE_NT_SIGNATURE;
        nt->OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
        nt->OptionalHeader.SizeOfImage = 0x0B06D000u;
        nt->FileHeader.TimeDateStamp = 0x6AF783D4u;

        cats_ = take(0x30u);
        groups_ = take(kGroups * 0xD0u);
        dense_ = take(kGroups * 16u * 0x58u);
        std::memset(groups_, 0x80, kGroups * 0xD0u);
        put(image_ + 0x0AB566BCu, 1u);
        put(image_ + 0x0AB566C0u, cats_);
        put(cats_ + 0x0Cu, kGroups * 16u); // count
        put(cats_ + 0x10u, dense_);
        put(cats_ + 0x18u, kGroups);
        put(cats_ + 0x20u, groups_);
        cats_[0x28] = 1u;
        put(image_ + 0x078A34D0u + 4u, 64u); // outfit pool size
    }

    void add_item(const FakeItem& f)
    {
        // spread over the whole table, filler between
        const std::uint32_t g = (added_ * 37u) % kGroups, s = added_ % 16u, dense = g * 16u + s;
        ++added_;
        groups_[g * 0xD0u + s] = 1u;
        put(groups_ + g * 0xD0u + 0x10u + s * 12u, f.item);
        put(groups_ + g * 0xD0u + 0x14u + s * 12u, dense);
        std::uint8_t* rec = dense_ + dense * 0x58u;
        put(rec + 0x18u, f.slot);
        std::uint8_t* tags = take(f.tags.size() * 0x18u + 8u);
        for (std::size_t i = 0; i < f.tags.size(); ++i) put(tags + i * 0x18u, f.tags[i]);
        put(rec + 0x30u, tags);
        put(rec + 0x38u, static_cast<std::uint16_t>(f.tags.size()));
    }

    // returns the collection handle
    std::uint32_t set_outfit(std::uint32_t index, const std::vector<FakeItem>& items)
    {
        std::uint8_t* e = image_ + 0x078A34D0u + 8u + index * 0x80u;
        std::uint8_t* pairs = take(items.size() * 8u + 8u);
        for (std::size_t i = 0; i < items.size(); ++i) {
            put(pairs + i * 8u, items[i].item);
            put(pairs + i * 8u + 4u, items[i].variant);
        }
        const std::uint16_t gen = 7u;
        put(e + 0x78u, gen);
        e[0x7B] = 1u;
        put(e + 0x4Cu, static_cast<std::uint32_t>(items.size()));
        put(e + 0x50u, pairs);
        return (static_cast<std::uint32_t>(gen) << 16u) | index;
    }

private:
    template <typename T>
    static void put(std::uint8_t* at, const T& v) { std::memcpy(at, &v, sizeof(T)); }
    std::uint8_t* take(std::size_t n)
    {
        std::uint8_t* p = heap_ + used_;
        used_ += (n + 63u) & ~static_cast<std::size_t>(63u);
        if (used_ > (32u << 20u)) std::exit(3);
        return p;
    }
    std::uint8_t *image_ = nullptr, *heap_ = nullptr, *cats_ = nullptr, *groups_ = nullptr, *dense_ = nullptr;
    std::size_t used_ = 0u;
    std::uint32_t added_ = 0u;
};
