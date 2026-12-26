# Uli Engine v5.5.1

## Highlights
- [FIX] Fixed Online UI cache self-eviction crash (`FlxImageFrame.hx:196`) in Character Studio, room tooltips, and voice icons
- [FIX] Fixed online mod sync re-downloading files when both players share the same GameBanana / Google Drive mod or already cached exact files
- [FIX] Fixed missing V-Slice online sprites/sounds (root `.hxc` modules like `IndieCrossPlay.hxc`, dynamic folder/prefix paths like `ui/popup/frasco/` and `bendy/Damage0*`)
- [FIX] Fixed Codename Engine online invisible chat/leaderboard (keeps `camOnlineChat` and `camMobile` above stage/script cameras) and duplicate strumline control on songs with hidden extra strumlines (e.g. `heatwave`)
- [UPD] Made Online Room chat bubbles more compact and grouped consecutive messages so more messages fit at once

# Uli Engine v5.5

## Highlights
- [UPD] Improved performance
- [NEW] Added mod downloader and GameBanana / Google Drive mod linker
- [FIX] Fixed memory leak
- [NEW] Ranked system (beta)
- [NOTE] Still no password recovery system lol
- [UPD] Better online transfer
- [UPD] Better V-Slice compat
- [NEW] Added Linux build and Linux patch
