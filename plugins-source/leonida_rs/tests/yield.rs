// Lights: notice, pull over, park, patrol passes, release, cooldown. Stop: halt, release. Reset, bad input.
mod common;
use common::*;
use leonida_rs::{ffi::NativeCtx, r#yield};
use std::sync::Mutex;

/// Where the patrol car (handle 1) and the traffic car (handle 2) are: y only, both at x = 0 unless moved.
static PATROL_Y: Mutex<f32> = Mutex::new(0.0);
static CAR: Mutex<[f32; 2]> = Mutex::new([0.0, 30.0]);

fn pair(x: f32, y: f32) -> u64 {
    u64::from(x.to_bits()) | u64::from(y.to_bits()) << 32
}

fn reply(native: u64, c: &mut NativeCtx) {
    let id = c.args[0]; // the low half of the handle: "02000…" is read as 2
    let car = *CAR.lock().unwrap();
    if native == hash("ENTITY::GET_ENTITY_COORDS") {
        c.returns[0] = if id == 2 { pair(car[0], car[1]) } else { pair(0.0, *PATROL_Y.lock().unwrap()) };
        c.returns[1] = u64::from(5.0f32.to_bits());
    } else if native == hash("ENTITY::GET_ENTITY_FORWARD_VECTOR") {
        // in stop mode the traffic car drives toward the stopped car
        c.returns[0] = pair(0.0, if id == 2 && car[0] == 1.0 { -1.0 } else { 1.0 });
    } else if native == hash("ENTITY::GET_ENTITY_SPEED") {
        c.returns[0] = u64::from(10.0f32.to_bits());
    } else {
        c.returns[0] = 1;
    }
}

#[test]
fn yield_round() {
    *REPLY.lock().unwrap() = Some(reply);
    set_missing(Some("VEHICLE::BRING_VEHICLE_TO_HALT"));
    let host = load();
    host.send("lp.rs.ping", "");
    assert!(seen().iter().any(|l| l == "leonida_rs: native not found: VEHICLE::BRING_VEHICLE_TO_HALT"));
    set_missing(None);
    host.send("lp.rs.ping", "");
    seen();

    let me = "01000000000000000000000000000000";
    let veh = "02000000000000000000000000000000";
    let drv = "03000000000000000000000000000000";
    let (car, driver) = ([2u64, 0], [3u64, 0]);
    let step = |now: f64, dt: f64, mode: &str, cars: &str| {
        let src = if mode == "-" { "-" } else { me };
        host.send("lp.rs.yield.step", &format!("\"{now} {dt} {mode} {me} {src} {cars}\""));
        assert!(take_calls().is_empty(), "natives only on the tick");
        host.run(0.01);
        take_calls()
    };
    let pairs = format!("{veh}:{drv}");
    let coords = hash("ENTITY::GET_ENTITY_COORDS");
    let drive_to = hash("TASK::TASK_VEHICLE_DRIVE_TO_COORD");
    let halt = hash("VEHICLE::BRING_VEHICLE_TO_HALT");
    let wander = hash("TASK::TASK_VEHICLE_DRIVE_WANDER");
    let f = |v: f32| u64::from(v.to_bits());
    let orders = |calls: &[(u64, Vec<u64>)]| -> Vec<(u64, Vec<u64>)> {
        calls.iter().filter(|c| [drive_to, halt, wander].contains(&c.0)).cloned().collect()
    };

    // first sight: the driver has not noticed us yet
    let calls = step(10.0, 0.3, "lights", &pairs);
    assert!(calls.contains(&(coords, vec![1, 0, 1])) && orders(&calls).is_empty(), "{calls:?}");
    assert!(seen().iter().any(|l| l == "lp.rs.yield.state \"\""));

    // noticed: 30 m ahead in the same lane, pulls to the right
    let calls = step(12.0, 0.3, "lights", &pairs);
    // 10 m/s: 25 m further and 4 m to the right
    let want = vec![3, 0, 2, 0, pair(4.0, 55.0), f(5.0), f(7.0), 1, 0, 786603, f(2.5), f(12.0)];
    assert_eq!(orders(&calls), [(drive_to, want)]);
    let lines = seen();
    assert!(lines.iter().any(|l| l == &format!("lp.rs.yield.state \"{veh}\"")), "{lines:?}");
    assert!(lines.iter().any(|l| l == "leonida_rs: yield: 1 car(s) make room (lights)"));

    // at its spot: short halts
    *CAR.lock().unwrap() = [4.0, 54.0];
    let calls = step(12.3, 0.3, "lights", &pairs);
    assert_eq!(orders(&calls), [(halt, vec![car[0], car[1], f(8.0), 1, 0, 0])]);

    // the patrol car is 13 m past it: halt once more, then let go; not asked again (cooldown)
    *PATROL_Y.lock().unwrap() = 67.0;
    let calls = step(12.6, 0.3, "lights", &pairs);
    assert_eq!(orders(&calls), [
        (halt, vec![car[0], car[1], f(8.0), 1, 0, 0]),
        (wander, vec![driver[0], driver[1], car[0], car[1], f(14.0), 786603, 0]),
    ]);
    assert!(seen().iter().any(|l| l == "leonida_rs: yield: a car is let go (the patrol car has passed, 1 s)"));
    *PATROL_Y.lock().unwrap() = 0.0;
    *CAR.lock().unwrap() = [0.0, 30.0];
    assert!(orders(&step(13.0, 0.3, "lights", &pairs)).is_empty());

    // traffic stop, after the cooldown: the car comes toward us and is halted, again while the stop lasts
    *CAR.lock().unwrap() = [1.0, 30.0];
    let halted = [(halt, vec![car[0], car[1], f(8.0), 4, 0, 0])];
    assert_eq!(orders(&step(40.0, 0.3, "stop", &pairs)), halted);
    assert_eq!(orders(&step(40.3, 0.3, "stop", &pairs)), halted);

    // Luau lets everything go; a driver who left ("-") gets no order
    host.send("lp.rs.yield.release", &format!("\"off duty|{veh}:{drv}\""));
    host.run(0.01);
    assert_eq!(orders(&take_calls()).len(), 1);
    assert_eq!(orders(&step(60.0, 0.3, "stop", &pairs)), halted);
    host.send("lp.rs.yield.release", &format!("\"unload|{veh}:-\""));
    host.run(0.01);
    assert!(take_calls().is_empty());

    // a held car that is no longer in the message is forgotten without a native
    assert_eq!(orders(&step(80.0, 0.3, "stop", &pairs)), halted);
    assert!(step(80.3, 0.3, "-", "").is_empty());
    // reset: forgotten without a native
    assert_eq!(orders(&step(100.0, 0.3, "stop", &pairs)), halted);
    host.send("lp.rs.yield.reset", "");
    assert!(step(100.3, 0.3, "-", &pairs).is_empty());

    // script reload: the release of the old script and the reset of the new one in the same frame
    assert_eq!(orders(&step(120.0, 0.3, "stop", &pairs)), halted);
    host.send("lp.rs.yield.release", &format!("\"unload|{veh}:{drv}\""));
    host.send("lp.rs.yield.reset", "");
    host.run(0.01);
    assert_eq!(orders(&take_calls()).iter().map(|c| c.0).collect::<Vec<_>>(), [wander]);

    seen();
    host.send("lp.rs.yield.step", "\"nonsense\"");
    host.send("lp.rs.yield.release", "\"no bar\"");
    host.run(0.01);
    assert!(take_calls().is_empty());
    assert_eq!(seen(), vec!["leonida_rs: bad yield request ignored"; 2]);
    for bad in ["", "1 2 up 3", "nan 0 - 01000000000000000000000000000000 -", "1 0 lights 01000000000000000000000000000000 -"] {
        assert!(r#yield::parse_step(bad).is_none(), "{bad}");
    }
    host.shutdown();
}
