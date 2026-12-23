mod common;
use common::*;
use leonida_rs::backup::parse;
use leonida_rs::ffi::NativeCtx;
use std::sync::atomic::{AtomicU32, Ordering::SeqCst};

const CAR: u64 = 1;
const PED: u64 = 2;
const ME: u64 = 3;
const VEH: u64 = 4;
const DRV: u64 = 5;
/// The player's car, 10 m behind the stopped one.
const MINE: u64 = 6;

/// The car's x position; everyone else stands at 0.
static CAR_X: AtomicU32 = AtomicU32::new(0);
/// The car stands until the pursuit part.
static CAR_V: AtomicU32 = AtomicU32::new(0);
fn reply(hash: u64, c: &mut NativeCtx) {
    if hash == self::hash("ENTITY::GET_ENTITY_COORDS") {
        c.returns[0] = match c.args[0] {
            CAR => u64::from(CAR_X.load(SeqCst)),
            MINE => u64::from((-10.0f32).to_bits()),
            _ => 0,
        };
    } else if hash == self::hash("ENTITY::GET_ENTITY_FORWARD_VECTOR") {
        c.returns[0] = u64::from(1.0f32.to_bits()); // +x
    } else if hash == self::hash("ENTITY::GET_ENTITY_SPEED") {
        c.returns[0] = if c.args[0] == CAR { u64::from(CAR_V.load(SeqCst)) } else { u64::from(10.0f32.to_bits()) };
    } else {
        c.returns[0] = 1;
    }
}

fn hex(n: u64) -> String {
    format!("{:016x}{:016x}", n.swap_bytes(), 0)
}

/// mine = last = none
fn line(task: &str, phase: &str, veh: u64, flags: u32, t: f64, dt: f64) -> String {
    let none = hex(0);
    let (veh, drv) = if veh == 0 { (none.clone(), none.clone()) } else { (hex(veh), hex(DRV)) };
    format!("{task} {phase} {} {} {} {none} {none} {veh} {drv} {flags} {t} {dt} 0", hex(CAR), hex(PED), hex(ME))
}

fn set_x(x: f32) {
    CAR_X.store(x.to_bits(), SeqCst);
}

#[test]
fn backup() {
    assert!(parse("").is_none());
    assert!(parse(&line("van", "drive", 0, 0, 0.0, 0.1)).is_none());
    assert!(parse(&line("assist", "load", 0, 0, 0.0, 0.1)).is_none());
    assert!(parse(&line("assist", "drive", 0, 0, 0.0, f64::NAN)).is_none());
    assert!(parse(&line("assist", "drive", 0, 0, 0.0, 0.1).replace(&hex(CAR), &hex(0))).is_none());
    assert!(parse(&line("assist", "drive", 0, 0, 0.0, 0.1)).is_some());
    for task in ["assist2", "assist3", "swat"] {
        assert!(parse(&line(task, "drive", 0, 0, 0.0, 0.1)).is_some());
    }

    let p = load();
    set_missing(Some("PED::SET_DRIVER_ABILITY"));
    p.send("lp.rs.ping", "");
    assert!(seen().iter().any(|s| s.starts_with("lp.rs.pong") && s.contains("backup")));
    *REPLY.lock().unwrap() = Some(reply);
    let car = [CAR, 0];
    let step = |s: String| {
        p.send("lp.rs.backup.step", &s);
        take_calls();
        p.run(0.007);
        take_calls()
    };
    let names = |calls: &[(u64, Vec<u64>)], name: &str| calls.iter().filter(|c| c.0 == hash(name)).count();
    let report = |what: &str| format!("lp.rs.backup.report \"{} {what}\"", hex(CAR));

    // lights: engine runs already, lights on, roll, on to the drive; the same step again does nothing
    let got = step(line("chase", "lights", 0, 0, 0.0, 0.1));
    let order: Vec<u64> = got.iter().map(|c| c.0).collect();
    assert_eq!(order, [
        "VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING",
        "VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS",
        "VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS",
        "VEHICLE::SET_VEHICLE_KEEP_ENGINE_ON_WHEN_ABANDONED",
        "ENTITY::GET_ENTITY_SPEED",
        "ENTITY::GET_ENTITY_SPEED",
        "VEHICLE::SET_VEHICLE_FORWARD_SPEED",
    ].map(hash));
    assert_eq!(got.last().unwrap().1, [car[0], car[1], u64::from(8.0f32.to_bits()), 0]);
    assert!(seen().contains(&report("drive")));
    assert!(step(line("chase", "lights", 0, 0, 0.0, 0.1)).is_empty());

    // drive to the player, 100 m away: rushed, 30 m/s
    set_x(100.0);
    let got = step(line("assist", "drive", 0, 0, 1.0, 0.1));
    let go = got.iter().find(|c| c.0 == hash("TASK::TASK_VEHICLE_DRIVE_TO_COORD")).expect("drive task");
    assert_eq!(go.1.len(), 12);
    assert_eq!(&go.1[..4], &[PED, 0, CAR, 0]);
    assert_eq!(go.1[6], u64::from(30.0f32.to_bits()));
    assert_eq!(go.1[9], 1074528293);

    // the light cycle runs in its order: pattern off, off, on, pattern
    let mut seen_calls = Vec::new();
    for _ in 0..50 {
        seen_calls.extend(step(line("assist", "drive", 0, 0, 2.0, 0.1)));
    }
    let cycle: Vec<u64> = seen_calls
        .iter()
        .filter(|c| c.0 == hash("VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE") || c.0 == hash("VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS"))
        .map(|c| c.1[2])
        .collect();
    assert_eq!(&cycle[..4], &[0, 0, 1, 1]);
    assert!(seen().iter().any(|s| s.contains("assist lights set")));

    // arrived: halt, park, scene
    set_x(10.0);
    let got = step(line("assist", "drive", 0, 0, 3.0, 0.1));
    assert_eq!(names(&got, "VEHICLE::BRING_VEHICLE_TO_HALT"), 1);
    assert_eq!(names(&got, "ENTITY::FREEZE_ENTITY_POSITION"), 1);
    assert!(seen().contains(&report("scene")));

    // a pursuit starts again: unfreeze and drive
    let got = step(line("assist", "scene", VEH, 1 | 32, 5.0, 0.1));
    assert_eq!(names(&got, "ENTITY::FREEZE_ENTITY_POSITION"), 1);
    assert!(seen().contains(&report("drive")));

    // cruise: joins when close, else drives
    set_x(200.0);
    let got = step(line("chase2", "cruise", VEH, 1, 1.0, 0.1));
    assert_eq!(names(&got, "STREAMING::REQUEST_COLLISION_AT_COORD"), 1);
    assert_eq!(names(&got, "TASK::TASK_VEHICLE_DRIVE_TO_COORD"), 1);
    set_x(50.0);
    step(line("chase2", "cruise", VEH, 1, 1.5, 0.1));
    assert!(seen().contains(&report("lights")));

    // lane: not there yet -> drive; close -> placed, parked, scene
    step(line("lane", "lights", 0, 0, 0.0, 0.1));
    seen();
    set_x(60.0);
    let got = step(line("lane", "drive", VEH, 0, 1.0, 0.1));
    assert_eq!(names(&got, "TASK::TASK_VEHICLE_DRIVE_TO_COORD"), 1);
    set_x(-8.0);
    let got = step(line("lane", "drive", VEH, 0, 2.0, 0.1));
    assert_eq!(names(&got, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET"), 1);
    assert_eq!(names(&got, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY"), 1);
    assert!(seen().contains(&report("scene")));
    let placed = got.iter().find(|c| c.0 == hash("ENTITY::SET_ENTITY_COORDS_NO_OFFSET")).unwrap();
    let x = u64::from((-8.0f32).to_bits());
    assert_eq!(placed.1, [CAR, 0, x, 0, 0, 0, 0, 0]); // entity, vec3, three bools, f32

    // lane with the player's car there: 7 m behind it, 1.5 m to the left (+y)
    p.send("lp.rs.backup.drop", "lane");
    set_x(-18.0);
    let mine = line("lane", "drive", VEH, 0, 2.0, 0.1).replacen(&format!("{} {}", hex(0), hex(0)), &format!("{} {}", hex(MINE), hex(0)), 1);
    let got = step(mine);
    let placed = got.iter().find(|c| c.0 == hash("ENTITY::SET_ENTITY_COORDS_NO_OFFSET")).unwrap();
    assert_eq!(placed.1[2], u64::from((-17.0f32).to_bits()) | u64::from(1.5f32.to_bits()) << 32);

    // close behind the suspect: ram, with exactly these slots
    p.send("lp.rs.backup.drop", "chase");
    CAR_V.store(10.0f32.to_bits(), SeqCst);
    set_x(20.0);
    let got = step(line("chase", "drive", VEH, 1, 1.0, 0.1));
    let ram = got.iter().find(|c| c.0 == hash("TASK::TASK_VEHICLE_MISSION_PED_TARGET")).expect("ram");
    let f = |v: f32| u64::from(v.to_bits());
    assert_eq!(ram.1, [PED, 0, CAR, 0, DRV, 0, 2, f(40.0), 1074528293, f(-1.0), f(-1.0), 1]);
    assert_eq!(names(&got, "TASK::TASK_VEHICLE_CHASE"), 0);
    CAR_V.store(0, SeqCst);

    // hunting: chase task and boost; the missing skill native switches that group off once, the unit still hunts
    p.send("lp.rs.backup.drop", "chase");
    set_x(150.0);
    CAR_V.store(10.0f32.to_bits(), SeqCst);
    let got = step(line("chase", "drive", VEH, 1, 1.0, 0.6));
    let chase = got.iter().find(|c| c.0 == hash("TASK::TASK_VEHICLE_CHASE")).expect("chase");
    assert_eq!(chase.1, [PED, 0, DRV, 0, 0]);
    assert_eq!(names(&got, "VEHICLE::SET_VEHICLE_FORWARD_SPEED"), 1);
    assert_eq!(seen().iter().filter(|s| *s == "lp.rs.backup.off \"skill\"").count(), 1);

    // Luau says chase is off: the unit follows with the drive task instead
    p.send("lp.rs.backup.reset", "");
    let got = step(line("chase", "drive", VEH, 1, 2.0, 0.1).replace(" 2 0.1 0", " 2 0.1 2"));
    assert_eq!(names(&got, "TASK::TASK_VEHICLE_CHASE"), 0);
    assert_eq!(names(&got, "TASK::TASK_VEHICLE_DRIVE_TO_COORD"), 1);
}
