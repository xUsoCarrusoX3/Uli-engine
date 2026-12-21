package states.editors;

import backend.Mods;
import backend.Paths;
import backend.ClientPrefs;
import backend.Language;
import backend.WidescreenUtil;
import backend.optimizer.ModAssetScanner;
import backend.optimizer.ModAssetScanner.ModScanReport;
import backend.optimizer.ModOptimizerEngine;
import backend.optimizer.ModOptimizerEngine.OptimizeMode;
import backend.optimizer.ModOptimizerEngine.OptimizeProgress;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixSwitch;
import backend.ui.PsychUIInputText;
import flixel.FlxBasic;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineUiKit;
import online.OnlineUiKit.OnlineTransferBar;
import openfl.display.BitmapData;
import states.FreeplayState;
import sys.FileSystem;
import sys.thread.Mutex;
import sys.thread.Thread;

using StringTools;

private enum abstract OptScreen(Int)
{
	var PICK_MOD = 0;
	var SCANNING = 1;
	var DASHBOARD = 2;
	var RUNNING = 3;
	var SUMMARY = 4;
}

private enum abstract ModSortMode(Int)
{
	var SIZE_DESC = 0;
	var SIZE_ASC = 1;
	var NAME_ASC = 2;
	var RECENT_DESC = 3;
}

private typedef ModListItem = {
	var folder:String;
	var rootPath:String;
	var ecosystem:String;
	var bytes:Float;
	var mtime:Float;
	var iconPath:String;
	var optMode:String; // null | 'normal' | 'extreme'
	var optVersion:String; // e.g. '1.0'
	var optOutdated:Bool;
}

private typedef ModRowEntry = {
	var baseY:Float;
	var members:Array<{obj:FlxSprite, relY:Float}>;
	var iconSpr:FlxSprite;
	var iconPath:String;
	var iconLoaded:Bool;
}

class ModOptimizerState extends MusicBeatState
{
	static var curSortMode:ModSortMode = SIZE_DESC;
	static var _cachedFolderStats:Map<String, {eco:String, bytes:Float, mtime:Float, stamp:Float}> = new Map();
	static inline final STATS_CACHE_TTL_SEC:Float = 90.0;

	var camUI:FlxCamera;
	var useMiuix:Bool = false;
	var curScreen:OptScreen = PICK_MOD;

	var _statsMutex:Mutex = new Mutex();
	var _statsGen:Int = 0;
	var _statsLoading:Bool = false;
	var _statsDirty:Bool = false;
	var _statsRefreshCooldown:Float = 0;

	var allModItems:Array<ModListItem> = [];
	var modItems:Array<ModListItem> = [];
	var _modIconCache:Map<String, BitmapData> = new Map();
	var _searchQuery:String = '';
	var selectedIdx:Int = 0;
	var selectedModFolders:Map<String, Bool> = new Map();
	var scrollOffset:Float = 0;
	var maxScroll:Float = 0;

	var currentReport:ModScanReport = null;
	var batchReports:Array<ModScanReport> = [];
	var batchRunIndex:Int = 0;
	var batchStartStamp:Float = 0;
	var batchAccum:OptimizeProgress = null;
	var batchModsCompleted:Int = 0;
	var selectedMode:OptimizeMode = NORMAL_SAFE;
	var keepBackup:Bool = true;
	var engine:ModOptimizerEngine = new ModOptimizerEngine();
	var _needsFullCacheFlush:Bool = false;

	// async scan state
	var _scanMutex:Mutex = new Mutex();
	var _scanStatus:String = '';
	var _scanDone:Bool = false;
	var _scanResult:ModScanReport = null;
	var _scanBatchResults:Array<ModScanReport> = null;

	// UI containers rebuilt per screen
	var contentGroup:FlxSpriteGroup;
	var pickModListGroup:FlxSpriteGroup;
	var listRows:Array<ModRowEntry> = [];
	var listContainerY:Float = 172;
	var listVisibleH:Float = 520;
	var listRowH:Float = 76;

	// deferred UI rebuild guards (never destroy/clear active FlxGroups mid-super.update)
	var _inGroupUpdate:Bool = false;
	var _pendingScreen:Null<OptScreen> = null;
	var _pendingRebuildPickList:Bool = false;

	// search UI on PICK_MOD
	var modSearchBg:FlxSprite;
	var modSearchInput:PsychUIInputText;
	var modSearchPlaceholder:FlxText;
	var modSearchClear:FlxText;

	// dynamic elements for scanning / running screens
	var statusTxt:FlxText;
	var fileTxt:FlxText;
	var pctTxt:FlxText;
	var progressBar:OnlineTransferBar;
	var scanPulseSpr:FlxSprite;
	var scanPulseBaseX:Float = 0;
	var scanPulseTrackW:Float = 0;
	var scanPulseT:Float = 0;
	var _listMaxX:Float = 860;

	// live telemetry value texts on RUNNING screen
	var liveTileVal1:Array<FlxText> = [];
	var liveTileVal2:Array<FlxText> = [];

	// dashboard controls
	var normalCardBtn:MiuixButton;
	var extremeCardBtn:MiuixButton;
	var normalCardBg:FlxSprite;
	var extremeCardBg:FlxSprite;
	var backupSwitch:MiuixSwitch;

	// touch swipe scrolling on mod list
	var swipeActive:Bool = false;
	var swipeMoved:Bool = false;
	var swipeStartY:Float = 0;
	var swipeLastY:Float = 0;

	override public function create()
	{
		super.create();
		useMiuix = ClientPrefs.data.miuixTheme;
		FlxG.mouse.visible = true;

		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Mod Optimizer', 'Selecting a Mod');
		#end

		camUI = initPsychCamera();
		camUI.bgColor = OnlineUiKit.BG_CANVAS;

		// PhantomArcade-style BF & GF repairing RAM backdrop
		var bgGroup = new flixel.group.FlxGroup();
		add(bgGroup);
		var baseGrad = OnlineUiKit.makeVGradient(0, 0, FlxG.width, FlxG.height, OnlineUiKit.BG_CANVAS, OnlineUiKit.BG_CANVAS, camUI);
		add(baseGrad);

		var optBgKey = '__base__::images/optimizer_bg.png';
		var attachOptBg = function(g:flixel.graphics.FlxGraphic, animate:Bool):Void
		{
			if (!exists || !alive || !Paths.isGraphicValid(g)) return;
			var bg = new FlxSprite().loadGraphic(g);
			bg.active = false;
			bg.antialiasing = true;
			bg.scrollFactor.set();
			bg.cameras = [camUI];
			backend.WidescreenUtil.fitCoverBackground(bg);
			bgGroup.add(bg);
			if (animate)
			{
				bg.alpha = 0;
				flixel.tweens.FlxTween.tween(bg, {alpha: 1.0}, 0.22, {ease: flixel.tweens.FlxEase.quadOut});
				flixel.tweens.FlxTween.tween(baseGrad, {alpha: 0.16}, 0.22, {ease: flixel.tweens.FlxEase.quadOut});
			}
			else
			{
				baseGrad.alpha = 0.16;
			}
		};

		var cachedOptBg = Paths.currentTrackedAssets.get(optBgKey);
		if (Paths.isGraphicValid(cachedOptBg))
		{
			attachOptBg(cachedOptBg, false);
		}
		else
		{
			var loadOptBgAsset = function():Void
			{
				var aid = openfl.utils.Assets.exists('assets/shared/images/optimizer_bg.jpg', IMAGE)
					? 'assets/shared/images/optimizer_bg.jpg'
					: (openfl.utils.Assets.exists('assets/shared/images/optimizer_bg.png', IMAGE) ? 'assets/shared/images/optimizer_bg.png' : null);
				if (aid != null)
				{
					openfl.utils.Assets.loadBitmapData(aid, false).onComplete(function(bmp)
					{
						online.OnlineManager.runOnMain(function()
						{
							if (!exists || !alive || bmp == null) return;
							var g = Paths.cacheBitmap('images/optimizer_bg.png', null, bmp, true, optBgKey);
							if (Paths.isGraphicValid(g)) attachOptBg(g, true);
						});
					});
				}
				else
				{
					var prevB = Paths.bypassMods;
					Paths.bypassMods = true;
					var g = Paths.image('optimizer_bg');
					Paths.bypassMods = prevB;
					if (Paths.isGraphicValid(g)) attachOptBg(g, true);
				}
			};
			#if sys
			var diskOptBg:String = null;
			for (cand in [
				'assets/shared/images/optimizer_bg.jpg',
				'assets/shared/images/optimizer_bg.png',
				Paths.getSharedPath('images/optimizer_bg.jpg'),
				Paths.getSharedPath('images/optimizer_bg.png')
			])
			{
				if (cand != null && cand.length > 0 && FileSystem.exists(cand))
				{
					diskOptBg = cand;
					break;
				}
			}
			if (diskOptBg != null)
			{
				Thread.create(function()
				{
					var img:lime.graphics.Image = null;
					try { img = lime.graphics.Image.fromFile(diskOptBg); } catch (_:Dynamic) { img = null; }
					online.OnlineManager.runOnMain(function()
					{
						if (!exists || !alive) return;
						if (img != null)
						{
							var bmp = BitmapData.fromImage(img);
							if (bmp != null)
							{
								var g = Paths.cacheBitmap('images/optimizer_bg.png', null, bmp, true, optBgKey);
								if (Paths.isGraphicValid(g)) attachOptBg(g, true);
							}
						}
						else
						{
							loadOptBgAsset();
						}
					});
				});
			}
			else
			{
				loadOptBgAsset();
			}
			#else
			loadOptBgAsset();
			#end
		}

		contentGroup = new FlxSpriteGroup();
		contentGroup.scrollFactor.set();
		contentGroup.cameras = [camUI];
		add(contentGroup);

		loadModList();
		showScreen(PICK_MOD);
	}

	function loadModList(invalidateCache:Bool = false)
	{
		if (invalidateCache) _cachedFolderStats.clear();
		allModItems = [];
		var toScan:Array<{folder:String, root:String}> = [];
		var nowT:Float = haxe.Timer.stamp();
		#if MODS_ALLOWED
		for (folder in Mods.getModDirectories())
		{
			var root = Paths.mods(folder).replace('\\', '/');
			if (!FileSystem.exists(root) || !FileSystem.isDirectory(root)) continue;
			var iconPath:String = null;
			for (cand in ['pack.png', '_polymod_icon.png', 'icon.png', 'data/config/icon.png'])
			{
				if (FileSystem.exists('$root/$cand')) { iconPath = '$root/$cand'; break; }
			}
			var marker = ModOptimizerEngine.readModMarker(root);
			var cached = _cachedFolderStats.get(folder);
			var fresh:Bool = (cached != null && (nowT - cached.stamp) < STATS_CACHE_TTL_SEC);
			allModItems.push({
				folder: folder,
				rootPath: root,
				ecosystem: fresh ? cached.eco : 'Mod',
				bytes: fresh ? cached.bytes : -1,
				mtime: fresh ? cached.mtime : 0,
				iconPath: iconPath,
				optMode: marker != null ? marker.mode : null,
				optVersion: marker != null ? marker.optVersion : null,
				optOutdated: ModOptimizerEngine.isMarkerOutdated(marker)
			});
			if (!fresh)
				toScan.push({folder: folder, root: root});
		}
		#end
		applyFilterAndSort();
		selectedIdx = 0;
		scrollOffset = 0;

		var myGen:Int = ++_statsGen;
		_statsMutex.acquire();
		_statsLoading = (toScan.length > 0);
		_statsDirty = false;
		_statsMutex.release();

		if (toScan.length > 0)
		{
			var qMutex = new Mutex();
			var nextIdx = 0;
			var workersDone = 0;
			var workerCount:Int = Std.int(Math.min(#if mobile 2 #else 4 #end, toScan.length));
			for (_ in 0...workerCount)
			{
				Thread.create(function()
				{
					while (myGen == _statsGen)
					{
						qMutex.acquire();
						var idx = nextIdx++;
						qMutex.release();
						if (idx >= toScan.length) break;

						var item = toScan[idx];
						var eco = 'Psych';
						var bytes:Float = 0;
						var mtime:Float = 0;
						try
						{
							eco = cast ModAssetScanner.detectEcosystem(item.root);
							var st = ModAssetScanner.quickFolderStats(item.root);
							bytes = st.bytes;
							mtime = st.latestMtime;
						}
						catch (_:Dynamic) {}

						_statsMutex.acquire();
						if (myGen == _statsGen)
						{
							_cachedFolderStats.set(item.folder, {eco: eco, bytes: bytes, mtime: mtime, stamp: haxe.Timer.stamp()});
							for (mi in allModItems)
							{
								if (mi.folder == item.folder)
								{
									mi.ecosystem = eco;
									mi.bytes = bytes;
									mi.mtime = mtime;
									break;
								}
							}
							_statsDirty = true;
						}
						_statsMutex.release();
					}
					qMutex.acquire();
					workersDone++;
					var allDone = (workersDone >= workerCount);
					qMutex.release();
					if (allDone)
					{
						_statsMutex.acquire();
						if (myGen == _statsGen)
						{
							_statsLoading = false;
							_statsDirty = true;
						}
						_statsMutex.release();
					}
				});
			}
		}
	}

	function applyFilterAndSort()
	{
		var q:String = _searchQuery != null ? _searchQuery.trim().toLowerCase() : '';
		if (q.length == 0)
		{
			modItems = allModItems.copy();
		}
		else
		{
			modItems = [];
			for (it in allModItems)
			{
				if (it.folder.toLowerCase().contains(q) || it.ecosystem.toLowerCase().contains(q))
					modItems.push(it);
			}
		}

		modItems.sort(function(a:ModListItem, b:ModListItem):Int {
			return switch (curSortMode)
			{
				case SIZE_DESC:
					if (b.bytes != a.bytes) (b.bytes > a.bytes ? 1 : -1)
					else Reflect.compare(a.folder.toLowerCase(), b.folder.toLowerCase());
				case SIZE_ASC:
					if (a.bytes != b.bytes) (a.bytes > b.bytes ? 1 : -1)
					else Reflect.compare(a.folder.toLowerCase(), b.folder.toLowerCase());
				case NAME_ASC:
					Reflect.compare(a.folder.toLowerCase(), b.folder.toLowerCase());
				case RECENT_DESC:
					if (b.mtime != a.mtime) (b.mtime > a.mtime ? 1 : -1)
					else Reflect.compare(a.folder.toLowerCase(), b.folder.toLowerCase());
			}
		});
	}

	static function fmtMB(bytes:Float):String
	{
		if (bytes < 1024 * 1024)
			return '${Math.round(bytes / 102.4) / 10.0} KB';
		if (bytes >= 1024.0 * 1024.0 * 1024.0)
			return '${Math.round((bytes / (1024.0 * 1024.0 * 1024.0)) * 100.0) / 100.0} GB';
		return '${Math.round((bytes / (1024 * 1024)) * 100.0) / 100.0} MB';
	}

	static function fmtDate(ms:Float):String
	{
		if (ms <= 0) return 'Unknown';
		try
		{
			var d = Date.fromTime(ms);
			var y = Std.string(d.getFullYear());
			var mo:String = Std.string(d.getMonth() + 1).lpad('0', 2);
			var da:String = Std.string(d.getDate()).lpad('0', 2);
			return '$y-$mo-$da';
		}
		catch (_:Dynamic) return 'Unknown';
	}

	static function ecoAccentColor(eco:String):Int
	{
		var low:String = eco != null ? eco.toLowerCase() : '';
		if (low.contains('v-slice') || low.contains('vslice') || low.contains('polymod')) return 0xFFC084FC;
		if (low.contains('codename') || low.contains('cne')) return 0xFFF97316;
		return 0xFF38BDF8;
	}

	function getCachedIcon(path:String):BitmapData
	{
		if (path == null || path.length == 0) return null;
		if (_modIconCache.exists(path)) return _modIconCache.get(path);
		var bmp:BitmapData = null;
		try
		{
			if (FileSystem.exists(path)) bmp = BitmapData.fromFile(path);
		}
		catch (_:Dynamic) { bmp = null; }
		_modIconCache.set(path, bmp);
		return bmp;
	}

	static function destroyBasicSafely(b:FlxBasic)
	{
		if (b == null) return;
		if (Std.isOfType(b, FlxSpriteGroup))
		{
			var sg:FlxSpriteGroup = cast b;
			while (sg.members != null && sg.members.length > 0)
			{
				var ch:FlxSprite = sg.members[0];
				sg.remove(ch, true);
				destroyBasicSafely(ch);
			}
		}
		b.destroy();
	}

	function clearContent()
	{
		if (modSearchInput != null && PsychUIInputText.focusOn == modSearchInput)
			PsychUIInputText.focusOn = null;
		listRows = [];
		pickModListGroup = null;
		scrollOffset = 0;
		_lastScrollApplied = 0;
		modSearchBg = null;
		modSearchInput = null;
		modSearchPlaceholder = null;
		modSearchClear = null;
		statusTxt = null;
		fileTxt = null;
		pctTxt = null;
		progressBar = null;
		scanPulseSpr = null;
		liveTileVal1 = [];
		liveTileVal2 = [];
		normalCardBtn = null;
		extremeCardBtn = null;
		normalCardBg = null;
		extremeCardBg = null;
		backupSwitch = null;
		while (contentGroup != null && contentGroup.members != null && contentGroup.members.length > 0)
		{
			var m = contentGroup.members[0];
			contentGroup.remove(m, true);
			destroyBasicSafely(m);
		}
	}

	static var UI_SURFACE(get, never):Int;
	static inline function get_UI_SURFACE():Int return OnlineUiKit.BG_PANEL;
	static var UI_CARD_BG(get, never):Int;
	static inline function get_UI_CARD_BG():Int return OnlineUiKit.BG_INSET;
	static var UI_BORDER(get, never):Int;
	static inline function get_UI_BORDER():Int return OnlineUiKit.BORDER_SUBTLE;
	static var UI_BORDER_SOFT(get, never):Int;
	static inline function get_UI_BORDER_SOFT():Int return OnlineUiKit.BORDER_SUBTLE;

	function addHeader(title:String, subtitle:String, showBack:Bool = true, ?onBack:Void->Void)
	{
		var w:Int = FlxG.width;
		var wrapW = Std.int(Math.min(w - 44, 1140));
		var ox:Float = Math.floor((w - wrapW) * 0.5);
		var oy:Float = 14;
		var headerH = 68;

		contentGroup.add(OnlineUiKit.makeGlassPanel(ox, oy, wrapW, headerH, UI_SURFACE, 16, UI_BORDER, 1.0, false, camUI));

		var safeLeft:Float = ox + 16;
		var tx:Float = showBack ? (safeLeft + 98) : (safeLeft + 6);
		var textW:Float = ox + wrapW - tx - 20;
		contentGroup.add(MiuixUI.makeText(tx, oy + 11, textW, title, 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI));
		contentGroup.add(MiuixUI.makeText(tx, oy + 39, textW, subtitle, 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI));

		if (showBack)
		{
			var backCb:Void->Void = (onBack != null) ? onBack : function() {
				MusicBeatState.switchState(new MasterEditorMenu());
			};
			var backBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(safeLeft, oy + 15, 84, 38, 'Back', backCb, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 13, camUI), 10);
			contentGroup.add(backBtn);
		}
	}

	function showScreen(screen:OptScreen)
	{
		if (_inGroupUpdate)
		{
			_pendingScreen = screen;
			_pendingRebuildPickList = false;
			return;
		}
		curScreen = screen;
		clearContent();

		switch (screen)
		{
			case PICK_MOD: buildPickModScreen();
			case SCANNING: buildScanningScreen();
			case DASHBOARD: buildDashboardScreen();
			case RUNNING: buildRunningScreen();
			case SUMMARY: buildSummaryScreen();
		}
	}

	function getSelectedBatchItems():Array<ModListItem>
	{
		var out:Array<ModListItem> = [];
		for (item in allModItems)
		{
			if (selectedModFolders.get(item.folder) == true)
				out.push(item);
		}
		return out;
	}

	function buildPickModScreen()
	{
		var totalBytes:Float = 0;
		var optCount = 0;
		var outdatedCount = 0;
		for (item in allModItems)
		{
			if (item.bytes > 0) totalBytes += item.bytes;
			if (item.optMode != null) optCount++;
			if (item.optOutdated) outdatedCount++;
		}
		var subHdr:String = _statsLoading
			? '${allModItems.length} mods  ·  Scanning sizes...  ·  $optCount optimized'
			: '${allModItems.length} mods  ·  ${fmtMB(totalBytes)}  ·  $optCount optimized' + (outdatedCount > 0 ? '  ·  $outdatedCount outdated' : '');
		addHeader('Mod Optimizer', subHdr, true, null);

		var w:Int = FlxG.width;
		var wrapW = Std.int(Math.min(w - 44, 1140));
		var ox:Float = Math.floor((w - wrapW) * 0.5);

		if (allModItems.length == 0)
		{
			contentGroup.add(OnlineUiKit.makeGlassPanel(ox, 140, wrapW, 200, UI_SURFACE, 18, UI_BORDER, 1.0, false, camUI));
			contentGroup.add(MiuixUI.makeText(ox, 204, wrapW, 'No mods found in mods/ folder.', 21, OnlineUiKit.TXT_PRIMARY, true, CENTER, camUI));
			contentGroup.add(MiuixUI.makeText(ox, 238, wrapW, 'Install a mod first, then return here to optimize images, atlases and audio.', 13, OnlineUiKit.TXT_SECONDARY, false, CENTER, camUI));
			return;
		}

		var gap = 16;
		var rightW = 320;
		var leftW:Int = wrapW - rightW - gap;
		_listMaxX = ox + leftW;

		var barY:Float = 94;
		var barH = 52;
		contentGroup.add(OnlineUiKit.makeGlassPanel(ox, barY, leftW, barH, UI_SURFACE, 14, UI_BORDER, 1.0, false, camUI));

		var sX:Float = ox + 12;
		var sW = Std.int(Math.min(310, leftW - 340));
		if (sW < 180) sW = 180;
		modSearchBg = OnlineUiKit.makeGlassPanel(sX, barY + 9, sW, 36, OnlineUiKit.BG_INSET, 12, OnlineUiKit.BORDER_STRONG, 1.0, false, camUI);
		contentGroup.add(modSearchBg);

		var sIcon = new FlxSprite(sX + 10, barY + 18).loadGraphic(FreeplayState.makeSearchIconBitmap(18, OnlineUiKit.TXT_SECONDARY));
		sIcon.scrollFactor.set();
		sIcon.cameras = [camUI];
		contentGroup.add(sIcon);

		modSearchInput = new PsychUIInputText(sX + 34, barY + 17, sW - 62, _searchQuery, 15);
		modSearchInput.scrollFactor.set();
		modSearchInput.cameras = [camUI];
		modSearchInput.bg.visible = false;
		modSearchInput.behindText.visible = false;
		modSearchInput.textObj.font = Paths.font('vcr.ttf');
		modSearchInput.textObj.color = OnlineUiKit.TXT_PRIMARY;
		modSearchInput.caret.color = OnlineUiKit.ACCENT_BLUE_TXT;
		modSearchInput.onChange = function(_, newTxt:String) {
			_searchQuery = newTxt;
			scrollOffset = 0;
			_lastScrollApplied = 0;
			applyFilterAndSort();
			rebuildPickModList();
		};
		contentGroup.add(modSearchInput);

		modSearchPlaceholder = MiuixUI.makeText(sX + 34, barY + 17, sW - 62, 'Search mods...', 14, OnlineUiKit.TXT_MUTED, false, LEFT, camUI);
		modSearchPlaceholder.visible = (_searchQuery.length == 0);
		contentGroup.add(modSearchPlaceholder);

		modSearchClear = MiuixUI.makeText(sX + sW - 28, barY + 16, 22, 'X', 14, OnlineUiKit.TXT_PRIMARY, true, CENTER, camUI);
		modSearchClear.visible = (_searchQuery.length > 0);
		contentGroup.add(modSearchClear);

		var sortDefs:Array<{mode:ModSortMode, label:String, w:Int}> = [
			{mode: SIZE_DESC, label: 'Heaviest', w: 80},
			{mode: SIZE_ASC, label: 'Lightest', w: 74},
			{mode: NAME_ASC, label: 'A-Z', w: 50},
			{mode: RECENT_DESC, label: 'Recent', w: 70}
		];
		var btnGap:Float = 6;
		var totalBtnsW:Float = 0;
		for (sd in sortDefs) totalBtnsW += sd.w;
		totalBtnsW += btnGap * (sortDefs.length - 1);

		var curBtnX:Float = ox + leftW - 12 - totalBtnsW;
		for (sd in sortDefs)
		{
			var isActive = (curSortMode == sd.mode);
			var targetMode:ModSortMode = sd.mode;
			var btnBg:Int = isActive ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.BG_CARD;
			var btnHover:Int = isActive ? OnlineUiKit.ACCENT_BLUE_HOVER : OnlineUiKit.BG_CARD_HOVER;
			var txtC:Int = isActive ? 0xFFFFFFFF : OnlineUiKit.TXT_SECONDARY;
			contentGroup.add(new MiuixButton(curBtnX, barY + 11, sd.w, 32, sd.label, function() {
				if (curSortMode == targetMode) return;
				curSortMode = targetMode;
				applyFilterAndSort();
				showScreen(PICK_MOD);
			}, btnBg, btnHover, txtC, 10, 11, camUI));
			curBtnX += sd.w + btnGap;
		}

		var rx:Float = ox + leftW + gap;
		var healthH = 166;
		contentGroup.add(OnlineUiKit.makeGlassPanel(rx, barY, rightW, healthH, UI_SURFACE, 16, UI_BORDER, 1.0, false, camUI));
		contentGroup.add(MiuixUI.makeText(rx + 18, barY + 14, rightW - 36, 'Mods Storage', 12, OnlineUiKit.TXT_SECONDARY, true, LEFT, camUI));
		contentGroup.add(MiuixUI.makeText(rx + 18, barY + 34, rightW - 36, _statsLoading ? (fmtMB(totalBytes) + '...') : fmtMB(totalBytes), 28, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI));
		var optFrac:Float = allModItems.length > 0 ? (optCount / allModItems.length) : 0;
		var optPct = Math.round(optFrac * 100);
		contentGroup.add(MiuixUI.makeText(rx + 18, barY + 72, rightW - 36, '$optCount of ${allModItems.length} optimized ($optPct%)', 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI));
		var healthBar = new OnlineTransferBar(rx + 18, barY + 96, rightW - 36, 10, optFrac >= 0.8 ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.ACCENT_BLUE, camUI);
		healthBar.setImmediate(optFrac);
		contentGroup.add(healthBar);
		var unoptCount:Int = allModItems.length - optCount + outdatedCount;
		var tipStr = (unoptCount > 0)
			? '$unoptCount ${unoptCount == 1 ? "mod is" : "mods are"} not optimized yet.'
			: 'All mods are already up to date.';
		contentGroup.add(MiuixUI.makeText(rx + 18, barY + 118, rightW - 36, tipStr, 12, unoptCount > 0 ? OnlineUiKit.TXT_MUTED : OnlineUiKit.ACCENT_GREEN_TXT, false, LEFT, camUI));

		// quick multi-Select card
		var qY:Float = barY + healthH + 14;
		var qH = 158;
		contentGroup.add(OnlineUiKit.makeGlassPanel(rx, qY, rightW, qH, UI_SURFACE, 16, UI_BORDER, 1.0, false, camUI));
		contentGroup.add(MiuixUI.makeText(rx + 18, qY + 14, rightW - 36, 'Batch Select', 12, OnlineUiKit.TXT_SECONDARY, true, LEFT, camUI));
		contentGroup.add(new MiuixButton(rx + 16, qY + 38, rightW - 32, 38, 'Select Unoptimized ($unoptCount)', function() {
			selectedModFolders.clear();
			for (it in modItems) if (it.optMode == null || it.optOutdated) selectedModFolders.set(it.folder, true);
			var savedScroll = scrollOffset;
			rebuildPickModList();
			scrollOffset = savedScroll;
			applyListScroll();
		}, 0xFF1A3A2A, 0xFF23523B, OnlineUiKit.ACCENT_GREEN_TXT, 10, 12, camUI));
		var halfW = Std.int((rightW - 40) / 2);
		contentGroup.add(new MiuixButton(rx + 16, qY + 86, halfW, 34, 'Select All', function() {
			for (it in modItems) selectedModFolders.set(it.folder, true);
			var savedScroll = scrollOffset;
			rebuildPickModList();
			scrollOffset = savedScroll;
			applyListScroll();
		}, 0xFF212636, 0xFF2D344A, OnlineUiKit.TXT_PRIMARY, 10, 12, camUI));
		contentGroup.add(new MiuixButton(rx + 24 + halfW, qY + 86, halfW, 34, 'Clear', function() {
			selectedModFolders.clear();
			var savedScroll = scrollOffset;
			rebuildPickModList();
			scrollOffset = savedScroll;
			applyListScroll();
		}, 0xFF331B20, 0xFF4B242B, OnlineUiKit.ACCENT_RED_TXT, 10, 12, camUI));
		contentGroup.add(MiuixUI.makeText(rx + 18, qY + 130, rightW - 36, 'Open any mod or check multiple.', 11, OnlineUiKit.TXT_MUTED, false, LEFT, camUI));

		pickModListGroup = new FlxSpriteGroup();
		pickModListGroup.scrollFactor.set();
		pickModListGroup.cameras = [camUI];
		contentGroup.add(pickModListGroup);

		rebuildPickModList();
	}

	function rebuildPickModList()
	{
		if (_inGroupUpdate)
		{
			_pendingRebuildPickList = true;
			return;
		}
		if (pickModListGroup == null || pickModListGroup.members == null) return;
		listRows = [];
		while (pickModListGroup.members.length > 0)
		{
			var m = pickModListGroup.members[0];
			pickModListGroup.remove(m, true);
			destroyBasicSafely(m);
		}

		var w:Int = FlxG.width;
		var wrapW = Std.int(Math.min(w - 44, 1140));
		var ox:Float = Math.floor((w - wrapW) * 0.5);
		var gap = 16;
		var rightW = 320;
		var leftW:Int = wrapW - rightW - gap;
		var rx:Float = ox + leftW + gap;

		var batchItems = getSelectedBatchItems();
		listContainerY = 158;
		listRowH = 72;
		listVisibleH = FlxG.height - listContainerY - 14;
		maxScroll = Math.max(0, modItems.length * listRowH - listVisibleH);

		if (modItems.length == 0)
		{
			pickModListGroup.add(OnlineUiKit.makeGlassPanel(ox, listContainerY + 18, leftW, 120, UI_SURFACE, 16, UI_BORDER, 1.0, false, camUI));
			pickModListGroup.add(MiuixUI.makeText(ox, listContainerY + 64, leftW, 'No mods match "$_searchQuery".', 15, OnlineUiKit.TXT_SECONDARY, true, CENTER, camUI));
		}

		for (i => item in modItems)
		{
			var ry:Float = listContainerY + i * listRowH;
			var rowMembers:Array<{obj:FlxSprite, relY:Float}> = [];
			var isChecked = (selectedModFolders.get(item.folder) == true);

			var rowBg:FlxSprite = OnlineUiKit.makeGlassPanel(
				ox, ry, leftW, 64,
				isChecked ? 0xEE18263A : UI_CARD_BG,
				14,
				isChecked ? OnlineUiKit.ACCENT_BLUE : UI_BORDER_SOFT,
				isChecked ? 1.5 : 1.0,
				false, camUI
			);
			pickModListGroup.add(rowBg);
			rowMembers.push({obj: rowBg, relY: 0});

			// multi-select checkbox
			var capturedFolder:String = item.folder;
			var chkBtn = new MiuixButton(ox + 16, ry + 16, 32, 32, isChecked ? 'X' : '', function() {
				if (swipeMoved) return;
				if (selectedModFolders.get(capturedFolder) == true)
					selectedModFolders.remove(capturedFolder);
				else
					selectedModFolders.set(capturedFolder, true);
				var savedScroll = scrollOffset;
				rebuildPickModList();
				scrollOffset = savedScroll;
				applyListScroll();
			}, isChecked ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.BG_INSET, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 9, 15, camUI);
			pickModListGroup.add(chkBtn);
			rowMembers.push({obj: chkBtn, relY: 16});

			// mod icon (lazy-decoded only when row scrolls into view -> instant 70+ mod list)
			var textOffsetX:Float = ox + 58;
			var rowIconSpr:FlxSprite = null;
			if (item.iconPath != null && item.iconPath.length > 0)
			{
				var ic = new FlxSprite(ox + 56, ry + 9);
				if (_modIconCache.exists(item.iconPath) && _modIconCache.get(item.iconPath) != null)
				{
					ic.loadGraphic(_modIconCache.get(item.iconPath));
					ic.setGraphicSize(46, 46);
					ic.updateHitbox();
					rowIconSpr = null; // already loaded
				}
				else
				{
					ic.makeGraphic(46, 46, OnlineUiKit.BG_INSET);
					rowIconSpr = ic;
				}
				ic.antialiasing = ClientPrefs.data.antialiasing;
				ic.scrollFactor.set();
				ic.cameras = [camUI];
				pickModListGroup.add(ic);
				rowMembers.push({obj: ic, relY: 9});
				textOffsetX = ox + 112;
			}

			var scanBtnX:Float = ox + leftW - 118;
			var hasBadge = (item.optMode == 'normal' || item.optMode == 'extreme');
			var badgeW:Int = hasBadge ? 132 : 98;
			var badgeX:Float = scanBtnX - badgeW - 10;
			var textMaxW = Math.max(120, badgeX - textOffsetX - 10);

			var nameTxt = MiuixUI.makeText(textOffsetX, ry + 10, textMaxW, item.folder, 16, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
			var datePart = (item.mtime > 0) ? '  •  ${fmtDate(item.mtime)}' : '';
			var sizePart:String = (item.bytes >= 0) ? fmtMB(item.bytes) : 'Calculating...';
			var subTxt = MiuixUI.makeText(textOffsetX, ry + 36, textMaxW, '$sizePart  •  ${item.ecosystem}$datePart', 11, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI);
			pickModListGroup.add(nameTxt);
			pickModListGroup.add(subTxt);
			rowMembers.push({obj: nameTxt, relY: 10});
			rowMembers.push({obj: subTxt, relY: 36});

			var badgeFill:Int;
			var badgeBorder:Int;
			var badgeTxtCol:Int;
			var badgeLabel:String;

			if (hasBadge)
			{
				var isUltra = (item.optMode == 'extreme');
				var isOutdated:Bool = item.optOutdated;
				var verStr:String = (item.optVersion != null && item.optVersion.length > 0) ? item.optVersion : ModOptimizerEngine.CURRENT_OPT_VERSION;
				badgeFill = isOutdated ? OnlineUiKit.ACCENT_AMBER_BG : (isUltra ? OnlineUiKit.ACCENT_VIOLET_BG : OnlineUiKit.ACCENT_GREEN_BG);
				badgeBorder = isOutdated ? OnlineUiKit.ACCENT_AMBER : (isUltra ? OnlineUiKit.ACCENT_VIOLET : OnlineUiKit.ACCENT_GREEN);
				badgeTxtCol = isOutdated ? OnlineUiKit.ACCENT_AMBER_TXT : (isUltra ? OnlineUiKit.ACCENT_VIOLET_TXT : OnlineUiKit.ACCENT_GREEN_TXT);
				badgeLabel = isOutdated
					? ('UPDATE ' + ModOptimizerEngine.CURRENT_OPT_VERSION)
					: (isUltra
						? (Language.getPhrase('opt_badge_ultra', 'ULTRA') + ' ' + verStr)
						: (Language.getPhrase('opt_badge_optimized', 'OPT') + ' ' + verStr));
			}
			else
			{
				badgeFill = OnlineUiKit.BG_INSET;
				badgeBorder = OnlineUiKit.BORDER_STRONG;
				badgeTxtCol = OnlineUiKit.TXT_SECONDARY;
				badgeLabel = 'RAW MOD';
			}

			var pill = OnlineUiKit.makePill(badgeX, ry + 18, badgeW, 28, badgeLabel, badgeFill, badgeBorder, badgeTxtCol, 10, camUI);
			pickModListGroup.add(pill.bg);
			pickModListGroup.add(pill.txt);
			rowMembers.push({obj: pill.bg, relY: 18});
			rowMembers.push({obj: pill.txt, relY: 25});

			var capturedIdx:Int = i;
			var mb = new MiuixButton(scanBtnX, ry + 13, 102, 38, 'Open', function() {
				if (!swipeMoved) startScan(capturedIdx);
			}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 10, 12, camUI);
			pickModListGroup.add(mb);
			rowMembers.push({obj: mb, relY: 13});

			listRows.push({baseY: ry, members: rowMembers, iconSpr: rowIconSpr, iconPath: item.iconPath, iconLoaded: (rowIconSpr == null)});
		}

		var ctaY:Float = 446;
		var ctaH = Std.int(Math.max(176, FlxG.height - ctaY - 18));
		var hasSel = (batchItems.length > 0);
		var batchBytes:Float = 0;
		for (bi in batchItems) if (bi.bytes > 0) batchBytes += bi.bytes;

		pickModListGroup.add(OnlineUiKit.makeGlassPanel(
			rx, ctaY, rightW, ctaH,
			hasSel ? 0xEE13201B : UI_SURFACE,
			16,
			hasSel ? OnlineUiKit.ACCENT_GREEN : UI_BORDER,
			hasSel ? 1.5 : 1.0,
			false, camUI
		));
		pickModListGroup.add(MiuixUI.makeText(rx + 18, ctaY + 16, rightW - 36, hasSel ? 'Selected' : 'Batch Queue', 12, hasSel ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.TXT_MUTED, true, LEFT, camUI));
		if (hasSel)
		{
			pickModListGroup.add(MiuixUI.makeText(rx + 18, ctaY + 38, rightW - 36, '${batchItems.length} ${batchItems.length == 1 ? "Mod" : "Mods"}', 22, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI));
			pickModListGroup.add(MiuixUI.makeText(rx + 18, ctaY + 70, rightW - 36, 'Total size: ${fmtMB(batchBytes)}', 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI));
			var goBtn = new MiuixButton(rx + 16, ctaY + ctaH - 60, rightW - 32, 44, 'Optimize (${batchItems.length})', function() {
				startBatchScan(batchItems);
			}, 0xFF22A958, 0xFF2DC469, 0xFFFFFFFF, 11, 14, camUI);
			pickModListGroup.add(goBtn);
		}
		else
		{
			pickModListGroup.add(MiuixUI.makeText(rx + 18, ctaY + 40, rightW - 36, 'Nothing selected', 19, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI));
			pickModListGroup.add(MiuixUI.makeText(rx + 18, ctaY + 70, rightW - 36, 'Check mods on the left to run a batch, or click Open on one mod.', 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI));
		}

		applyListScroll();
	}

	function startBatchScan(items:Array<ModListItem>)
	{
		if (items == null || items.length == 0) return;
		if (items.length == 1)
		{
			var idx:Int = modItems.indexOf(items[0]);
			if (idx >= 0) { startScan(idx); return; }
		}

		var targets:Array<ModListItem> = items.copy();
		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Mod Optimizer', 'Batch Scanning ${targets.length} Mods');
		#end

		_scanMutex.acquire();
		_scanDone = false;
		_scanResult = null;
		_scanBatchResults = null;
		_scanStatus = 'Scanning 1/${targets.length}: ${targets[0].folder}...';
		_scanMutex.release();

		showScreen(SCANNING);

		Thread.create(function() {
			var reports:Array<ModScanReport> = [];
			for (i => it in targets)
			{
				var rep:ModScanReport = ModAssetScanner.scanMod(it.folder, it.rootPath, function(msg:String) {
					_scanMutex.acquire();
					_scanStatus = '[${i + 1}/${targets.length}] ${it.folder}: $msg';
					_scanMutex.release();
				});
				if (rep != null) reports.push(rep);
			}

			var combined:ModScanReport = buildCombinedBatchReport(reports);
			_scanMutex.acquire();
			_scanBatchResults = reports;
			_scanResult = combined;
			_scanDone = true;
			_scanMutex.release();
		});
	}

	static function buildCombinedBatchReport(reports:Array<ModScanReport>):ModScanReport
	{
		var pngs:Array<backend.optimizer.ModAssetScanner.PngAssetEntry> = [];
		var auds:Array<backend.optimizer.ModAssetScanner.AudioAssetEntry> = [];
		var totalBytes:Float = 0;
		var totalFiles = 0;
		var videoCount = 0;
		var videoBytes:Float = 0;
		var otherCount = 0;
		var otherBytes:Float = 0;
		var imageTotalBytes:Float = 0;
		var audioTotalBytes:Float = 0;
		var charLinkedCount = 0;
		var estNormal:Float = 0;
		var estExtreme:Float = 0;

		for (r in reports)
		{
			if (r == null) continue;
			totalBytes += r.totalBytes;
			totalFiles += r.totalFiles;
			for (p in r.pngEntries) pngs.push(p);
			for (a in r.audioEntries) auds.push(a);
			videoCount += r.videoCount;
			videoBytes += r.videoBytes;
			otherCount += r.otherCount;
			otherBytes += r.otherBytes;
			imageTotalBytes += r.imageTotalBytes;
			audioTotalBytes += r.audioTotalBytes;
			charLinkedCount += r.charLinkedCount;
			estNormal += r.estNormalSavedBytes;
			estExtreme += r.estExtremeSavedBytes;
		}

		return {
			modFolder: 'Batch (${reports.length} Mods)',
			modRoot: '',
			ecosystem: (reports.length > 0 && reports[0] != null) ? reports[0].ecosystem : cast 'Batch',
			totalBytes: totalBytes,
			totalFiles: totalFiles,
			pngEntries: pngs,
			audioEntries: auds,
			videoCount: videoCount,
			videoBytes: videoBytes,
			otherCount: otherCount,
			otherBytes: otherBytes,
			imageTotalBytes: imageTotalBytes,
			audioTotalBytes: audioTotalBytes,
			charLinkedCount: charLinkedCount,
			estNormalSavedBytes: estNormal,
			estExtremeSavedBytes: estExtreme
		};
	}

	function startScan(idx:Int)
	{
		if (idx < 0 || idx >= modItems.length) return;
		selectedIdx = idx;
		var item = modItems[idx];

		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Mod Optimizer', 'Scanning: ${item.folder}');
		#end

		_scanMutex.acquire();
		_scanDone = false;
		_scanResult = null;
		_scanBatchResults = null;
		_scanStatus = 'Starting deep scan of ${item.folder}...';
		_scanMutex.release();

		showScreen(SCANNING);

		Thread.create(function() {
			var rep:ModScanReport = ModAssetScanner.scanMod(item.folder, item.rootPath, function(msg:String) {
				_scanMutex.acquire();
				_scanStatus = msg;
				_scanMutex.release();
			});
			_scanMutex.acquire();
			_scanBatchResults = (rep != null) ? [rep] : [];
			_scanResult = rep;
			_scanDone = true;
			_scanMutex.release();
		});
	}

	function buildScanningScreen()
	{
		var item = (selectedIdx >= 0 && selectedIdx < modItems.length) ? modItems[selectedIdx] : null;
		addHeader('Scanning Mod', item != null ? item.folder : 'Selected mods', false);

		var w:Int = FlxG.width;
		var cardW = Std.int(Math.min(w - 80, 640));
		var cardX:Float = Math.floor((w - cardW) * 0.5);
		contentGroup.add(OnlineUiKit.makeGlassPanel(cardX, 210, cardW, 196, UI_SURFACE, 18, UI_BORDER, 1.0, false, camUI));
		contentGroup.add(MiuixUI.makeText(cardX, 246, cardW, 'Scanning images, characters and audio...', 19, OnlineUiKit.TXT_PRIMARY, true, CENTER, camUI));

		// smooth animated scan bar
		var trackW:Int = cardW - 110;
		var trackX:Float = cardX + 55;
		var trackY:Float = 300;
		contentGroup.add(OnlineUiKit.makeGlassPanel(trackX, trackY, trackW, 10, OnlineUiKit.BG_INSET, 5, UI_BORDER_SOFT, 1.0, false, camUI));
		scanPulseBaseX = trackX;
		scanPulseTrackW = trackW;
		scanPulseT = 0;
		scanPulseSpr = OnlineUiKit.makeGlassPanel(trackX, trackY, 136, 10, OnlineUiKit.ACCENT_BLUE, 5, 0, 0, false, camUI);
		contentGroup.add(scanPulseSpr);

		statusTxt = MiuixUI.makeText(cardX + 30, 332, cardW - 60, 'Listing files...', 13, OnlineUiKit.TXT_SECONDARY, false, CENTER, camUI);
		contentGroup.add(statusTxt);
	}

	function buildDashboardScreen()
	{
		var r = currentReport;
		if (r == null) { showScreen(PICK_MOD); return; }

		addHeader('${r.modFolder}', '${fmtMB(r.totalBytes)}  ·  ${r.totalFiles} files', true, function() showScreen(PICK_MOD));

		var w:Int = FlxG.width;
		var wrapW = Std.int(Math.min(w - 44, 1140));
		var wrapX:Float = Math.floor((w - wrapW) * 0.5);

		var stripY:Float = 96;
		var stripGap = 14;
		var segW = Std.int((wrapW - stripGap * 2) / 3);
		var summaryItems = [
			{lbl: 'Images', val: '${r.pngEntries.length} (${fmtMB(r.imageTotalBytes)})', col: OnlineUiKit.ACCENT_BLUE_TXT},
			{lbl: 'Characters', val: '${r.charLinkedCount} sheets', col: OnlineUiKit.ACCENT_GREEN_TXT},
			{lbl: 'Audio', val: '${r.audioEntries.length} tracks (${fmtMB(r.audioTotalBytes)})', col: OnlineUiKit.ACCENT_VIOLET_TXT}
		];
		for (i => si in summaryItems)
		{
			var sx:Float = wrapX + i * (segW + stripGap);
			contentGroup.add(OnlineUiKit.makeGlassPanel(sx, stripY, segW, 56, UI_SURFACE, 14, UI_BORDER_SOFT, 1.0, false, camUI));
			contentGroup.add(MiuixUI.makeText(sx + 16, stripY + 9, segW - 32, si.lbl, 11, OnlineUiKit.TXT_MUTED, false, LEFT, camUI));
			contentGroup.add(MiuixUI.makeText(sx + 16, stripY + 27, segW - 32, si.val, 14, si.col, true, LEFT, camUI));
		}

		// two compact, smooth mode cards (Balanced vs aggressive)
		var modeY:Float = 168;
		var modeGap:Float = 18;
		var modeW = Std.int((wrapW - modeGap) / 2);
		var modeH = 282;

		var normPct:Int = r.totalBytes > 0 ? Math.round((r.estNormalSavedBytes / r.totalBytes) * 100) : 0;
		var extPct:Int = r.totalBytes > 0 ? Math.round((r.estExtremeSavedBytes / r.totalBytes) * 100) : 0;

		// left card: balanced (Recommended)
		var normSel = (selectedMode == NORMAL_SAFE);
		normalCardBg = OnlineUiKit.makeGlassPanel(
			wrapX, modeY, modeW, modeH,
			normSel ? OnlineUiKit.ACCENT_GREEN_BG : UI_SURFACE,
			16,
			normSel ? OnlineUiKit.ACCENT_GREEN : UI_BORDER,
			normSel ? 1.8 : 1.0,
			false, camUI
		);
		contentGroup.add(normalCardBg);
		contentGroup.add(MiuixUI.makeText(wrapX + 22, modeY + 18, modeW - 44, 'Balanced (Recommended)', 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI));
		contentGroup.add(MiuixUI.makeText(wrapX + 22, modeY + 46, modeW - 44, 'Keeps visuals sharp while reducing file size.', 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI));
		contentGroup.add(MiuixUI.makeText(wrapX + 22, modeY + 76, modeW - 44,
			'-  No visible quality loss on sprites and stages\n' +
			'-  Trims wasted empty space inside spritesheets\n' +
			'-  Compresses images and audio cleanly\n' +
			'-  Videos will not be touched',
			13, OnlineUiKit.TXT_PRIMARY, false, LEFT, camUI));

		contentGroup.add(OnlineUiKit.makeDivider(wrapX + 22, modeY + 174, modeW - 44, UI_BORDER_SOFT, camUI));
		contentGroup.add(MiuixUI.makeText(wrapX + 22, modeY + 188, 160, 'Est. savings', 12, OnlineUiKit.TXT_MUTED, false, LEFT, camUI));
		contentGroup.add(MiuixUI.makeText(wrapX + 160, modeY + 186, modeW - 182, '~${fmtMB(r.estNormalSavedBytes)} (-$normPct%)', 14, OnlineUiKit.ACCENT_GREEN_TXT, true, RIGHT, camUI));

		normalCardBtn = new MiuixButton(
			wrapX + 22, modeY + 224, modeW - 44, 40,
			normSel ? 'Selected' : 'Choose Balanced',
			function() { selectedMode = NORMAL_SAFE; showScreen(DASHBOARD); },
			normSel ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.BTN_SECONDARY,
			normSel ? OnlineUiKit.ACCENT_GREEN_HOVER : OnlineUiKit.BTN_SECONDARY_HOVER,
			normSel ? 0xFFFFFFFF : OnlineUiKit.BTN_SECONDARY_TXT, 10, 13, camUI
		);
		contentGroup.add(normalCardBtn);

		// right card: aggressive (Low end)
		var extX:Float = wrapX + modeW + modeGap;
		var extSel = (selectedMode == EXTREME_SPACE);
		extremeCardBg = OnlineUiKit.makeGlassPanel(
			extX, modeY, modeW, modeH,
			extSel ? OnlineUiKit.ACCENT_VIOLET_BG : UI_SURFACE,
			16,
			extSel ? OnlineUiKit.ACCENT_VIOLET : UI_BORDER,
			extSel ? 1.8 : 1.0,
			false, camUI
		);
		contentGroup.add(extremeCardBg);
		contentGroup.add(MiuixUI.makeText(extX + 22, modeY + 18, modeW - 44, 'Aggressive (Low end)', 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI));
		contentGroup.add(MiuixUI.makeText(extX + 22, modeY + 46, modeW - 44, 'Downscales massive spritesheets for weaker devices.', 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI));
		contentGroup.add(MiuixUI.makeText(extX + 22, modeY + 76, modeW - 44,
			'-  Resizes oversized 4K–8K spritesheets cleanly\n' +
			'-  Keeps character sizes and animations aligned\n' +
			'-  Notes, arrows, pixel art and icons stay untouched\n' +
			'-  Videos will not be touched',
			13, OnlineUiKit.TXT_PRIMARY, false, LEFT, camUI));

		contentGroup.add(OnlineUiKit.makeDivider(extX + 22, modeY + 174, modeW - 44, UI_BORDER_SOFT, camUI));
		contentGroup.add(MiuixUI.makeText(extX + 22, modeY + 188, 160, 'Est. savings', 12, OnlineUiKit.TXT_MUTED, false, LEFT, camUI));
		contentGroup.add(MiuixUI.makeText(extX + 160, modeY + 186, modeW - 182, '~${fmtMB(r.estExtremeSavedBytes)} (-$extPct%)', 14, OnlineUiKit.ACCENT_VIOLET_TXT, true, RIGHT, camUI));

		extremeCardBtn = new MiuixButton(
			extX + 22, modeY + 224, modeW - 44, 40,
			extSel ? 'Selected' : 'Choose Aggressive',
			function() { selectedMode = EXTREME_SPACE; showScreen(DASHBOARD); },
			extSel ? OnlineUiKit.ACCENT_VIOLET : OnlineUiKit.BTN_SECONDARY,
			extSel ? 0xFFA855F7 : OnlineUiKit.BTN_SECONDARY_HOVER,
			extSel ? 0xFFFFFFFF : OnlineUiKit.BTN_SECONDARY_TXT, 10, 13, camUI
		);
		contentGroup.add(extremeCardBtn);

		var botY:Float = modeY + modeH + 16;
		var botH = 70;
		contentGroup.add(OnlineUiKit.makeGlassPanel(wrapX, botY, wrapW, botH, UI_SURFACE, 16, UI_BORDER, 1.0, false, camUI));

		var backupLabel = 'Save a backup copy of originals';
		var measureTxt = new FlxText(0, 0, 0, backupLabel, 13);
		measureTxt.setFormat(Paths.resolveUiFontForText(backupLabel, '_sans'), 13, OnlineUiKit.TXT_PRIMARY, LEFT);
		measureTxt.drawFrame(true);
		var labelW:Float = (measureTxt.frameWidth > 20 && measureTxt.frameWidth < 400) ? measureTxt.frameWidth : 196;
		measureTxt.destroy();
		var tightW:Float = Math.ceil(labelW) + 60;
		backupSwitch = OnlineUiKit.themeSwitch(new MiuixSwitch(wrapX + 22, botY + 21, tightW, backupLabel, keepBackup, function(v:Bool) keepBackup = v, 13, camUI), OnlineUiKit.ACCENT_GREEN);
		contentGroup.add(backupSwitch);

		var startBtnW = 254;
		var startLabel = (selectedMode == EXTREME_SPACE) ? 'Optimize (Aggressive)' : 'Optimize (Balanced)';
		var startCol:Int = (selectedMode == EXTREME_SPACE) ? 0xFF9333EA : OnlineUiKit.ACCENT_BLUE;
		var startHover:Int = (selectedMode == EXTREME_SPACE) ? 0xFFA855F7 : OnlineUiKit.ACCENT_BLUE_HOVER;
		contentGroup.add(new MiuixButton(
			wrapX + wrapW - startBtnW - 18, botY + 13, startBtnW, 44, startLabel, function() {
				#if DISCORD_ALLOWED
				DiscordClient.changePresence('Mod Optimizer', 'Optimizing: ${r.modFolder}');
				#end
				startBatchOptimization();
			}, startCol, startHover, 0xFFFFFFFF, 11, 14, camUI
		));
	}

	function startBatchOptimization()
	{
		if (batchReports == null || batchReports.length == 0)
		{
			if (currentReport != null) batchReports = [currentReport];
			else return;
		}
		batchRunIndex = 0;
		batchModsCompleted = 0;
		batchStartStamp = haxe.Timer.stamp();
		batchAccum = {
			phase: '',
			currentFile: '',
			completed: 0,
			total: currentReport != null ? (currentReport.pngEntries.length + currentReport.audioEntries.length) : 0,
			bytesBefore: 0,
			bytesAfter: 0,
			imagesOptimized: 0,
			atlasesRepacked: 0,
			vramSavedBytes: 0,
			charsRescaled: 0,
			audioOptimized: 0,
			skipped: 0,
			errors: 0,
			backedUpFiles: 0,
			backupDir: keepBackup ? mobile.StorageUtil.getModsBackupDirectory() : '',
			finished: false,
			cancelled: false,
			elapsedSec: 0
		};
		engine.startAsync(batchReports[0], selectedMode, keepBackup);
		showScreen(RUNNING);
	}

	function buildRunningScreen()
	{
		var r = currentReport;
		addHeader('Optimizing: ${r != null ? r.modFolder : ""}', 'Safe file swap active — your mod stays intact if cancelled.', false);

		var w:Int = FlxG.width;
		var cardW = Std.int(Math.min(w - 44, 980));
		var cardX:Float = Math.floor((w - cardW) * 0.5);
		contentGroup.add(OnlineUiKit.makeGlassPanel(cardX, 106, cardW, 476, UI_SURFACE, 18, UI_BORDER, 1.0, false, camUI));

		statusTxt = MiuixUI.makeText(cardX + 28, 132, cardW - 150, 'Starting optimization...', 19, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
		contentGroup.add(statusTxt);

		pctTxt = MiuixUI.makeText(cardX + cardW - 126, 128, 98, '0%', 26, OnlineUiKit.ACCENT_CYAN, true, RIGHT, camUI);
		contentGroup.add(pctTxt);

		fileTxt = MiuixUI.makeText(cardX + 28, 164, cardW - 56, 'Starting...', 13, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI);
		contentGroup.add(fileTxt);

		var barW:Int = cardW - 56;
		var barX:Float = cardX + 28;
		progressBar = new OnlineTransferBar(barX, 198, barW, 14, selectedMode == EXTREME_SPACE ? OnlineUiKit.ACCENT_VIOLET : OnlineUiKit.ACCENT_BLUE, camUI);
		contentGroup.add(progressBar);

		// 4 clean telemetry cards (2x2 grid)
		var tileGap:Float = 14;
		var tileW = Std.int((barW - tileGap) / 2);
		var tileH = 96;
		var tileY0:Float = 236;
		var liveDefs = [
			{title: 'Progress', col: 0xFF7DD3FC},
			{title: 'Disk Saved', col: 0xFF4ADE80},
			{title: 'Spritesheets', col: 0xFFD8B4FE},
			{title: 'Processed', col: 0xFFFCD34D}
		];
		liveTileVal1 = [];
		liveTileVal2 = [];
		for (idx in 0...4)
		{
			var colI:Int = idx % 2;
			var rowI = Std.int(idx / 2);
			var tx:Float = barX + colI * (tileW + tileGap);
			var ty:Float = tileY0 + rowI * (tileH + 14);
			contentGroup.add(OnlineUiKit.makeGlassPanel(tx, ty, tileW, tileH, UI_CARD_BG, 14, UI_BORDER_SOFT, 1.0, false, camUI));
			contentGroup.add(MiuixUI.makeText(tx + 18, ty + 12, tileW - 36, liveDefs[idx].title, 11, OnlineUiKit.TXT_MUTED, false, LEFT, camUI));
			var v1 = MiuixUI.makeText(tx + 18, ty + 32, tileW - 36, '--', 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, camUI);
			var v2 = MiuixUI.makeText(tx + 18, ty + 64, tileW - 36, '--', 12, liveDefs[idx].col, false, LEFT, camUI);
			contentGroup.add(v1);
			contentGroup.add(v2);
			liveTileVal1.push(v1);
			liveTileVal2.push(v2);
		}

		contentGroup.add(new MiuixButton(cardX + (cardW - 200) * 0.5, 514, 200, 42, 'Cancel Safely', function() {
			engine.requestCancel();
			if (statusTxt != null) statusTxt.text = 'Cancelling after active files finish...';
		}, 0xFF3A1A20, 0xFF56232C, OnlineUiKit.ACCENT_RED_TXT, 10, 13, camUI));
	}

	function buildSummaryScreen()
	{
		var p:OptimizeProgress = (batchAccum != null && batchReports.length > 1) ? batchAccum : engine.getProgress();
		var r = currentReport;
		var savedBytes = Math.max(0, p.bytesBefore - p.bytesAfter);
		var pct:Float = (p.bytesBefore > 0) ? (savedBytes / p.bytesBefore) * 100.0 : 0.0;

		var subHdr:String = (batchReports.length > 1)
			? '${batchModsCompleted}/${batchReports.length} mods processed'
			: (r != null ? r.modFolder : '');
		addHeader(p.cancelled ? 'Optimization Cancelled' : 'Optimization Complete', subHdr, false);

		var w:Int = FlxG.width;
		var cardW = Std.int(Math.min(w - 44, 980));
		var cardX:Float = Math.floor((w - cardW) * 0.5);

		// 3 clean summary stat cards
		var heroGap:Float = 14;
		var heroW = Std.int((cardW - heroGap * 2) / 3);
		var heroY:Float = 104;
		var heroTiles = [
			{title: 'Disk Saved', val: fmtMB(savedBytes), sub: '-${Math.round(pct * 10) / 10.0}% (${fmtMB(p.bytesBefore)} -> ${fmtMB(p.bytesAfter)})', col: 0xFF4ADE80},
			{title: 'Spritesheets', val: '${p.atlasesRepacked} repacked', sub: '${p.charsRescaled} characters rescaled', col: 0xFF7DD3FC},
			{title: 'Total Time', val: '${Math.round(p.elapsedSec * 10) / 10.0}s', sub: '${p.imagesOptimized} imgs  ·  ${p.audioOptimized} audio', col: 0xFFD8B4FE}
		];
		for (i => ht in heroTiles)
		{
			var hx:Float = cardX + i * (heroW + heroGap);
			contentGroup.add(OnlineUiKit.makeGlassPanel(hx, heroY, heroW, 110, UI_SURFACE, 16, UI_BORDER, 1.0, false, camUI));
			contentGroup.add(MiuixUI.makeText(hx + 18, heroY + 13, heroW - 36, ht.title, 11, OnlineUiKit.TXT_MUTED, false, LEFT, camUI));
			contentGroup.add(MiuixUI.makeText(hx + 18, heroY + 34, heroW - 36, ht.val, 25, ht.col, true, LEFT, camUI));
			contentGroup.add(MiuixUI.makeText(hx + 18, heroY + 74, heroW - 36, ht.sub, 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, camUI));
		}

		// detailed breakdown card
		var detY:Float = 232;
		contentGroup.add(OnlineUiKit.makeGlassPanel(cardX, detY, cardW, 240, UI_SURFACE, 16, UI_BORDER, 1.0, false, camUI));
		var backupLine:String = (p.backupDir != null && p.backupDir.length > 0)
			? '\n• Backup Originals:  ${p.backupDir}  (${p.backedUpFiles} files backed up)'
			: '\n• Backup Originals:  Disabled';
		var detailStr =
			'• Mode:  ${selectedMode == EXTREME_SPACE ? "Aggressive (Low end)" : "Balanced (Recommended)"}\n' +
			'• Images Optimized:  ${p.imagesOptimized}   ·   Atlases Repacked:  ${p.atlasesRepacked}   ·   Rescaled:  ${p.charsRescaled}\n' +
			'• Audio Optimized:  ${p.audioOptimized}   ·   Skipped:  ${p.skipped}   ·   Errors:  ${p.errors}\n' +
			'• Size Change:  ${fmtMB(p.bytesBefore)}  ->  ${fmtMB(p.bytesAfter)}' +
			backupLine;
		contentGroup.add(MiuixUI.makeText(cardX + 26, detY + 20, cardW - 52, 'Details', 13, OnlineUiKit.TXT_SECONDARY, true, LEFT, camUI));
		contentGroup.add(OnlineUiKit.makeDivider(cardX + 26, detY + 44, cardW - 52, UI_BORDER_SOFT, camUI));
		contentGroup.add(MiuixUI.makeText(cardX + 26, detY + 58, cardW - 52, detailStr, 13, OnlineUiKit.TXT_PRIMARY, false, LEFT, camUI));

		// bottom actions
		contentGroup.add(new MiuixButton(cardX + 120, 496, 290, 44, 'Optimize Another Mod', function() {
			selectedModFolders.clear();
			loadModList(true);
			showScreen(PICK_MOD);
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 11, 14, camUI));

		contentGroup.add(new MiuixButton(cardX + cardW - 410, 496, 290, 44, 'Back to Editors Menu', function() {
			MusicBeatState.switchState(new MasterEditorMenu());
		}, 0xFF212636, 0xFF2D344A, OnlineUiKit.TXT_PRIMARY, 11, 14, camUI));
	}

	function applyListScroll()
	{
		scrollOffset = FlxMath.bound(scrollOffset, 0, maxScroll);
		var bottomLimit:Float = listContainerY + listVisibleH - 4;
		for (row in listRows)
		{
			var ry:Float = row.baseY - scrollOffset;
			var vis = (ry >= listContainerY - 8 && (ry + 58) <= bottomLimit);
			if (vis && !row.iconLoaded && row.iconSpr != null && row.iconPath != null)
			{
				row.iconLoaded = true;
				var bmp = getCachedIcon(row.iconPath);
				if (bmp != null)
				{
					row.iconSpr.loadGraphic(bmp);
					row.iconSpr.setGraphicSize(46, 46);
					row.iconSpr.updateHitbox();
				}
			}
			for (entry in row.members)
			{
				if (entry.obj != null)
				{
					entry.obj.y = ry + entry.relY;
					entry.obj.visible = vis;
					entry.obj.active = vis;
				}
			}
		}
	}

	var _lastScrollApplied:Float = 0;
	function syncListScrollDelta()
	{
		scrollOffset = FlxMath.bound(scrollOffset, 0, maxScroll);
		if (Math.abs(scrollOffset - _lastScrollApplied) < 0.01) return;
		_lastScrollApplied = scrollOffset;
		applyListScroll();
	}

	override public function update(elapsed:Float)
	{
		_inGroupUpdate = true;
		super.update(elapsed);
		_inGroupUpdate = false;

		if (_pendingScreen != null)
		{
			var nextScreen:OptScreen = _pendingScreen;
			_pendingScreen = null;
			_pendingRebuildPickList = false;
			showScreen(nextScreen);
			return;
		}
		if (_pendingRebuildPickList)
		{
			_pendingRebuildPickList = false;
			rebuildPickModList();
		}

		if (curScreen == PICK_MOD)
		{
			if (_statsRefreshCooldown > 0) _statsRefreshCooldown -= elapsed;
			var shouldRefreshStats = false;
			_statsMutex.acquire();
			if (_statsDirty && (!_statsLoading || _statsRefreshCooldown <= 0))
			{
				_statsDirty = false;
				shouldRefreshStats = true;
			}
			_statsMutex.release();
			if (shouldRefreshStats)
			{
				_statsRefreshCooldown = 0.40;
				var savedScroll = scrollOffset;
				var wasFocused:Bool = (modSearchInput != null && PsychUIInputText.focusOn == modSearchInput);
				applyFilterAndSort();
				if (!wasFocused)
				{
					showScreen(PICK_MOD);
					scrollOffset = savedScroll;
					applyListScroll();
				}
				else
				{
					rebuildPickModList();
					scrollOffset = savedScroll;
					applyListScroll();
				}
				return;
			}

			var isSearching:Bool = (modSearchInput != null && PsychUIInputText.focusOn == modSearchInput);
			if (modSearchPlaceholder != null && modSearchInput != null)
			{
				modSearchPlaceholder.visible = (!isSearching && modSearchInput.text.length == 0);
				if (modSearchClear != null) modSearchClear.visible = (modSearchInput.text.length > 0);
			}

			if (FlxG.mouse.justPressed)
			{
				if (modSearchClear != null && modSearchClear.visible && FlxG.mouse.overlaps(modSearchClear, camUI))
				{
					_searchQuery = '';
					if (modSearchInput != null)
					{
						modSearchInput.text = '';
						modSearchInput.caretIndex = 0;
					}
					scrollOffset = 0;
					_lastScrollApplied = 0;
					applyFilterAndSort();
					rebuildPickModList();
					return;
				}
				else if (modSearchBg != null && FlxG.mouse.overlaps(modSearchBg, camUI))
				{
					var wasFocused = (PsychUIInputText.focusOn == modSearchInput);
					PsychUIInputText.focusOn = modSearchInput;
					if (!wasFocused && modSearchInput != null)
						modSearchInput.caretIndex = (modSearchInput.text != null ? modSearchInput.text.length : 0);
				}
				else if (isSearching)
				{
					PsychUIInputText.focusOn = null;
				}
			}

			if (isSearching)
			{
				if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.ESCAPE)
					PsychUIInputText.focusOn = null;
				return;
			}

			if (FlxG.mouse.wheel != 0 && maxScroll > 0)
			{
				scrollOffset -= FlxG.mouse.wheel * 54;
				syncListScrollDelta();
			}
			// touch / drag scroll on list area (left column only so right studio buttons stays sharp)
			if (FlxG.mouse.justPressed && FlxG.mouse.screenY >= listContainerY && FlxG.mouse.screenX <= _listMaxX)
			{
				swipeActive = true;
				swipeMoved = false;
				swipeStartY = swipeLastY = FlxG.mouse.screenY;
			}
			else if (swipeActive && FlxG.mouse.pressed)
			{
				var dy:Float = FlxG.mouse.screenY - swipeLastY;
				swipeLastY = FlxG.mouse.screenY;
				if (Math.abs(FlxG.mouse.screenY - swipeStartY) > 10) swipeMoved = true;
				if (swipeMoved && maxScroll > 0)
				{
					scrollOffset -= dy;
					syncListScrollDelta();
				}
			}
			else if (swipeActive && !FlxG.mouse.pressed)
			{
				swipeActive = false;
				swipeMoved = false;
			}

			if (controls.BACK)
				MusicBeatState.switchState(new MasterEditorMenu());
		}
		else if (curScreen == SCANNING)
		{
			if (scanPulseSpr != null && scanPulseTrackW > 140)
			{
				scanPulseT += elapsed * 2.2;
				var norm = 0.5 - 0.5 * Math.cos(scanPulseT * Math.PI);
				scanPulseSpr.x = scanPulseBaseX + norm * (scanPulseTrackW - 140);
			}

			_scanMutex.acquire();
			var done:Bool = _scanDone;
			var st:String = _scanStatus;
			var rep:ModScanReport = _scanResult;
			var breps:Array<ModScanReport> = _scanBatchResults;
			_scanMutex.release();

			if (statusTxt != null) statusTxt.text = st;
			if (done)
			{
				batchReports = (breps != null) ? breps : [];
				currentReport = rep;
				showScreen(DASHBOARD);
			}
		}
		else if (curScreen == DASHBOARD)
		{
			if (FlxG.mouse.justPressed)
			{
				if (normalCardBg != null && FlxG.mouse.overlaps(normalCardBg, camUI) && selectedMode != NORMAL_SAFE)
				{
					selectedMode = NORMAL_SAFE;
					showScreen(DASHBOARD);
					return;
				}
				else if (extremeCardBg != null && FlxG.mouse.overlaps(extremeCardBg, camUI) && selectedMode != EXTREME_SPACE)
				{
					selectedMode = EXTREME_SPACE;
					showScreen(DASHBOARD);
					return;
				}
			}
			if (controls.BACK)
				showScreen(PICK_MOD);
		}
		else if (curScreen == RUNNING)
		{
			var p:OptimizeProgress = engine.getProgress();
			var isMulti:Bool = (batchReports.length > 1 && batchAccum != null);
			var totFiles:Int = isMulti ? Std.int(Math.max(1, batchAccum.total)) : Std.int(Math.max(1, p.total));
			var doneFiles:Int = isMulti ? (batchAccum.completed + p.completed) : p.completed;
			var pct = Math.min(1.0, doneFiles / totFiles);
			var curModTag = (isMulti && batchRunIndex < batchReports.length)
				? '[${batchRunIndex + 1}/${batchReports.length}] ${batchReports[batchRunIndex].modFolder} — '
				: '';

			if (statusTxt != null) statusTxt.text = curModTag + p.phase;
			if (pctTxt != null) pctTxt.text = '${Math.round(pct * 100)}%';
			if (fileTxt != null) fileTxt.text = (p.currentFile != null && p.currentFile.length > 0) ? OnlineUiKit.shortenMiddle(p.currentFile, 64) : 'Working...';
			if (progressBar != null) progressBar.targetProgress = pct;

			var totalBefore:Float = isMulti ? (batchAccum.bytesBefore + p.bytesBefore) : p.bytesBefore;
			var totalAfter:Float = isMulti ? (batchAccum.bytesAfter + p.bytesAfter) : p.bytesAfter;
			var saved = Math.max(0, totalBefore - totalAfter);
			var vramSaved:Float = isMulti ? (batchAccum.vramSavedBytes + p.vramSavedBytes) : p.vramSavedBytes;
			var imgsDone:Int = isMulti ? (batchAccum.imagesOptimized + p.imagesOptimized) : p.imagesOptimized;
			var atlDone:Int = isMulti ? (batchAccum.atlasesRepacked + p.atlasesRepacked) : p.atlasesRepacked;
			var audDone:Int = isMulti ? (batchAccum.audioOptimized + p.audioOptimized) : p.audioOptimized;
			var skipDone:Int = isMulti ? (batchAccum.skipped + p.skipped) : p.skipped;
			var elapsedTotal = Math.max(0.1, haxe.Timer.stamp() - batchStartStamp);
			var rate = doneFiles / elapsedTotal;
			var remainFiles = Std.int(Math.max(0, totFiles - doneFiles));
			var etaSec:Int = (rate > 0.1 && remainFiles > 0) ? Math.ceil(remainFiles / rate) : 0;

			if (liveTileVal1.length >= 4)
			{
				liveTileVal1[0].text = '$doneFiles / $totFiles files';
				liveTileVal2[0].text = '${Math.round(rate * 10) / 10.0} files/s  •  ' + (etaSec > 0 ? 'ETA ~${etaSec}s' : 'Finishing...');

				var savedPct:Int = totalBefore > 0 ? Math.round((saved / totalBefore) * 100) : 0;
				liveTileVal1[1].text = '-${fmtMB(saved)} (-$savedPct%)';
				liveTileVal2[1].text = '${fmtMB(totalBefore)} -> ${fmtMB(totalAfter)}';

				liveTileVal1[2].text = '$atlDone repacked';
				liveTileVal2[2].text = 'Rescaled: ${isMulti ? (batchAccum.charsRescaled + p.charsRescaled) : p.charsRescaled}';

				liveTileVal1[3].text = '$imgsDone imgs  •  $audDone audio';
				liveTileVal2[3].text = 'Skipped: $skipDone  •  Elapsed: ${Math.round(elapsedTotal)}s';
			}

			if (p.finished)
			{
				Paths.freeGraphicsFromMemory();
				_needsFullCacheFlush = true;
				if (batchAccum != null)
				{
					batchAccum.completed += p.completed;
					batchAccum.bytesBefore += p.bytesBefore;
					batchAccum.bytesAfter += p.bytesAfter;
					batchAccum.imagesOptimized += p.imagesOptimized;
					batchAccum.atlasesRepacked += p.atlasesRepacked;
					batchAccum.vramSavedBytes += p.vramSavedBytes;
					batchAccum.charsRescaled += p.charsRescaled;
					batchAccum.audioOptimized += p.audioOptimized;
					batchAccum.skipped += p.skipped;
					batchAccum.errors += p.errors;
					batchAccum.backedUpFiles += p.backedUpFiles;
					batchAccum.elapsedSec = haxe.Timer.stamp() - batchStartStamp;
					batchAccum.cancelled = p.cancelled;
					if (!p.cancelled) batchModsCompleted++;
				}

				if (!p.cancelled && batchRunIndex + 1 < batchReports.length)
				{
					batchReports[batchRunIndex] = null;
					#if cpp
					cpp.vm.Gc.run(true);
					#end
					batchRunIndex++;
					engine.startAsync(batchReports[batchRunIndex], selectedMode, keepBackup);
				}
				else
				{
					if (batchAccum != null) batchAccum.finished = true;
					showScreen(SUMMARY);
				}
			}
		}
		else if (curScreen == SUMMARY)
		{
			if (controls.BACK)
				MusicBeatState.switchState(new MasterEditorMenu());
		}
	}

	override public function destroy()
	{
		_statsGen++;
		if (modSearchInput != null && PsychUIInputText.focusOn == modSearchInput)
			PsychUIInputText.focusOn = null;
		_modIconCache.clear();
		super.destroy();
		if (_needsFullCacheFlush)
		{
			_needsFullCacheFlush = false;
			Paths.clearStoredMemory();
			Paths.clearUnusedMemory();
		}
	}
}
