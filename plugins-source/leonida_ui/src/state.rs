//! What Lua wants on screen, shared between VISE's threads and the render thread.
use std::sync::atomic::AtomicBool;
use std::sync::{Mutex, MutexGuard};
use std::time::Instant;

pub type Colour = [f32; 4];

#[derive(Clone, PartialEq, Debug)]
pub enum Cmd {
    Rect { at: [f32; 4], radius: f32, colour: Colour },
    /// `y` is the top of the capitals, `cap` their height. 0 = no wrap / no width limit.
    Text { x: f32, y: f32, cap: f32, face: char, align: char, wrap: f32, gap: f32, max_w: f32, colour: Colour, text: String },
    /// `path` under the scripts folder
    Image { at: [f32; 4], colour: Colour, path: String },
}

pub static STATE: Mutex<Option<(Instant, Vec<Cmd>)>> = Mutex::new(None);
/// an ID photo to take (`lp.ui.photo`), and the answers for the script ("path|ok|message", `lp.ui.photo_done`)
pub static PHOTO: Mutex<Option<crate::photo::Job>> = Mutex::new(None);
pub static PHOTO_DONE: Mutex<Vec<String>> = Mutex::new(Vec::new());
pub static LOG: Mutex<Vec<String>> = Mutex::new(Vec::new());
pub static STOP: AtomicBool = AtomicBool::new(false);
pub static ALIVE: AtomicBool = AtomicBool::new(false);

pub fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

pub fn note(line: String) {
    lock(&LOG).push(line);
}

pub fn set(cmds: Vec<Cmd>) {
    *lock(&STATE) = (!cmds.is_empty()).then(|| (Instant::now(), cmds));
}

fn number(s: &str) -> Option<f32> {
    s.parse().ok().filter(|v: &f32| v.is_finite())
}

/// "r,g,b,a": 0-255 and alpha 0..1
fn colour(s: &str) -> Option<Colour> {
    let v: Vec<f32> = s.split(',').map(number).collect::<Option<_>>()?;
    let [r, g, b, a] = v[..] else { return None };
    Some([r / 255.0, g / 255.0, b / 255.0, a])
}

fn four(f: &[&str]) -> Option<[f32; 4]> {
    Some([number(f[0])?, number(f[1])?, number(f[2])?, number(f[3])?])
}

fn command(s: &str) -> Option<Cmd> {
    let f: Vec<&str> = s.split('|').collect();
    match f[..] {
        ["R", _, _, _, _, radius, c] => Some(Cmd::Rect { at: four(&f[1..5])?, radius: number(radius)?, colour: colour(c)? }),
        ["T", x, y, cap, face, align, wrap, gap, max_w, c, text] => Some(Cmd::Text {
            x: number(x)?,
            y: number(y)?,
            cap: number(cap).filter(|&v| v > 0.0)?,
            face: face.chars().next()?,
            align: align.chars().next()?,
            wrap: number(wrap)?,
            gap: number(gap)?,
            max_w: number(max_w)?,
            colour: colour(c)?,
            text: text.into(),
        }),
        ["I", _, _, _, _, c, path] if !path.contains("..") && !path.contains(':') => {
            Some(Cmd::Image { at: four(&f[1..5])?, colour: colour(c)?, path: path.into() })
        }
        _ => None,
    }
}

/// Commands separated by "~"; a broken one is skipped. The empty string hides the window.
pub fn parse(s: &str) -> Vec<Cmd> {
    s.split('~').filter_map(command).collect()
}

#[cfg(test)]
mod tests {
    #[test]
    fn parses_and_rejects() {
        let v = super::parse("R|1|2|3|4|0|255,0,0,1~T|1|2|20|c|l|0|0|0|255,255,255,1|HI~I|0|0|1|1|255,255,255,1|a/b.png");
        assert_eq!(v.len(), 3);
        for bad in ["", "R|1|2|3", "R|x|2|3|4|0|1,1,1,1", "I|0|0|1|1|1,1,1,1|../x.png", "I|0|0|1|1|1,1,1,1|C:/x.png"] {
            assert!(super::parse(bad).is_empty(), "{bad}");
        }
    }
}
