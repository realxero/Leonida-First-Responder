// Ops and their order, per-tick pacing, fit, replace, cancel, reset, a deleted car, bad input.
mod common;
use common::*;
use leonida_rs::shop;

const CAR: &str = "0100000000000000020000000000000a";

#[test]
fn shop_round() {
    let host = load();
    host.send("lp.rs.ping", "");
    let exists = hash("ENTITY::DOES_ENTITY_EXIST");
    let add = hash("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE");
    let remove = hash("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE");
    let current = hash("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE");
    let car = [1u64, 0x0a00_0000_0000_0002];
    let added = |item: u64| (add, vec![car[0], car[1], item, 0]);
    let removed = |item: u64| (remove, vec![car[0], car[1], item]);
    let asked = |slot: u64| (current, vec![car[0], car[1], slot]);
    let alive = (exists, car.to_vec());
    // every slot holds item 1 (the fake host's default answer)
    let dress = |body: &str| host.send("lp.rs.shop.dress", &format!("\"{body}\""));

    dress(&format!("1 {CAR} 2 r:AA a:BB f:5:1 f:6:CC f:7:-"));
    assert!(take_calls().is_empty(), "natives only on the tick");
    host.run(0.02);
    assert_eq!(take_calls(), [alive.clone(), removed(0xAA), added(0xBB)]);
    host.run(0.02);
    // slot 5 holds it already; slot 6 is swapped
    assert_eq!(take_calls(), [alive.clone(), asked(5), asked(6), removed(1), added(0xCC)]);
    host.run(0.02);
    assert_eq!(take_calls(), [alive.clone(), asked(7), removed(1)]);
    let lines = seen();
    assert!(lines.iter().any(|l| l == "lp.rs.shop.done \"1\""), "{lines:?}");
    assert!(lines.iter().any(|l| l.starts_with("leonida_rs: shop: 5 of 5 parts in 3 ticks")), "{lines:?}");
    host.run(0.02);
    assert!(take_calls().is_empty());

    // the second job for the car replaces the first; cancel and reset drop without a done
    dress(&format!("2 {CAR} 1 a:1 a:2"));
    dress(&format!("3 {CAR} 1 a:3 a:4"));
    host.run(0.02);
    assert_eq!(take_calls(), [alive.clone(), added(3)]);
    host.send("lp.rs.shop.cancel", "\"3\"");
    host.run(0.02);
    assert!(take_calls().is_empty());
    dress(&format!("4 {CAR} 1 a:1"));
    host.send("lp.rs.shop.reset", "");
    host.run(0.02);
    assert!(take_calls().is_empty());
    assert!(!seen().iter().any(|l| l.starts_with("lp.rs.shop.done")));

    // a car that is gone gets no part, and Lua still hears the end
    *REPLY.lock().unwrap() = Some(|_, c| c.returns[0] = 0);
    dress(&format!("5 {CAR} 3 a:1"));
    host.run(0.02);
    assert_eq!(take_calls(), [alive]);
    assert!(seen().iter().any(|l| l == "lp.rs.shop.done \"5\""));

    for bad in ["", "1", &format!("1 {CAR} 0 a:1"), &format!("1 {CAR} 3 a:1 x:2"), &format!("1 {CAR} 3 f:1")] {
        assert!(shop::parse(bad).is_none(), "{bad}");
    }
    host.shutdown();
}
