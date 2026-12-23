// Clear, kit, armour wait and retry, repair, fuel and its reset, bring, pump, bad input.
mod common;
use common::*;
use leonida_rs::locker::*;
use std::sync::atomic::{AtomicU64, Ordering::SeqCst};

const PED: &str = "0100000000000000020000000000000a";
const CAR: &str = "0300000000000000040000000000000a";
static MAX_ARMOUR: AtomicU64 = AtomicU64::new(0);

#[test]
fn locker_round() {
    let host = load();
    host.send("lp.rs.ping", "");
    assert!(seen().iter().any(|l| l.starts_with("lp.rs.pong") && l.contains("locker")));
    let ped = [1u64, 0x0a00_0000_0000_0002];
    let car = [3u64, 0x0a00_0000_0000_0004];
    let send = |name: &str, body: &str| host.send(&format!("lp.rs.locker.{name}"), &format!("\"{body}\""));
    let names = |calls: &[(u64, Vec<u64>)], n: &str| calls.iter().filter(|c| c.0 == hash(n)).count();

    send("clear", &format!("{PED} off duty"));
    assert!(take_calls().is_empty(), "natives only on the tick");
    host.run(0.02);
    let got = take_calls();
    assert_eq!(got.len(), 6);
    assert_eq!(got[0].1, [ped[0], ped[1], 1, 0]);
    assert_eq!(got[4].1, [ped[0], ped[1], 5, 0]);
    assert!(seen().iter().any(|l| l == "leonida_rs: off duty: weapons cleared (classes 1-5: true, true, true, true, true; ammo true)"));

    // armour, heal and ammo of one weapon; the answer carries health after it
    send("kit", &format!("7 {PED} 1 1 5875B5DC:120"));
    host.run(0.02);
    let got = take_calls();
    assert_eq!(got[0], (ARMOUR_PROFILE, vec![ped[0], ped[1], 0xA15C4005]));
    assert_eq!(names(&got, "ENTITY::SET_ENTITY_HEALTH"), 1);
    let set = got.iter().find(|c| c.0 == hash("WEAPON::SET_PED_AMMO_BY_TYPE")).unwrap();
    assert_eq!(set.1, [ped[0], ped[1], 1, 120, 0]);
    assert_eq!(names(&got, "WEAPON::_REFILL_AMMO_IN_CURRENT_PED_WEAPON"), 1);
    assert!(seen().iter().any(|l| l == "lp.rs.locker.healed \"7 1 1\""));

    // no maximum yet: one more look a second later, then fill
    *REPLY.lock().unwrap() = Some(|h, c| {
        c.returns[0] = if h == VITAL_MAX { MAX_ARMOUR.load(SeqCst) } else { 1 }
    });
    host.run(0.5);
    assert!(take_calls().is_empty(), "still waiting");
    host.run(0.3);
    assert!(take_calls().iter().any(|c| c.0 == VITAL_MAX));
    assert!(!seen().iter().any(|l| l.starts_with("lp.rs.locker.armour")));
    MAX_ARMOUR.store(u64::from(100.0f32.to_bits()), SeqCst);
    host.run(1.0);
    let got = take_calls();
    assert!(got.contains(&(VITAL_SET, vec![ped[0], ped[1], u64::from(100.0f32.to_bits()), 1])));
    let lines = seen();
    assert!(lines.iter().any(|l| l == "lp.rs.locker.armour \"100\""), "{lines:?}");
    assert!(lines.iter().any(|l| l.starts_with("leonida_rs: locker: vitals 0=")), "{lines:?}");
    *REPLY.lock().unwrap() = None;

    send("repair", CAR);
    host.run(0.02);
    let got = take_calls();
    assert_eq!(names(&got, "VEHICLE::SET_VEHICLE_FIXED"), 1);
    assert_eq!(names(&got, "VEHICLE::SET_VEHICLE_DIRT_LEVEL"), 1);

    send("fuel", CAR);
    host.run(0.02);
    let petrol = hash("VEHICLE::_SET_MIN_PETROL_LEVEL_FRACTION");
    assert!(take_calls().contains(&(petrol, vec![car[0], car[1], u64::from(1.0f32.to_bits())])));
    host.run(0.02);
    assert!(take_calls().contains(&(petrol, vec![car[0], car[1], 0])), "minimum goes back to 0");
    host.run(0.02);
    assert!(take_calls().is_empty());

    seen();
    send("bring", &format!("3 {CAR} {PED}"));
    host.run(0.02);
    let got = take_calls();
    assert_eq!(names(&got, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET"), 1);
    assert_eq!(names(&got, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY"), 1);
    assert!(seen().iter().any(|l| l == "lp.rs.locker.brought \"3 1\""));

    send("pump", PED);
    host.run(0.02);
    assert_eq!(names(&take_calls(), "OBJECT::DOES_OBJECT_OF_TYPE_EXIST_AT_COORDS"), 1);
    assert!(seen().iter().any(|l| l == "lp.rs.locker.pumped \"1\""));
    *REPLY.lock().unwrap() = Some(|_, c| c.returns[0] = 0);
    send("pump", PED);
    host.run(0.02);
    assert_eq!(names(&take_calls(), "OBJECT::DOES_OBJECT_OF_TYPE_EXIST_AT_COORDS"), 9);
    assert!(seen().iter().any(|l| l == "lp.rs.locker.pumped \"0\""));

    // a car that is gone: nothing done, Lua hears it
    send("bring", &format!("4 {CAR} {PED}"));
    host.run(0.02);
    assert_eq!(take_calls().len(), 1);
    assert!(seen().iter().any(|l| l == "lp.rs.locker.brought \"4 0\""));

    let (two, zz) = (format!("1 {PED} 2 0 -"), format!("1 {PED} 0 0 zz:1"));
    for (name, bad) in [("kit", "1"), ("kit", two.as_str()), ("kit", zz.as_str()), ("fuel", "12"), ("x", PED)] {
        assert!(parse(&format!("lp.rs.locker.{name}"), bad).is_none(), "{name} {bad}");
    }
    host.shutdown();
}
