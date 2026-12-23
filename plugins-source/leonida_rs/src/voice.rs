//! Radio voice off the game thread: vise.audio.play stalled a tick 4-20 ms per clip. A worker thread reads the
//! Ogg Opus file, decodes it to WAV in memory and plays it (PlaySoundW, one sound at a time like vise.audio.play).
//!
//! lp.rs.voice.play "<path below scripts>" -> lp.rs.voice.failed "<path>" when it could not be played.
use crate::common::*;
use crate::ffi::Host;
use std::path::{Component, Path, PathBuf};
use std::sync::mpsc::{Sender, channel};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;

#[link(name = "winmm")]
unsafe extern "system" {
    fn PlaySoundW(sound: *const u8, module: *const u8, flags: u32) -> i32;
}
const SND_ASYNC_NODEFAULT_MEMORY: u32 = 0x1 | 0x2 | 0x4;
const RATE: u32 = 48_000;

#[derive(Default)]
pub struct State {
    tx: Option<Sender<String>>,
    worker: Option<JoinHandle<()>>,
    failed: Arc<Mutex<Vec<String>>>,
}

/// The whole clip as a mono 16 bit WAV file.
pub fn wav(path: &Path) -> Option<Vec<u8>> {
    let file = std::fs::File::open(path).ok()?;
    let mut ogg = ogg::PacketReader::new(std::io::BufReader::new(file));
    let head = ogg.read_packet().ok()??.data;
    if !head.starts_with(b"OpusHead") || head.len() < 19 || head[9] != 1 {
        return None; // the radio clips are mono
    }
    let skip = usize::from(u16::from_le_bytes([head[10], head[11]]));
    ogg.read_packet().ok()??; // OpusTags
    let mut decoder = opus_decoder::OpusDecoder::new(RATE, 1).ok()?;
    let mut frame = vec![0i16; 5760]; // 120 ms, the longest Opus packet
    let mut pcm: Vec<i16> = Vec::new();
    while let Some(packet) = ogg.read_packet().ok()? {
        let n = decoder.decode(&packet.data, &mut frame, false).ok()?;
        pcm.extend_from_slice(&frame[..n]);
    }
    let pcm = pcm.get(skip..).filter(|p| !p.is_empty())?;
    let bytes = u32::try_from(pcm.len() * 2).ok()?;
    let mut out = Vec::with_capacity(44 + pcm.len() * 2);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + bytes).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    for part in [16u32, 0x0001_0001, RATE, RATE * 2, 0x0010_0002] {
        out.extend_from_slice(&part.to_le_bytes()); // size, PCM mono, rate, bytes/s, 2 byte 16 bit
    }
    out.extend_from_slice(b"data");
    out.extend_from_slice(&bytes.to_le_bytes());
    out.extend(pcm.iter().flat_map(|s| s.to_le_bytes()));
    Some(out)
}

/// A plain relative path below `scripts`, nothing that leads out of it.
pub fn clip(scripts: &Path, rel: &str) -> Option<PathBuf> {
    let rel = Path::new(rel);
    rel.components().all(|c| matches!(c, Component::Normal(_))).then(|| scripts.join(rel))
}

impl crate::Module for State {
    fn name(&self) -> &'static str {
        "voice"
    }

    fn events(&self) -> &'static [&'static str] {
        &["lp.rs.voice.play"]
    }

    fn resolve(&mut self, _host: &Host) -> Result<(), &'static str> {
        // the game process runs from the runner's folder, scripts\ lies beside it
        let scripts = std::env::current_exe().ok().and_then(|exe| Some(exe.parent()?.join("scripts"))).ok_or("scripts folder")?;
        let (tx, rx) = channel::<String>();
        let failed = self.failed.clone();
        self.worker = Some(std::thread::spawn(move || {
            let mut playing = Vec::new();
            for rel in rx {
                match clip(&scripts, &rel).and_then(|path| wav(&path)) {
                    // SAFETY: the buffer lives until the sound is stopped before it is replaced or dropped
                    Some(next) => unsafe {
                        PlaySoundW(std::ptr::null(), std::ptr::null(), 0);
                        playing = next;
                        PlaySoundW(playing.as_ptr(), std::ptr::null(), SND_ASYNC_NODEFAULT_MEMORY);
                    },
                    None => failed.lock().unwrap_or_else(|e| e.into_inner()).push(rel),
                }
            }
            // SAFETY: stops the sound that reads `playing`
            unsafe { PlaySoundW(std::ptr::null(), std::ptr::null(), 0) };
            drop(playing);
        }));
        self.tx = Some(tx);
        Ok(())
    }

    fn event(&mut self, _host: &Host, _name: &str, text: &str) {
        if let Some(tx) = &self.tx {
            let _ = tx.send(text.replace("\\/", "/"));
        }
    }

    fn tick(&mut self, host: &Host, _dt: f64) {
        for rel in self.failed.lock().unwrap_or_else(|e| e.into_inner()).drain(..) {
            log(host, &format!("leonida_rs: voice: could not play {rel}"));
            send(host, "lp.rs.voice.failed", &format!("\"{rel}\""));
        }
    }
}

impl Drop for State {
    /// The thread must be gone before the plugin is unloaded.
    fn drop(&mut self) {
        self.tx = None;
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decodes_a_radio_clip() {
        let scripts = Path::new(env!("CARGO_MANIFEST_DIR")).join("../scripts");
        let data = wav(&clip(&scripts, "leonida_responder/voice/jason/j_0.opus").unwrap()).expect("decode");
        let seconds = (data.len() - 44) as f64 / f64::from(RATE * 2);
        assert!(data.starts_with(b"RIFF") && seconds > 0.2 && seconds < 5.0, "{seconds}");
        assert!(data[44..].iter().any(|&b| b != 0));
        assert!(clip(&scripts, "../x.opus").is_none());
        assert!(clip(&scripts, "C:/x.opus").is_none());
    }
}
