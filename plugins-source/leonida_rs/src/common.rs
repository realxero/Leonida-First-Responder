//! Helpers every module uses: log, resolve, call, send, entity handle and vector.
use crate::ffi::*;

/// Entity handles are 16 bytes, two argument slots (vise.hpp push_handle).
pub type Entity = [u64; 2];

pub fn log(host: &Host, msg: &str) {
    if let Some(f) = host.log {
        unsafe { f(host.ctx, LOG_INFO, Str::new(msg)) }
    }
}

/// Err names the native the host could not resolve.
pub fn resolve(host: &Host, name: &'static str) -> Result<u64, &'static str> {
    let mut hash = 0u64;
    let status = host.resolve_native_name.map(|f| unsafe { f(host.ctx, Str::new(name), &mut hash) });
    if status == Some(OK) && hash != 0 { Ok(hash) } else { Err(name) }
}

/// Script tick only. Returns the return slots, or None when the host refused the call.
pub fn invoke(host: &Host, hash: u64, args: &[u64]) -> Option<[u64; 4]> {
    let mut call = NativeCtx {
        size: size_of::<NativeCtx>() as u32,
        arg_count: args.len() as u32,
        return_count: 0,
        flags: 0,
        args: [0; 32],
        returns: [0; 4],
    };
    call.args[..args.len()].copy_from_slice(args);
    let status = unsafe { host.invoke_native?(host.ctx, hash, &mut call) };
    (status == OK).then_some(call.returns)
}

/// Sends an event to Luau on the next tick. `json` is one JSON value, e.g. "\"done\"".
/// Deferred on purpose: an immediate emit runs Luau at once, which may send an event back
/// into the plugin while its lock is held (deadlock).
pub fn send(host: &Host, name: &str, json: &str) {
    if let Some(emit) = host.emit_event {
        unsafe { emit(host.ctx, Str::new(name), Str::new(json), EMIT_DEFERRED) };
    }
}

/// 32 hex digits as `V.hex` writes them. None for anything else, and for the zero handle.
pub fn handle(hex: &str) -> Option<Entity> {
    if hex.len() != 32 || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    // bytes in memory order, so each half is read little-endian
    let half = |at: usize| u64::from_str_radix(&hex[at..at + 16], 16).ok().map(u64::swap_bytes);
    let ent = [half(0)?, half(16)?];
    (ent != [0, 0]).then_some(ent)
}

pub fn vec3(p: [f32; 3]) -> [u64; 2] {
    [u64::from(p[0].to_bits()) | u64::from(p[1].to_bits()) << 32, u64::from(p[2].to_bits())]
}
