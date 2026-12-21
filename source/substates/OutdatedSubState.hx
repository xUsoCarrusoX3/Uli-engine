package substates;

import backend.ClientPrefs;
import backend.InAppUpdater;
import backend.InAppUpdater.UpdaterProgress;
import backend.Language;
import backend.UpdateChecker;
import backend.UpdateChecker.UpdateCheckResult;
import backend.WidescreenUtil;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import online.OnlineUiKit;
import online.OnlineUiKit.OnlineTransferBar;
import openfl.display.BitmapData;
import openfl.display.CapsStyle;
import openfl.display.JointStyle;
import openfl.display.LineScaleMode;
import openfl.display.Shape;
import openfl.geom.Matrix;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;
import states.MainMenuState;

using StringTools;

class OutdatedSubState extends MusicBeatSubstate
{
	public static var updateVersion:String = MainMenuState.ulisegasVersion;

	var leftState:Bool = false;
	var overlayCam:FlxCamera;
	var bg:FlxSprite;
	var releaseUrl:String = UpdateChecker.RELEASES_URL;
	var info:UpdateCheckResult;

	var idleInfoGroup:FlxGroup;
	var downloadHudGroup:FlxGroup;

	var updateBtn:MiuixButton;
	var githubBtn:MiuixButton;
	var skipBtn:MiuixButton;
	var snoozeBtn:MiuixButton;
	var cancelBtn:MiuixButton;

	var phasePillBg:FlxSprite;
	var phasePillTxt:FlxText;
	var dlTitleTxt:FlxText;
	var dlPctTxt:FlxText;
	var _lastDlPct:Int = -1;
	var transferBar:OnlineTransferBar;
	var dlEtaTxt:FlxText;
	var dlHintTxt:FlxText;
	var errorBg:FlxSprite;
	var errorTxt:FlxText;

	var _isUpdating:Bool = false;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	static function makeCommitBadgeSprite(boxX:Float, boxW:Float, y:Float, hashText:String, txtCol:Int, iconCol:Int, verifiedCol:Int, ?cam:FlxCamera):FlxSprite
	{
		var scale = 2.0;
		var tf = new TextField();
		tf.autoSize = TextFieldAutoSize.LEFT;
		tf.selectable = false;
		var fmt = new TextFormat('_sans', Std.int(Math.round(13 * scale)), txtCol, true);
		tf.defaultTextFormat = fmt;
		tf.text = hashText;

		var commitW = 18.0;
		var gap1 = 6.0;
		var tfW = tf.textWidth / scale;
		var gap2 = 7.0;
		var verW = 16.0;
		var logicalW = commitW + gap1 + tfW + gap2 + verW + 6.0;
		var logicalH = 22.0;
		var pxW = Std.int(Math.ceil(logicalW * scale));
		var pxH = Std.int(Math.ceil(logicalH * scale));

		var shp = new Shape();
		var g = shp.graphics;
		var cy = pxH * 0.5;

		// GitHub git-commit icon (o)
		var commitCx:Float = (3.0 + 9.0) * scale;
		var rCommit = 3.3 * scale;
		g.lineStyle(1.9 * scale, iconCol, 1.0, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		g.moveTo(3.0 * scale, cy);
		g.lineTo(commitCx - rCommit, cy);
		g.moveTo(commitCx + rCommit, cy);
		g.lineTo(20.0 * scale, cy);
		g.drawCircle(commitCx, cy, rCommit);

		// neutral GitHub verified checkmark circle
		var verCx:Float = (3.0 + commitW + gap1 + tfW + gap2 + verW * 0.5) * scale;
		g.lineStyle(1.5 * scale, verifiedCol, 0.9, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		g.beginFill(verifiedCol, 0.14);
		g.drawCircle(verCx, cy, 6.4 * scale);
		g.endFill();

		g.lineStyle(1.8 * scale, verifiedCol, 1.0, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		g.moveTo(verCx - 2.6 * scale, cy + 0.2 * scale);
		g.lineTo(verCx - 0.6 * scale, cy + 2.3 * scale);
		g.lineTo(verCx + 3.0 * scale, cy - 2.1 * scale);

		var bmp = new BitmapData(pxW, pxH, true, 0x00000000);
		bmp.draw(shp, null, null, null, null, true);
		var m = new Matrix();
		m.translate((3.0 + commitW + gap1) * scale, cy - tf.textHeight * 0.5 - 2.0);
		bmp.draw(tf, m, null, null, null, true);

		var gfx = FlxGraphic.fromBitmapData(bmp, false, 'updater_commit_' + hashText + '_' + txtCol, false);
		if (gfx != null) gfx.persist = false;
		var spr = new FlxSprite(boxX + (boxW - logicalW) * 0.5, y);
		if (gfx != null) spr.loadGraphic(gfx) else spr.pixels = bmp;
		spr.scale.set(1.0 / scale, 1.0 / scale);
		spr.updateHitbox();
		spr.antialiasing = true;
		spr.active = false;
		spr.scrollFactor.set();
		if (cam != null) spr.cameras = [cam];
		return spr;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		overlayCam = new backend.PsychCamera();
		overlayCam.bgColor.alpha = 0;
		FlxG.cameras.add(overlayCam, false);
		cameras = [overlayCam];

		info = UpdateChecker.getResultSnapshot();
		updateVersion = info.latestTag;
		releaseUrl = (info.releaseUrl != null && info.releaseUrl.length > 0) ? info.releaseUrl : UpdateChecker.RELEASES_URL;

		bg = new FlxSprite(-4, -4).makeGraphic(FlxG.width + 8, FlxG.height + 8, 0xC4000000);
		bg.scrollFactor.set();
		bg.alpha = 0.0;
		bg.cameras = [overlayCam];
		add(bg);

		var cardW = Std.int(Math.min(FlxG.width - 56, 780));
		var cardH:Int = info.isAssetRepair ? 498 : 446;
		var cx:Float = Math.floor((FlxG.width - cardW) * 0.5);
		var cy:Float = Math.floor((FlxG.height - cardH) * 0.5);
		var innerX:Float = cx + 34;
		var innerW:Int = cardW - 68;

		// VIEW A: IDLE NEW VERSION NOTICE
		idleInfoGroup = new FlxGroup();
		add(idleInfoGroup);

		idleInfoGroup.add(OnlineUiKit.makeGlassPanel(cx, cy, cardW, cardH, OnlineUiKit.BG_PANEL_SOLID, 22, OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));

		// Edition / Update subtitle
		var badgeTxt:String = info.isAssetRepair
			? tr('updater_badge_repair', 'ASSET SYNC')
			: (info.isHotfixSameTag
				? tr('updater_badge_hotfix', 'HOTFIX UPDATE')
				: tr('updater_badge_update', 'UPDATE'));
		#if android
		badgeTxt = badgeTxt + ' - ' + (UpdateChecker.IS_FULL_EDITION ? 'FULL' : 'LITE');
		#end
		var badgeCol:Int = (info.isAssetRepair || info.isHotfixSameTag) ? OnlineUiKit.ACCENT_AMBER_TXT : OnlineUiKit.ACCENT_BLUE_TXT;
		idleInfoGroup.add(MiuixUI.makeText(innerX, cy + 26, innerW, badgeTxt, 12, badgeCol, true, LEFT, overlayCam));

		// Title inside header
		var customUpdateName:String = (info.releaseName != null) ? info.releaseName.trim() : '';
		var titleStr:String = info.isAssetRepair
			? tr('updater_title_repair', 'BASE ASSETS OUTDATED!')
			: ((customUpdateName.length > 0)
				? customUpdateName
				: (info.isHotfixSameTag ? tr('updater_title_hotfix', 'NEW UPDATE READY!') : tr('updater_title_new', 'NEW VERSION!')));
		var titleSize:Int = (customUpdateName.length > 26) ? 23 : ((customUpdateName.length > 18) ? 27 : 31);
		idleInfoGroup.add(MiuixUI.makeText(innerX, cy + 54, innerW, titleStr, titleSize, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam));

		// Version Comparison Boxes (Installed > Latest, neutral MIUIX grey insets)
		var vy:Float = cy + 126;
		var vw = Std.int((innerW - 64) * 0.5);
		var vh = 86;

		var localHashRaw:String = (UpdateChecker.BUILD_GIT_HASH != null) ? UpdateChecker.BUILD_GIT_HASH.trim() : '';
		var localHashShort:String = (localHashRaw.length >= 7) ? localHashRaw.substr(0, 7) : localHashRaw;
		var remoteHashRaw:String = (info.remoteCommitShort != null) ? info.remoteCommitShort.trim() : '';
		var remoteHashShort:String = (remoteHashRaw.length >= 7) ? remoteHashRaw.substr(0, 7) : remoteHashRaw;

		var hasLocalHash = (localHashShort.length > 0);
		var hasRemoteHash = (remoteHashShort.length > 0);

		idleInfoGroup.add(OnlineUiKit.makeGlassPanel(innerX, vy, vw, vh, OnlineUiKit.BG_INSET, 14, OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));
		idleInfoGroup.add(MiuixUI.makeText(innerX, vy + 9, vw, tr('updater_your_ver', 'YOUR VERSION'), 11, OnlineUiKit.TXT_MUTED, true, CENTER, overlayCam));
		idleInfoGroup.add(MiuixUI.makeText(innerX, vy + (hasLocalHash ? 26 : 36), vw, MainMenuState.ulisegasVersion, 22, OnlineUiKit.TXT_PRIMARY, true, CENTER, overlayCam));
		if (hasLocalHash)
			idleInfoGroup.add(makeCommitBadgeSprite(innerX, vw, vy + 56, localHashShort, OnlineUiKit.TXT_SECONDARY & 0xFFFFFF, OnlineUiKit.TXT_MUTED & 0xFFFFFF, 0x3FB950, overlayCam));

		idleInfoGroup.add(MiuixUI.makeText(innerX + vw, vy + 28, 64, '>', 24, OnlineUiKit.TXT_MUTED, true, CENTER, overlayCam));

		var rx2:Float = innerX + vw + 64;
		idleInfoGroup.add(OnlineUiKit.makeGlassPanel(rx2, vy, vw, vh, OnlineUiKit.ACCENT_GREEN_BG, 14, OnlineUiKit.ACCENT_GREEN, 1.0, false, overlayCam));
		idleInfoGroup.add(MiuixUI.makeText(rx2, vy + 9, vw, tr('updater_new_ver', 'NEW'), 11, OnlineUiKit.ACCENT_GREEN_TXT, true, CENTER, overlayCam));
		idleInfoGroup.add(MiuixUI.makeText(rx2, vy + (hasRemoteHash ? 26 : 36), vw, info.latestTag, 22, OnlineUiKit.TXT_PRIMARY, true, CENTER, overlayCam));
		if (hasRemoteHash)
			idleInfoGroup.add(makeCommitBadgeSprite(rx2, vw, vy + 56, remoteHashShort, OnlineUiKit.ACCENT_GREEN_TXT & 0xFFFFFF, 0x86EFAC, 0x4ADE80, overlayCam));

		// Friendly Info Box
		var boxY:Float = cy + 228;
		idleInfoGroup.add(OnlineUiKit.makeGlassPanel(innerX, boxY, innerW, 84, OnlineUiKit.BG_INSET, 14, OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));
		var descLine1:String = info.isAssetRepair
			? tr('updater_desc_repair', 'Detected {1} missing or outdated base game files. Sync now to repair automatically.', [info.missingAssetCount])
			: ((info.missingAssetCount > 0 && !info.canUseDeltaPatch)
				? tr('updater_desc_full_sync', 'Update ready! Will also sync {1} missing or outdated base game files.', [info.missingAssetCount])
				: tr('updater_desc_line1', 'A new version of Uli Engine is ready to install.'));
		idleInfoGroup.add(MiuixUI.makeText(innerX + 20, boxY + 16, innerW - 40,
			descLine1, 14, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam));
		idleInfoGroup.add(MiuixUI.makeText(innerX + 20, boxY + 46, innerW - 40,
			tr('updater_desc_line2', 'Your mods, saves, and settings will be preserved.'), 14, OnlineUiKit.ACCENT_GREEN_TXT, true, LEFT, overlayCam));

		// Error toast (hidden unless download fails)
		errorBg = OnlineUiKit.makeGlassPanel(innerX, boxY, innerW, 88, OnlineUiKit.ACCENT_RED_BG, 14, OnlineUiKit.ACCENT_RED, 1.0, false, overlayCam);
		errorBg.visible = false;
		add(errorBg);
		errorTxt = MiuixUI.makeText(innerX + 20, boxY + 18, innerW - 40, '', 14, OnlineUiKit.ACCENT_RED_TXT, true, LEFT, overlayCam);
		errorTxt.visible = false;
		add(errorTxt);

		// Bottom Buttons
		var btnY:Float = info.isAssetRepair ? (cy + cardH - 132) : (cy + cardH - 80);
		var canAuto = InAppUpdater.canSelfUpdate(info);
		if (canAuto)
		{
			var mainW = Std.int((innerW - 28) * 0.48);
			var subW = Std.int((innerW - 28 - mainW) * 0.5);
			var effSz:Float = info.canUseDeltaPatch ? info.patchSizeBytes : info.downloadSizeBytes;
			var szTag = effSz > 0 ? ' (${InAppUpdater.formatBytes(effSz)})' : '';
			var primaryLabel = tr('updater_btn_update', 'Update') + szTag;

			updateBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(innerX, btnY, mainW, 48, primaryLabel, startInAppUpdate,
				OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN, FlxColor.WHITE, 14, 15, overlayCam), 14);
			add(updateBtn);

			githubBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(innerX + mainW + 14, btnY, subW, 48, 'GitHub', openDownloadAndClose,
				OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE, FlxColor.WHITE, 14, 15, overlayCam), 14);
			add(githubBtn);

			skipBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(innerX + mainW + subW + 28, btnY, innerW - mainW - subW - 28, 48, tr('updater_btn_later', 'Later'), dismissModal,
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 14, 15, overlayCam), 14);
			add(skipBtn);
		}
		else
		{
			var btnW = Std.int((innerW - 16) * 0.5);
			githubBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(innerX, btnY, btnW, 48, tr('updater_btn_github', 'Download on GitHub'), openDownloadAndClose,
				OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE, FlxColor.WHITE, 14, 15, overlayCam), 14);
			add(githubBtn);

			skipBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(innerX + btnW + 16, btnY, innerW - btnW - 16, 48, tr('updater_btn_later', 'Later'), dismissModal,
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 14, 15, overlayCam), 14);
			add(skipBtn);
		}

		// only offered for base assets outdated sync notices - never for real engine version/hotfix updates
		if (info.isAssetRepair)
		{
			snoozeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(innerX, btnY + 62, innerW, 42, tr('updater_btn_snooze_30d', "Don't remind for 30 days"), snoozeAssetRepairAndClose,
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_SECONDARY, 12, 13, overlayCam), 12);
			add(snoozeBtn);
		}

		// VIEW B: MINIMAL DOWNLOAD HUD (only phase + big % + progress bar + ETA)
		var dW = Std.int(Math.min(FlxG.width - 80, 760));
		var dH = 330;
		var dx:Float = Math.floor((FlxG.width - dW) * 0.5);
		var dy:Float = Math.floor((FlxG.height - dH) * 0.5);
		var dInX:Float = dx + 32;
		var dInW:Int = dW - 64;

		downloadHudGroup = new FlxGroup();
		add(downloadHudGroup);

		downloadHudGroup.add(OnlineUiKit.makeGlassPanel(dx, dy, dW, dH, OnlineUiKit.BG_PANEL_SOLID, 22, OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));

		phasePillBg = OnlineUiKit.makeGlassPanel(dInX, dy + 28, 168, 34, OnlineUiKit.ACCENT_BLUE_BG, 10, OnlineUiKit.ACCENT_BLUE, 1.0, false, overlayCam);
		downloadHudGroup.add(phasePillBg);

		phasePillTxt = MiuixUI.makeText(dInX, dy + 35, 168, tr('online_phase_downloading', 'DOWNLOADING'), 12, OnlineUiKit.ACCENT_BLUE_TXT, true, CENTER, overlayCam);
		downloadHudGroup.add(phasePillTxt);

		var dlHeaderStr = (customUpdateName.length > 0)
			? '${info.latestTag} - $customUpdateName'
			: 'Uli Engine ${info.latestTag}';
		dlTitleTxt = MiuixUI.makeText(dInX + 182, dy + 34, dInW - 310, dlHeaderStr, 18, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam);
		downloadHudGroup.add(dlTitleTxt);

		dlPctTxt = MiuixUI.makeText(dInX + dInW - 140, dy + 22, 140, '0%', 34, OnlineUiKit.TXT_PRIMARY, true, RIGHT, overlayCam);
		_lastDlPct = 0;
		downloadHudGroup.add(dlPctTxt);

		transferBar = new OnlineTransferBar(dInX, dy + 114, dInW, 24, OnlineUiKit.ACCENT_BLUE, overlayCam);
		downloadHudGroup.add(transferBar);

		dlEtaTxt = MiuixUI.makeText(dInX, dy + 162, dInW, tr('online_eta_estimating', 'Estimating time remaining...'), 17, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam);
		downloadHudGroup.add(dlEtaTxt);

		dlHintTxt = MiuixUI.makeText(dInX, dy + 198, dInW, tr('updater_keep_open', 'Keep the game open until it finishes.'), 13, OnlineUiKit.TXT_MUTED, false, LEFT, overlayCam);
		downloadHudGroup.add(dlHintTxt);

		cancelBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(dx + dW - 196, dy + dH - 72, 164, 44, tr('online_cancel_btn', 'Cancel'), cancelInAppUpdate,
			OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 12, 14, overlayCam), 12);
		cancelBtn.visible = false;
		add(cancelBtn);

		downloadHudGroup.visible = false;
		downloadHudGroup.active = false;

		FlxTween.tween(bg, {alpha: 1.0}, 0.20, {ease: FlxEase.sineOut});
	}

	function startInAppUpdate()
	{
		if (leftState || _isUpdating) return;
		FlxG.sound.play(Paths.sound('confirmMenu'));
		_isUpdating = true;

		if (errorBg != null) errorBg.visible = false;
		if (errorTxt != null) { errorTxt.visible = false; errorTxt.text = ''; }

		idleInfoGroup.visible = false;
		idleInfoGroup.active = false;
		downloadHudGroup.visible = true;
		downloadHudGroup.active = true;
		transferBar.setImmediate(0);
		if (dlPctTxt != null && _lastDlPct != 0)
		{
			_lastDlPct = 0;
			dlPctTxt.text = '0%';
		}
		dlEtaTxt.text = tr('online_eta_estimating', 'Estimating time remaining...');

		if (updateBtn != null) updateBtn.visible = false;
		if (githubBtn != null) githubBtn.visible = false;
		if (skipBtn != null) skipBtn.visible = false;
		if (snoozeBtn != null) snoozeBtn.visible = false;
		cancelBtn.visible = true;

		InAppUpdater.startUpdate(info);
	}

	function cancelInAppUpdate()
	{
		if (!_isUpdating) return;
		FlxG.sound.play(Paths.sound('cancelMenu'));
		InAppUpdater.cancel();
	}

	function restoreIdleButtons(showDownloadView:Bool = false)
	{
		_isUpdating = false;
		cancelBtn.visible = false;
		downloadHudGroup.visible = showDownloadView;
		downloadHudGroup.active = showDownloadView;
		idleInfoGroup.visible = !showDownloadView;
		idleInfoGroup.active = !showDownloadView;
		if (updateBtn != null) updateBtn.visible = true;
		if (githubBtn != null) githubBtn.visible = true;
		if (skipBtn != null) skipBtn.visible = true;
		if (snoozeBtn != null) snoozeBtn.visible = info.isAssetRepair && !showDownloadView;
	}

	function snoozeAssetRepairAndClose()
	{
		if (leftState || _isUpdating || !info.isAssetRepair) return;
		leftState = true;
		UpdateChecker.snoozeAssetRepair30Days();
		UpdateChecker.warningDismissed = true;
		FlxG.sound.play(Paths.sound('cancelMenu'));
		closeCleanly();
	}

	function openDownloadAndClose()
	{
		if (leftState) return;
		leftState = true;
		UpdateChecker.warningDismissed = true;
		FlxG.sound.play(Paths.sound('confirmMenu'));
		CoolUtil.browserLoad(releaseUrl);
		closeCleanly();
	}

	function dismissModal()
	{
		if (leftState || _isUpdating) return;
		leftState = true;
		UpdateChecker.warningDismissed = true;
		FlxG.sound.play(Paths.sound('cancelMenu'));
		closeCleanly();
	}

	function closeCleanly()
	{
		#if mobile
		if (touchPad != null) touchPad.deactivate();
		#end
		if (FlxG.state != null) FlxG.state.persistentUpdate = true;
		close();
	}

	function syncDownloadHud(prog:UpdaterProgress)
	{
		var phase = prog.phase != null ? prog.phase : 'downloading';
		switch (phase)
		{
			case 'extracting':
				phasePillTxt.text = tr('updater_phase_extracting', 'EXTRACTING');
				transferBar.setAccentColor(OnlineUiKit.ACCENT_VIOLET);
			case 'installing':
				phasePillTxt.text = tr('updater_phase_installing', 'INSTALLING');
				transferBar.setAccentColor(OnlineUiKit.ACCENT_GREEN);
			case 'done':
				phasePillTxt.text = tr('updater_phase_ready', 'READY');
				transferBar.setAccentColor(OnlineUiKit.ACCENT_GREEN);
			default:
				phasePillTxt.text = tr('online_phase_downloading', 'DOWNLOADING');
				transferBar.setAccentColor(OnlineUiKit.ACCENT_BLUE);
		}

		var pct = Std.int(Math.max(0, Math.min(100, prog.percent)));
		if (dlPctTxt != null && pct != _lastDlPct)
		{
			_lastDlPct = pct;
			dlPctTxt.text = '$pct%';
		}
		transferBar.targetProgress = pct / 100.0;

		if (prog.speedBps > 512 && phase == 'downloading' && prog.totalBytes > 0)
		{
			var remBytes = Math.max(0.0, prog.totalBytes - prog.bytesDone);
			var etaStr:String = OnlineUiKit.formatEta(remBytes, prog.speedBps);
			dlEtaTxt.text = tr('online_eta_remaining', 'Estimated time: {1}', [etaStr]);
		}
		else if (phase == 'extracting' || phase == 'installing')
		{
			dlEtaTxt.text = tr('updater_almost_done', 'Almost done...');
		}
		else
		{
			dlEtaTxt.text = tr('online_eta_estimating', 'Estimating time remaining...');
		}
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (_isUpdating)
		{
			var prog = InAppUpdater.getProgress();
			syncDownloadHud(prog);

			if (!prog.active && (prog.phase == 'error' || prog.phase == 'cancelled' || prog.phase == 'done'))
			{
				if (prog.phase == 'error')
				{
					restoreIdleButtons(false);
					errorBg.visible = true;
					errorTxt.visible = true;
					errorTxt.text = tr('updater_err_prefix', 'Update error: ')
						+ ((prog.error != null && prog.error.length > 0) ? prog.error : tr('updater_err_fallback', 'Try downloading from GitHub.'));
				}
				else if (prog.phase == 'cancelled')
				{
					restoreIdleButtons(false);
				}
				else if (prog.phase == 'done')
				{
					restoreIdleButtons(true);
				}
			}
			return;
		}

		if (!leftState)
		{
			if (controls.ACCEPT)
			{
				if (InAppUpdater.canSelfUpdate(info))
					startInAppUpdate();
				else
					openDownloadAndClose();
			}
			else if (!Controls.isBackSuppressed() && (controls.BACK #if android || FlxG.android.justReleased.BACK #end))
			{
				dismissModal();
			}
		}
	}

	override function destroy()
	{
		if (_isUpdating) InAppUpdater.cancel();
		super.destroy();
		if (overlayCam != null)
		{
			if (FlxG.cameras.list.contains(overlayCam))
				FlxG.cameras.remove(overlayCam, true);
			else
				overlayCam.destroy();
			overlayCam = null;
		}
	}
}
