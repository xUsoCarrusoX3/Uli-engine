package substates;

import backend.ModImporter;
import backend.ModImporter.ModImportInfo;
import backend.optimizer.ModAssetScanner;
import backend.optimizer.ModAssetScanner.ModScanReport;
import backend.optimizer.ModOptimizerEngine;
import backend.optimizer.ModOptimizerEngine.OptimizeMode;
import backend.optimizer.ModOptimizerEngine.OptimizeProgress;
import flixel.FlxCamera;
import flixel.group.FlxSpriteGroup;
import flixel.util.FlxSpriteUtil;
import openfl.display.BitmapData;
import sys.FileSystem;
import sys.thread.Mutex;
import sys.thread.Thread;

enum ImportModalMode
{
	WAITING_PICKER;
	INSPECTING;
	CONFIRM;
	EXTRACTING;
	SCANNING_OPT;
	OPTIMIZING;
	ERROR(msg:String);
}

class ImportModConfirmSubState extends MusicBeatSubstate
{
	var onSuccessReload:String->Void;
	var mode:ImportModalMode;

	var camOverlay:FlxCamera;
	var dimBG:FlxSprite;
	var cardGroup:FlxSpriteGroup;
	var cardBG:FlxSprite;
	var accentStripe:FlxSprite;

	var headerTxt:FlxText;
	var badgeTxt:FlxText;
	var titleTxt:FlxText;
	var pathTxt:FlxText;
	var descTxt:FlxText;
	var statsBg:FlxSprite;
	var statsTxt:FlxText;
	var optHintTxt:FlxText;
	var statusTxt:FlxText;
	var optFileTxt:FlxText;
	var optStatsTxt:FlxText;
	var optBarTrack:FlxSprite;
	var optBarFill:FlxSprite;
	var optBarW:Int = 620;

	var iconFrame:FlxSprite;
	var iconSpr:FlxSprite;

	var btnCancelBG:FlxSprite;
	var btnCancelTxt:FlxText;
	var btnConfirmBG:FlxSprite;
	var btnConfirmTxt:FlxText;
	var btnOptBG:FlxSprite;
	var btnOptTxt:FlxText;

	var info:ModImportInfo = null;
	// 0 = cancel, 1 = import mod, 2 = import + optimize
	var selectedBtn:Int = 1;
	var canInteract:Bool = false;
	var isExternalLaunch:Bool = false;
	var cardW:Int = 760;
	var cardH:Int = 434;
	var cardX:Float = 0;
	var cardY:Float = 0;

	// post-extract native optimization pipeline (reuses ModAssetScanner + ModOptimizerEngine)
	var _optTargetFolder:String = '';
	var _optEngine:ModOptimizerEngine = null;
	var _optScanMutex:Mutex = new Mutex();
	var _optScanDone:Bool = false;
	var _optScanStatus:String = '';
	var _optScanReport:ModScanReport = null;

	public function new(initialMode:ImportModalMode, ?archivePath:String, ?onSuccessReload:String->Void, isExternalLaunch:Bool = false)
	{
		super();
		this.mode = initialMode;
		this.onSuccessReload = onSuccessReload;
		this.isExternalLaunch = isExternalLaunch;
		if (archivePath != null && archivePath.length > 0)
			startInspection(archivePath);
	}

	override function create()
	{
		super.create();

		camOverlay = new FlxCamera();
		camOverlay.bgColor.alpha = 0;
		FlxG.cameras.add(camOverlay, false);

		dimBG = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		dimBG.alpha = 0;
		dimBG.scrollFactor.set();
		add(dimBG);
		FlxTween.tween(dimBG, {alpha: 0.72}, 0.2, {ease: FlxEase.quadOut});

		cardX = (FlxG.width - cardW) * 0.5;
		cardY = (FlxG.height - cardH) * 0.5;

		cardGroup = new FlxSpriteGroup();
		add(cardGroup);

		var border:FlxSprite = FlxSpriteUtil.drawRoundRect(
			new FlxSprite(cardX - 2, cardY - 2).makeGraphic(cardW + 4, cardH + 4, FlxColor.TRANSPARENT),
			0, 0, cardW + 4, cardH + 4, 22, 22, online.OnlineUiKit.BORDER_SUBTLE
		);
		cardGroup.add(border);

		cardBG = FlxSpriteUtil.drawRoundRect(
			new FlxSprite(cardX, cardY).makeGraphic(cardW, cardH, FlxColor.TRANSPARENT),
			0, 0, cardW, cardH, 20, 20, online.OnlineUiKit.BG_PANEL_SOLID
		);
		cardGroup.add(cardBG);

		accentStripe = new FlxSprite(cardX + 24, cardY + 14).makeGraphic(cardW - 48, 4, online.OnlineUiKit.ACCENT_BLUE);
		accentStripe.visible = false;
		cardGroup.add(accentStripe);

		headerTxt = new FlxText(cardX + 26, cardY + 26, 440, Language.getPhrase('import_mod_title', 'Import Mod Archive'), 18);
		headerTxt.setFormat(Paths.font('vcr.ttf'), 18, online.OnlineUiKit.TXT_SECONDARY, LEFT);
		cardGroup.add(headerTxt);

		badgeTxt = new FlxText(cardX + 470, cardY + 26, cardW - 496, '', 15);
		badgeTxt.setFormat(Paths.font('vcr.ttf'), 15, online.OnlineUiKit.ACCENT_BLUE_TXT, RIGHT);
		cardGroup.add(badgeTxt);

		iconFrame = FlxSpriteUtil.drawRoundRect(
			new FlxSprite(cardX + 26, cardY + 66).makeGraphic(124, 124, FlxColor.TRANSPARENT),
			0, 0, 124, 124, 16, 16, online.OnlineUiKit.BG_INSET
		);
		cardGroup.add(iconFrame);

		iconSpr = new FlxSprite(cardX + 34, cardY + 74);
		iconSpr.makeGraphic(108, 108, online.OnlineUiKit.BG_INSET);
		iconSpr.visible = false;
		cardGroup.add(iconSpr);

		titleTxt = new FlxText(cardX + 168, cardY + 66, cardW - 196, '', 26);
		titleTxt.setFormat(Paths.font('vcr.ttf'), 26, online.OnlineUiKit.TXT_PRIMARY, LEFT);
		cardGroup.add(titleTxt);

		pathTxt = new FlxText(cardX + 168, cardY + 100, cardW - 196, '', 15);
		pathTxt.setFormat(Paths.font('vcr.ttf'), 15, online.OnlineUiKit.ACCENT_BLUE_TXT, LEFT);
		cardGroup.add(pathTxt);

		descTxt = new FlxText(cardX + 168, cardY + 126, cardW - 196, '', 16);
		descTxt.setFormat(Paths.font('vcr.ttf'), 16, online.OnlineUiKit.TXT_SECONDARY, LEFT);
		cardGroup.add(descTxt);

		statsBg = FlxSpriteUtil.drawRoundRect(
			new FlxSprite(cardX + 26, cardY + 220).makeGraphic(cardW - 52, 54, FlxColor.TRANSPARENT),
			0, 0, cardW - 52, 54, 12, 12, online.OnlineUiKit.BG_INSET
		);
		cardGroup.add(statsBg);

		statsTxt = new FlxText(cardX + 40, cardY + 236, cardW - 80, '', 17);
		statsTxt.setFormat(Paths.font('vcr.ttf'), 17, online.OnlineUiKit.TXT_PRIMARY, CENTER);
		cardGroup.add(statsTxt);

		optHintTxt = new FlxText(cardX + 28, cardY + 288, cardW - 56, '', 14);
		optHintTxt.setFormat(Paths.font('vcr.ttf'), 14, online.OnlineUiKit.ACCENT_BLUE_TXT, CENTER);
		optHintTxt.visible = false;
		cardGroup.add(optHintTxt);

		statusTxt = new FlxText(cardX + 40, cardY + 145, cardW - 80, '', 22);
		statusTxt.setFormat(Paths.font('vcr.ttf'), 22, online.OnlineUiKit.TXT_PRIMARY, CENTER);
		cardGroup.add(statusTxt);

		optFileTxt = new FlxText(cardX + 40, cardY + 188, cardW - 80, '', 14);
		optFileTxt.setFormat(Paths.font('vcr.ttf'), 14, online.OnlineUiKit.TXT_SECONDARY, CENTER);
		optFileTxt.visible = false;
		cardGroup.add(optFileTxt);

		optBarW = cardW - 120;
		var barX:Float = cardX + 60;
		var barY:Float = cardY + 230;
		optBarTrack = FlxSpriteUtil.drawRoundRect(
			new FlxSprite(barX, barY).makeGraphic(optBarW, 18, FlxColor.TRANSPARENT),
			0, 0, optBarW, 18, 9, 9, online.OnlineUiKit.BG_INSET
		);
		optBarTrack.visible = false;
		cardGroup.add(optBarTrack);

		optBarFill = new FlxSprite(barX, barY).makeGraphic(1, 18, online.OnlineUiKit.ACCENT_BLUE);
		optBarFill.origin.set(0, 0);
		optBarFill.visible = false;
		cardGroup.add(optBarFill);

		optStatsTxt = new FlxText(cardX + 40, cardY + 264, cardW - 80, '', 16);
		optStatsTxt.setFormat(Paths.font('vcr.ttf'), 16, 0xFF86EFAC, CENTER);
		optStatsTxt.visible = false;
		cardGroup.add(optStatsTxt);

		var btnH = 56;
		var btnY:Float = cardY + cardH - btnH - 24;
		var cancelW = 172;
		var confirmW = 236;
		var optW = 276;
		var gap = 14;
		var totalRowW:Int = cancelW + gap + confirmW + gap + optW;
		var cancelX = cardX + (cardW - totalRowW) * 0.5;
		var confirmX:Float = cancelX + cancelW + gap;
		var optX:Float = confirmX + confirmW + gap;

		btnCancelBG = FlxSpriteUtil.drawRoundRect(
			new FlxSprite(cancelX, btnY).makeGraphic(cancelW, btnH, FlxColor.TRANSPARENT),
			0, 0, cancelW, btnH, 14, 14, FlxColor.WHITE
		);
		btnCancelBG.color = online.OnlineUiKit.BTN_SECONDARY;
		cardGroup.add(btnCancelBG);

		btnCancelTxt = new FlxText(cancelX, btnY + 17, cancelW, Language.getPhrase('cancel_button', 'CANCEL'), 18);
		btnCancelTxt.setFormat(Paths.font('vcr.ttf'), 18, online.OnlineUiKit.BTN_SECONDARY_TXT, CENTER);
		cardGroup.add(btnCancelTxt);

		btnConfirmBG = FlxSpriteUtil.drawRoundRect(
			new FlxSprite(confirmX, btnY).makeGraphic(confirmW, btnH, FlxColor.TRANSPARENT),
			0, 0, confirmW, btnH, 14, 14, FlxColor.WHITE
		);
		btnConfirmBG.color = 0xFF22C55E;
		cardGroup.add(btnConfirmBG);

		btnConfirmTxt = new FlxText(confirmX, btnY + 17, confirmW, Language.getPhrase('import_confirm_button', 'IMPORT MOD'), 18);
		btnConfirmTxt.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, CENTER);
		cardGroup.add(btnConfirmTxt);

		btnOptBG = FlxSpriteUtil.drawRoundRect(
			new FlxSprite(optX, btnY).makeGraphic(optW, btnH, FlxColor.TRANSPARENT),
			0, 0, optW, btnH, 14, 14, FlxColor.WHITE
		);
		btnOptBG.color = 0xFF2563EB;
		cardGroup.add(btnOptBG);

		btnOptTxt = new FlxText(optX, btnY + 17, optW, Language.getPhrase('import_optimize_button', 'IMPORT + OPTIMIZE'), 17);
		btnOptTxt.setFormat(Paths.font('vcr.ttf'), 17, FlxColor.WHITE, CENTER);
		cardGroup.add(btnOptTxt);

		for (member in members)
			if (member != null && Std.isOfType(member, flixel.FlxBasic))
				cast(member, flixel.FlxBasic).cameras = [camOverlay];

		cardGroup.scale.set(0.94, 0.94);
		cardGroup.alpha = 0;
		FlxTween.tween(cardGroup, {'scale.x': 1, 'scale.y': 1, alpha: 1}, 0.22, {ease: FlxEase.backOut});

		refreshVisualState();
	}

	public function startInspection(archivePath:String)
	{
		mode = INSPECTING;
		refreshVisualState();
		ModImporter.inspectAsync(archivePath, function(result:ModImportInfo) {
			info = result;
			if (result == null || !result.valid)
			{
				ModImporter.cleanupPreview(result);
				ModImporter.cleanupCachedArchive(archivePath);
				mode = ERROR((result != null && result.error != null) ? result.error : 'Invalid mod archive.');
			}
			else
			{
				selectedBtn = 1;
				mode = CONFIRM;
			}
			refreshVisualState();
		});
	}

	public function showError(msg:String)
	{
		mode = ERROR(msg);
		refreshVisualState();
	}

	function refreshVisualState()
	{
		if (headerTxt == null) return;

		var showDetail = false;
		var showButtons = false;
		var showConfirmBtns = false;
		var showOptProgress = false;

		switch (mode)
		{
			case WAITING_PICKER:
				statusTxt.visible = true;
				statusTxt.color = FlxColor.WHITE;
				statusTxt.text = isExternalLaunch
					? Language.getPhrase('import_inspecting', 'Inspecting archive structure...')
					: Language.getPhrase('import_waiting_picker', 'Waiting for archive selection...');
				canInteract = true;

			case INSPECTING:
				statusTxt.visible = true;
				statusTxt.color = FlxColor.WHITE;
				statusTxt.text = Language.getPhrase('import_inspecting', 'Inspecting archive structure...');
				canInteract = false;

			case EXTRACTING:
				statusTxt.visible = true;
				statusTxt.color = 0xFF86EFAC;
				statusTxt.text = Language.getPhrase('import_extracting', 'Extracting mod files...\nPlease wait');
				canInteract = false;

			case SCANNING_OPT:
				headerTxt.text = Language.getPhrase('import_opt_running', 'OPTIMIZING INSTALLED MOD');
				accentStripe.color = 0xFF3B82F6;
				statusTxt.visible = true;
				statusTxt.color = 0xFF93C5FD;
				statusTxt.text = Language.getPhrase('import_opt_scanning', 'Scanning mod files for optimization...');
				canInteract = false;

			case OPTIMIZING:
				headerTxt.text = Language.getPhrase('import_opt_running', 'OPTIMIZING INSTALLED MOD');
				accentStripe.color = 0xFF3B82F6;
				statusTxt.visible = true;
				statusTxt.color = FlxColor.WHITE;
				statusTxt.text = 'Optimizing...';
				showOptProgress = true;
				showButtons = true;
				showConfirmBtns = false;
				canInteract = true;

			case CONFIRM:
				showDetail = true;
				showButtons = true;
				showConfirmBtns = true;
				canInteract = true;
				statusTxt.visible = false;
				populateConfirmCard();

			case ERROR(msg):
				statusTxt.visible = true;
				statusTxt.color = 0xFFFCA5A5;
				statusTxt.text = msg;
				headerTxt.text = Language.getPhrase('import_invalid_title', 'CANNOT IMPORT MOD');
				accentStripe.color = 0xFFEF4444;
				showButtons = true;
				showConfirmBtns = false;
				canInteract = true;
		}

		iconFrame.visible = showDetail;
		if (!showDetail) iconSpr.visible = false;
		titleTxt.visible = pathTxt.visible = descTxt.visible = statsBg.visible = statsTxt.visible = badgeTxt.visible = showDetail;
		optHintTxt.visible = showDetail;

		optFileTxt.visible = optBarTrack.visible = optBarFill.visible = optStatsTxt.visible = showOptProgress;

		btnCancelBG.visible = btnCancelTxt.visible = showButtons;
		btnConfirmBG.visible = btnConfirmTxt.visible = showButtons && showConfirmBtns;
		btnOptBG.visible = btnOptTxt.visible = showButtons && showConfirmBtns;

		if (showButtons && !showConfirmBtns)
		{
			btnCancelBG.x = cardX + (cardW - btnCancelBG.width) * 0.5;
			btnCancelTxt.x = btnCancelBG.x;
			btnCancelTxt.text = (mode == OPTIMIZING)
				? Language.getPhrase('import_opt_stop', 'STOP SAFELY')
				: 'OK';
		}
		else if (showButtons)
		{
			var totalRowW:Float = btnCancelBG.width + 14 + btnConfirmBG.width + 14 + btnOptBG.width;
			var cancelX = cardX + (cardW - totalRowW) * 0.5;
			btnCancelBG.x = cancelX;
			btnCancelTxt.x = cancelX;
			btnCancelTxt.text = Language.getPhrase('cancel_button', 'CANCEL');
		}
		updateButtonSelection();
	}

	function populateConfirmCard()
	{
		if (info == null) return;
		headerTxt.text = Language.getPhrase('import_mod_ready', 'READY TO IMPORT MOD');
		accentStripe.color = info.color;

		var layoutLabel:String = switch (info.layout)
		{
			case 'root': 'ROOT ARCHIVE';
			case 'nested_mods': 'MODS/ FOLDER';
			default: 'WRAPPED FOLDER';
		};
		badgeTxt.visible = true;
		badgeTxt.text = '${info.archiveExt} ($layoutLabel)';

		titleTxt.visible = pathTxt.visible = descTxt.visible = statsBg.visible = statsTxt.visible = true;
		titleTxt.text = clipText(info.modName, 28);

		pathTxt.color = info.existsAlready ? 0xFFFBBF24 : 0xFF93C5FD;
		pathTxt.text = 'mods/${info.folderName}/' + (info.existsAlready ? '  (REPLACES EXISTING)' : '');

		descTxt.text = clipText(info.description, 138);

		var sizeStr:String = formatSize(info.totalBytes);
		var packTag = info.hasPackJson ? 'pack.json' : 'No pack.json';
		statsTxt.text = '${info.weeksCount} Weeks | ${info.songsCount} Songs | ${info.fileCount} Files | $sizeStr | $packTag';

		btnConfirmTxt.text = info.existsAlready
			? Language.getPhrase('import_replace_button', 'REPLACE & IMPORT')
			: Language.getPhrase('import_confirm_button', 'IMPORT MOD');
		btnOptTxt.text = Language.getPhrase('import_optimize_button', 'IMPORT + OPTIMIZE');

		iconFrame.visible = true;
		loadPreviewIcon();
	}

	function loadPreviewIcon()
	{
		iconSpr.visible = false;
		if (info != null && info.previewIconPath != null && FileSystem.exists(info.previewIconPath))
		{
			try
			{
				var bmp:BitmapData = BitmapData.fromFile(info.previewIconPath);
				if (bmp != null)
				{
					iconSpr.loadGraphic(bmp);
					if (bmp.width > 150)
					{
						// Psych mod pack icons can be 150x150 or 300x150 double icons; crop left half if wide
						iconSpr.loadGraphic(bmp, true, Std.int(Math.min(bmp.width, bmp.height)), bmp.height);
					}
					iconSpr.setGraphicSize(108, 108);
					iconSpr.updateHitbox();
					iconSpr.setPosition(iconFrame.x + (iconFrame.width - iconSpr.width) * 0.5, iconFrame.y + (iconFrame.height - iconSpr.height) * 0.5);
					iconSpr.antialiasing = ClientPrefs.data.antialiasing;
					iconSpr.visible = true;
					return;
				}
			}
			catch (_:Dynamic) {}
		}

		// fallback clean icon
		try
		{
			iconSpr.loadGraphic(Paths.image('unknownMod'));
			iconSpr.setGraphicSize(108, 108);
			iconSpr.updateHitbox();
			iconSpr.setPosition(iconFrame.x + (iconFrame.width - iconSpr.width) * 0.5, iconFrame.y + (iconFrame.height - iconSpr.height) * 0.5);
			iconSpr.visible = true;
		}
		catch (_:Dynamic) {}
	}

	function updateButtonSelection()
	{
		if (btnCancelBG == null || btnConfirmBG == null || btnOptBG == null) return;
		var showConfirm:Bool = btnConfirmBG.visible;
		if (!showConfirm)
		{
			btnCancelBG.color = (mode == OPTIMIZING) ? 0xFFDC2626 : 0xFF3B82F6;
			btnCancelBG.alpha = 1;
			return;
		}

		var isReplace:Bool = (info != null && info.existsAlready);
		btnCancelBG.color = (selectedBtn == 0) ? online.OnlineUiKit.BTN_SECONDARY_HOVER : online.OnlineUiKit.BTN_SECONDARY;
		btnCancelBG.alpha = (selectedBtn == 0) ? 1.0 : 0.80;

		btnConfirmBG.color = (selectedBtn == 1)
			? (isReplace ? 0xFFF59E0B : 0xFF22C55E)
			: (isReplace ? 0xFFB45309 : 0xFF15803D);
		btnConfirmBG.alpha = (selectedBtn == 1) ? 1.0 : 0.78;

		btnOptBG.color = (selectedBtn == 2) ? 0xFF3B82F6 : 0xFF1D4ED8;
		btnOptBG.alpha = (selectedBtn == 2) ? 1.0 : 0.80;

		if (optHintTxt != null)
		{
			optHintTxt.text = (selectedBtn == 2)
				? Language.getPhrase('import_opt_hint', 'Extracts and natively optimizes PNGs, oversized atlases (1:1) & OGG audio')
				: '';
		}
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		ModImporter.pollMainThreadCallbacks();

		#if android
		switch (mode)
		{
			case WAITING_PICKER:
				if (isExternalLaunch)
				{
					var ext = ModImporter.pollExternalArchive();
					if (ext.error.length > 0)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.7);
						showError(ext.error);
					}
					else if (ext.path.length > 0)
					{
						startInspection(ext.path);
					}
				}
				else
				{
					var poll = ModImporter.pollAndroidPicker();
					if (poll.error.length > 0)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.7);
						showError(poll.error);
					}
					else if (poll.cancelled)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
						closeModal();
						return;
					}
					else if (poll.path.length > 0)
					{
						startInspection(poll.path);
					}
				}
			default:
		}
		#end

		switch (mode)
		{
			case SCANNING_OPT:
				_optScanMutex.acquire();
				var done:Bool = _optScanDone;
				var st:String = _optScanStatus;
				var rep:ModScanReport = _optScanReport;
				_optScanMutex.release();

				if (statusTxt != null && st.length > 0)
					statusTxt.text = st;

				if (done)
				{
					if (rep == null || (rep.pngEntries.length == 0 && rep.audioEntries.length == 0))
					{
						finishInstallSuccess(_optTargetFolder);
						return;
					}
					_optEngine = new ModOptimizerEngine();
					// same safe normal optimizer logic as ModOptimizerState
					_optEngine.startAsync(rep, OptimizeMode.NORMAL_SAFE, false);
					mode = OPTIMIZING;
					refreshVisualState();
				}
				return;

			case OPTIMIZING:
				if (_optEngine != null)
				{
					var p:OptimizeProgress = _optEngine.getProgress();
					var pct:Float = (p.total > 0) ? (p.completed / p.total) : 1.0;
					if (statusTxt != null) statusTxt.text = p.phase;
					if (optFileTxt != null) optFileTxt.text = clipText(p.currentFile, 64);
					if (optBarFill != null) optBarFill.scale.x = Math.max(1, optBarW * pct);
					var saved = Math.max(0, p.bytesBefore - p.bytesAfter);
					if (optStatsTxt != null)
						optStatsTxt.text = '${p.completed} / ${p.total} (${Math.round(pct * 100)}%)  •  Saved: ${formatSize(saved)}  •  PNG: ${p.imagesOptimized}  OGG: ${p.audioOptimized}';

					var hasOverlayCamOpt:Bool = (camOverlay != null && camOverlay.exists && camOverlay.scroll != null);
					var clickedStop = (hasOverlayCamOpt && FlxG.mouse.justPressed && FlxG.mouse.overlaps(btnCancelBG, camOverlay));
					if (clickedStop || controls.BACK)
					{
						_optEngine.requestCancel();
						if (statusTxt != null) statusTxt.text = 'Stopping safely after current file...';
					}

					if (p.finished)
					{
						Paths.freeGraphicsFromMemory();
						finishInstallSuccess(_optTargetFolder);
						return;
					}
				}
				return;

			default:
		}

		if (!canInteract) return;

		switch (mode)
		{
			case WAITING_PICKER:
				if (controls.BACK)
				{
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
					closeModal();
				}

			case CONFIRM:
				if (controls.UI_LEFT_P)
				{
					selectedBtn = (selectedBtn + 2) % 3;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
					updateButtonSelection();
				}
				else if (controls.UI_RIGHT_P)
				{
					selectedBtn = (selectedBtn + 1) % 3;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
					updateButtonSelection();
				}

				var hasOverlayCam:Bool = (camOverlay != null && camOverlay.exists && camOverlay.scroll != null);
				if (hasOverlayCam && FlxG.mouse.overlaps(btnCancelBG, camOverlay))
				{
					if (selectedBtn != 0) { selectedBtn = 0; updateButtonSelection(); }
					if (FlxG.mouse.justPressed)
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
						closeModal();
						return;
					}
				}
				else if (hasOverlayCam && FlxG.mouse.overlaps(btnConfirmBG, camOverlay))
				{
					if (selectedBtn != 1) { selectedBtn = 1; updateButtonSelection(); }
					if (FlxG.mouse.justPressed)
					{
						triggerConfirm(false);
						return;
					}
				}
				else if (hasOverlayCam && FlxG.mouse.overlaps(btnOptBG, camOverlay))
				{
					if (selectedBtn != 2) { selectedBtn = 2; updateButtonSelection(); }
					if (FlxG.mouse.justPressed)
					{
						triggerConfirm(true);
						return;
					}
				}

				if (controls.ACCEPT)
				{
					if (selectedBtn == 1) triggerConfirm(false);
					else if (selectedBtn == 2) triggerConfirm(true);
					else
					{
						FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
						closeModal();
					}
				}
				else if (controls.BACK)
				{
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
					closeModal();
				}

			case ERROR(_):
				var canClickCancel:Bool = (camOverlay != null && camOverlay.exists && camOverlay.scroll != null && FlxG.mouse.overlaps(btnCancelBG, camOverlay));
				if (controls.ACCEPT || controls.BACK || (FlxG.mouse.justPressed && canClickCancel))
				{
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
					closeModal();
				}

			default:
		}
	}

	function triggerConfirm(optimizeAfter:Bool)
	{
		if (info == null || !info.valid) return;
		FlxG.sound.play(Paths.sound('confirmMenu'), 0.7);
		mode = EXTRACTING;
		refreshVisualState();

		var targetFolder:String = info.folderName;
		ModImporter.extractAsync(info, function(ok:Bool, err:String) {
			if (!ok)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.7);
				showError(err != null && err.length > 0 ? err : 'Extraction failed.');
				return;
			}
			if (optimizeAfter)
			{
				startPostInstallOptimization(targetFolder);
				return;
			}
			finishInstallSuccess(targetFolder);
		});
	}

	function startPostInstallOptimization(targetFolder:String)
	{
		_optTargetFolder = targetFolder;
		var modRoot = Paths.mods(targetFolder).replace('\\', '/');
		if (!FileSystem.exists(modRoot) || !FileSystem.isDirectory(modRoot))
		{
			finishInstallSuccess(targetFolder);
			return;
		}

		_optScanMutex.acquire();
		_optScanDone = false;
		_optScanReport = null;
		_optScanStatus = Language.getPhrase('import_opt_scanning', 'Scanning mod files for optimization...');
		_optScanMutex.release();

		mode = SCANNING_OPT;
		refreshVisualState();

		Thread.create(function() {
			var rep:ModScanReport = null;
			try
			{
				rep = ModAssetScanner.scanMod(targetFolder, modRoot, function(msg:String) {
					_optScanMutex.acquire();
					_optScanStatus = msg;
					_optScanMutex.release();
				});
			}
			catch (_:Dynamic)
			{
				rep = null;
			}
			_optScanMutex.acquire();
			_optScanReport = rep;
			_optScanDone = true;
			_optScanMutex.release();
		});
	}

	function finishInstallSuccess(targetFolder:String)
	{
		FlxG.sound.play(Paths.sound('confirmMenu'), 0.8);
		#if mobile
		mobile.MobileHaptic.vibrate(35, 175);
		#end
		var cb = onSuccessReload;
		prepareForClose();
		close();
		if (cb != null) cb(targetFolder);
	}

	function closeModal()
	{
		if (_optEngine != null && _optEngine.isRunning())
			_optEngine.requestCancel();
		if (info != null)
		{
			ModImporter.cleanupPreview(info);
			ModImporter.cleanupCachedArchive(info.archivePath);
		}
		prepareForClose();
		close();
	}

	function prepareForClose()
	{
		canInteract = false;
		if (camOverlay != null)
			camOverlay.visible = false;
		#if mobile
		if (touchPad != null)
			touchPad.deactivate();
		#end
	}

	function cleanupCamera()
	{
		if (camOverlay != null)
		{
			FlxG.cameras.remove(camOverlay, true);
			camOverlay = null;
		}
	}

	override function destroy()
	{
		if (_optEngine != null && _optEngine.isRunning())
			_optEngine.requestCancel();
		#if mobile
		if (touchPad != null)
			touchPad.deactivate();
		#end
		super.destroy();
		cleanupCamera();
	}

	static function clipText(str:String, maxLen:Int):String
	{
		if (str == null) return '';
		var clean = str.replace('\r', '').replace('\n', ' ').trim();
		return (clean.length <= maxLen) ? clean : clean.substr(0, maxLen - 3).trim() + '...';
	}

	static function formatSize(bytes:Float):String
	{
		if (bytes <= 0) return '0 KB';
		if (bytes >= 1073741824) return Std.string(Math.round(bytes / 1073741824 * 100) / 100) + ' GB';
		if (bytes >= 1048576) return Std.string(Math.round(bytes / 1048576 * 10) / 10) + ' MB';
		return Std.string(Math.max(1, Math.round(bytes / 1024))) + ' KB';
	}
}
