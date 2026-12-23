mod common;
use common::*;
use leonida_rs::{ffi::NativeCtx, group};
use std::sync::atomic::{AtomicBool, Ordering::SeqCst};

const PED: &str = "0100000000000000020000000000000a";
const ME: &str = "03000000000000000400000000000000";
const GROUP: &str = "05000000000000000600000000000000";

/// The player drives a slow car; the officer is on foot beside it, or at its wheel once TAKEN.
static TAKEN: AtomicBool = AtomicBool::new(false);
static JOINED: AtomicBool = AtomicBool::new(true);

fn world(h: u64, c: &mut NativeCtx) {
    let me = group::parse(&check(0)).unwrap().me;
    let ped = group::parse(&check(0)).unwrap().ped;
    let car = [7, 8];
    let taken = TAKEN.load(SeqCst);
    let mut put = |v: [u64; 2]| c.returns[..2].copy_from_slice(&v);
    if h == hash("PED::GET_PED_GROUP_INDEX") {
        put(if JOINED.load(SeqCst) { group::parse(&check(0)).unwrap().group } else { [0, 0] });
    } else if h == hash("PED::GET_VEHICLE_PED_IS_USING") {
        let in_car = if c.args[0] == me[0] { !taken } else { taken };
        put(if in_car { car } else { [0, 0] });
    } else if h == hash("VEHICLE::GET_DRIVER_OF_VEHICLE") {
        put(if taken { ped } else { me });
    } else if h == hash("ENTITY::DOES_ENTITY_EXIST") || h == group::SEAT_FREE {
        put([1, 0]);
    }
    // coords and speed stay 0: distance 0 m, standing car
}

fn check(confirm: u8) -> String {
    format!("{PED} {ME} {GROUP} {confirm} 0 1 2.0 0")
}

#[test]
fn group_watch() {
    let host = load();
    *REPLY.lock().unwrap() = Some(world);
    host.send("lp.rs.ping", "");
    assert!(seen().iter().any(|l| l.starts_with("lp.rs.pong") && l.contains("group")));

    // nothing runs without a check, and bad ones are refused
    host.run(0.1);
    host.send("lp.rs.group.check", "\"nonsense\"");
    host.run(0.1);
    assert!(take_calls().is_empty());
    for bad in ["", "zz", &format!("{PED} {ME} {GROUP} 1 0 1 nan 0")] {
        assert!(group::parse(bad).is_none(), "{bad}");
    }

    // join confirmed, one step per check, no task order before the wait time
    let step = |confirm| {
        host.send("lp.rs.group.check", &format!("\"{}\"", check(confirm)));
        host.run(0.25);
        take_calls()
    };
    let first = step(1);
    let c = group::parse(&check(0)).unwrap();
    assert_eq!(first[0], (hash("PED::GET_PED_GROUP_INDEX"), c.ped.to_vec()));
    assert_eq!(first.last().unwrap(), &(hash("PED::IS_PED_IN_COMBAT"), [c.ped, c.me].concat()));
    assert!(!first.iter().any(|(h, _)| *h == hash("TASK::TASK_ENTER_VEHICLE")));
    host.run(0.25);
    assert!(take_calls().is_empty());

    // 3 s on foot: enter order for seat 0; 18 s: seated directly
    let enter = hash("TASK::TASK_ENTER_VEHICLE");
    let into = hash("PED::SET_PED_INTO_VEHICLE");
    let calls: Vec<_> = (1..72).flat_map(|_| step(0)).collect();
    let orders: Vec<_> = calls.iter().filter(|(h, _)| *h == enter).collect();
    assert_eq!(orders.len(), 3);
    assert_eq!(orders[0].1, [c.ped[0], c.ped[1], 7, 8, 10000, 0, u64::from(2.0f32.to_bits()), 1]);
    assert_eq!(calls.iter().filter(|(h, _)| *h == into).map(|(_, a)| a.clone()).collect::<Vec<_>>(), [[c.ped[0], c.ped[1], 7, 8, 0]]);

    // the enter order switched off on the Luau side: no order, but still seated after 18 s
    host.send("lp.rs.group.reset", "");
    let off = check(0).replace(" 0 1 2.0", " 0 0 2.0");
    let calls: Vec<_> = (0..72)
        .flat_map(|_| {
            host.send("lp.rs.group.check", &format!("\"{off}\""));
            host.run(0.25);
            take_calls()
        })
        .collect();
    assert!(!calls.iter().any(|(h, _)| *h == enter));
    assert_eq!(calls.iter().filter(|(h, _)| *h == into).count(), 1);
    step(0); // remember the player's car again

    // the officer takes the wheel the player just left
    seen();
    TAKEN.store(true, SeqCst);
    step(0);
    let out = format!("lp.rs.group.out \"{PED} wheel\"");
    assert!(seen().contains(&out));

    // reset forgets the car: no second "wheel"
    host.send("lp.rs.group.reset", "");
    step(0);
    assert!(!seen().iter().any(|l| l.starts_with("lp.rs.group.out")));

    TAKEN.store(false, SeqCst);
    JOINED.store(false, SeqCst);
    step(1);
    assert!(seen().contains(&format!("lp.rs.group.out \"{PED} notjoined\"")));

    // a reset between check and tick drops the check
    host.send("lp.rs.group.check", &format!("\"{}\"", check(0)));
    host.send("lp.rs.group.reset", "");
    host.run(0.25);
    assert!(take_calls().is_empty());
    host.shutdown();
}
