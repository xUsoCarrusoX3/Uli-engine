# Uli Engine v5.4

## Online & UI
- [NEW] Redesigned frosted-glass UI
- [NEW] Recovery email binding with 6-digit password reset code support (SOON)
- [NEW] Updated overhead player download bar design
- [FIX] Fixed Haxe logo flashing for a frame when leaving Online Hub
- [FIX] Custom skin reports now require a valid skin preview image (with `spritemap1.png` atlas fallback)

## Compatibility & Stability
- [FIX] Prevented modchart scripts from hiding notes or zeroing `songSpeed` when modcharts are disabled
- [FIX] Null-safe `Character.playAnim()` offsets and mirrored V-Slice Sparrow offsets in Character Studio
- [FIX] Null-safe `FlxAnim.play()`, `CneText.draw()`, and `ControlsSubState.addKeyText()`
- [UPD] Improved GLSL ES compatibility for `dropshadow` shaders on Android
- [UPD] Better loadingstate
