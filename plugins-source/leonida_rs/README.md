# leonida_rs

Source of `plugins/leonida_rs.asi` (backup driving, locker room, traffic, partner, car parts, teleport, radio voice).

From the root of the repository, on Windows, tests included:

```powershell
.\tools\build-plugins.ps1 -Plugin rs
```

The build goes to `build\plugins`; `-Installer` copies it to `plugins/`. By hand:

```
cargo test --release
cargo build --release
```

Copy `target/release/leonida_rs.dll` to `plugins/leonida_rs.asi`. Before you share a build, keep your user folder out of the binary:

```
RUSTFLAGS="-C target-feature=+crt-static --remap-path-prefix=<your user folder>=u"
```

GPL-3.0 like the rest of the project; see `NOTICE` for the VISE license.
