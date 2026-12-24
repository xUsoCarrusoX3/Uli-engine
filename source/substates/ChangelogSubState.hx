package substates;

import backend.ClientPrefs;
import backend.Controls;
import backend.Language;
import backend.Paths;
import backend.UpdateChecker;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextFormat;
import flixel.text.FlxText.FlxTextFormatMarkerPair;
import haxe.io.Bytes;
import online.OnlineUiKit;
import states.MainMenuState;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

class ChangelogSubState extends MusicBeatSubstate
{
	public static inline final REMOTE_HOST:String = 'raw.githubusercontent.com';
	public static inline final REMOTE_PATH:String = '/' + UpdateChecker.GITHUB_OWNER + '/' + UpdateChecker.GITHUB_REPO + '/main/CHANGELOG.md';
	public static inline final REMOTE_URL:String = 'https://' + REMOTE_HOST + REMOTE_PATH;

	// Fallback Markdown shown only when offline and no local cache exists yet
	static final FALLBACK_MD:String = [
		'## What\'s New',
		'- [NEW] Added more optimization settings',
		'- [FIX] CNE Online fixes',
		'- [NEW] Added an option to change server'
	].join('\n');

	static inline final PANEL_W:Int = 740;
	static inline final PANEL_H:Int = 524;
	static inline final CHANGELOG_REV:String = 'r6';

	static var _cachedRemoteMd:String = null;
	static var _lastFetchStamp:Float = -999;
	static var _fetching:Bool = false;
	#if sys
	static var _mutex:Mutex = new Mutex();
	static var _pendingMd:String = null;
	static var _pendingFailed:Bool = false;
	#end

	var overlayCam:FlxCamera;
	var contentCam:FlxCamera;
	var _contentGroup:FlxGroup;
	var onDismiss:Void->Void;
	var _viewX:Int = 0;
	var _viewY:Int = 0;
	var _viewW:Int = 0;
	var _viewH:Int = 0;
	var _scrollY:Float = 0;
	var _maxScrollY:Float = 0;
	var _scrollThumb:FlxSprite;
	var _statusTxt:FlxText;
	var _dragging:Bool = false;
	var _dragLastY:Float = 0;
	var _openAge:Float = 0;
	var _dismissed:Bool = false;
	var _renderedMd:String = '';

	public static function getCurrentKey():String
	{
		var cur:String = MainMenuState.ulisegasVersion != null ? MainMenuState.ulisegasVersion.trim() : '';
		if (cur.length == 0) return '';
		return cur + ':' + CHANGELOG_REV;
	}

	public static function shouldShowOnLaunch():Bool
	{
		var curKey:String = getCurrentKey();
		if (curKey.length == 0 || curKey.startsWith('v5.1.2:')) return false;
		var seen:String = (ClientPrefs.data != null && ClientPrefs.data.lastSeenChangelogVersion != null)
			? ClientPrefs.data.lastSeenChangelogVersion.trim()
			: '';
		return seen != curKey;
	}

	public static function markCurrentSeen()
	{
		if (ClientPrefs.data == null) return;
		ClientPrefs.data.lastSeenChangelogVersion = getCurrentKey();
		ClientPrefs.saveSettings();
	}

	static function getCacheFilePath():String
	{
		#if android
		try { return mobile.StorageUtil.getStorageDirectory() + 'changelog_cache.md'; } catch (_:Dynamic) {}
		#end
		return 'changelog_cache.md';
	}

	static function loadDiskCache():String
	{
		#if sys
		try
		{
			var p = getCacheFilePath();
			if (FileSystem.exists(p))
			{
				var s = File.getContent(p);
				if (s != null && s.trim().length > 0)
					return s;
			}
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	static function saveDiskCache(md:String)
	{
		#if sys
		if (md == null || md.trim().length == 0) return;
		try { File.saveContent(getCacheFilePath(), md); } catch (_:Dynamic) {}
		#end
	}

	public static function fetchRemoteAsync(force:Bool = false)
	{
		#if sys
		if (_fetching) return;
		var now = haxe.Timer.stamp();
		if (!force && _cachedRemoteMd != null && (now - _lastFetchStamp) < 120.0) return;
		_fetching = true;
		_lastFetchStamp = now;
		Thread.create(function()
		{
			var fetched:String = httpsGetText(REMOTE_HOST, REMOTE_PATH);
			_mutex.acquire();
			if (fetched != null && fetched.trim().length > 0)
			{
				_cachedRemoteMd = fetched;
				_pendingMd = fetched;
				_pendingFailed = false;
				saveDiskCache(fetched);
			}
			else
			{
				_pendingFailed = true;
			}
			_fetching = false;
			_mutex.release();
		});
		#end
	}

	#if sys
	static function httpsGetText(host:String, path:String):String
	{
		var sock:sys.ssl.Socket = null;
		try
		{
			sock = new sys.ssl.Socket();
			sock.verifyCert = false;
			sock.setHostname(host);
			sock.setTimeout(6.0);
			sock.connect(new sys.net.Host(host), 443);
			sock.handshake();

			var req = 'GET $path?t=${Std.int(Date.now().getTime() / 1000)} HTTP/1.0\r\n'
				+ 'Host: $host\r\n'
				+ 'User-Agent: UliEngine-Changelog/1.0\r\n'
				+ 'Accept: text/plain,text/markdown,*/*\r\n'
				+ 'Cache-Control: no-cache\r\n'
				+ 'Connection: close\r\n\r\n';
			var reqBytes = Bytes.ofString(req);
			sock.output.writeFullBytes(reqBytes, 0, reqBytes.length);
			sock.output.flush();

			var buf = new haxe.io.BytesBuffer();
			var chunk = Bytes.alloc(4096);
			try
			{
				while (true)
				{
					var n = sock.input.readBytes(chunk, 0, chunk.length);
					if (n <= 0) break;
					buf.addBytes(chunk, 0, n);
					if (buf.length > 131072) break;
				}
			}
			catch (_:Dynamic) {}
			try { sock.close(); } catch (_:Dynamic) {}

			var raw = buf.getBytes().toString();
			var sep = raw.indexOf('\r\n\r\n');
			if (sep < 0) return null;
			var header = raw.substr(0, sep);
			var firstLine = header.split('\r\n')[0];
			if (firstLine.indexOf(' 200') < 0) return null;
			var body = raw.substr(sep + 4).trim();
			return body.length > 0 ? body : null;
		}
		catch (_:Dynamic)
		{
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			return null;
		}
	}
	#end

	public function new(?onDismiss:Void->Void)
	{
		super();
		this.onDismiss = onDismiss;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		var wideCam = new backend.WidescreenUtil.WideHudCamera(0, 0, backend.WidescreenUtil.BASE_WIDTH, backend.WidescreenUtil.BASE_HEIGHT);
		wideCam.bgColor = 0x00000000;
		FlxG.cameras.add(wideCam, false);
		wideCam.ensureWideCentered();
		overlayCam = wideCam;
		cameras = [overlayCam];

		var dim = OnlineUiKit.makeModalBackdrop(OnlineUiKit.WINDOW_DIM, 1.0, overlayCam);
		add(dim);

		var px = Math.floor((backend.WidescreenUtil.BASE_WIDTH - PANEL_W) * 0.5);
		var py = Math.floor((backend.WidescreenUtil.BASE_HEIGHT - PANEL_H) * 0.5);

		// Miuix frosted dark SuperDialog
		add(OnlineUiKit.makeGlassPanel(px, py, PANEL_W, PANEL_H, 0xD8121622, 24, 0x4EFFFFFF, 1.15, false, overlayCam));

		var verStr:String = (MainMenuState.ulisegasVersion != null ? MainMenuState.ulisegasVersion.trim() : 'v5.4');
		var hdrLabel:String = Language.getPhrase('changelog_header', 'What\'s New in {1}', [verStr]);
		var headerTxt = MiuixUI.makeText(px + 26, py + 17, PANEL_W - 180, hdrLabel, 22, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam);
		add(headerTxt);

		var refreshBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(px + PANEL_W - 144, py + 14, 80, 34, trRefresh(), function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			if (_statusTxt != null) { _statusTxt.text = 'Updating from GitHub...'; _statusTxt.color = 0xFF7CB8FF; }
			fetchRemoteAsync(true);
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 11, overlayCam), 11);
		add(refreshBtn);

		var closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(px + PANEL_W - 56, py + 14, 34, 34, 'X', dismissNow,
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 13, overlayCam), 11);
		add(closeBtn);

		add(OnlineUiKit.makeDivider(px + 22, py + 60, PANEL_W - 44, OnlineUiKit.BORDER_SUBTLE, overlayCam));

		_viewX = px + 24;
		_viewY = py + 72;
		_viewW = PANEL_W - 60;
		_viewH = PANEL_H - 144;

		var insetBg = OnlineUiKit.makeGlassPanel(_viewX - 4, _viewY - 4, PANEL_W - 40, _viewH + 8, 0x1EFFFFFF, 16, 0x26FFFFFF, 1.0, false, overlayCam);
		add(insetBg);

		var camOffX = Math.floor(Math.max(0.0, (FlxG.width - backend.WidescreenUtil.BASE_WIDTH) * 0.5));
		contentCam = new FlxCamera(_viewX + camOffX, _viewY, _viewW, _viewH);
		contentCam.bgColor = 0x00000000;
		FlxG.cameras.add(contentCam, false);

		_contentGroup = new FlxGroup();
		add(_contentGroup);

		var trackX:Float = _viewX + _viewW + 4;
		var track = MiuixUI.makeRoundedSprite(trackX, _viewY, 6, _viewH, 0x24FFFFFF, 3, 0, 0, overlayCam);
		add(track);
		_scrollThumb = MiuixUI.makeRoundedSprite(trackX, _viewY, 6, _viewH, OnlineUiKit.BORDER_STRONG, 3, 0, 0, overlayCam);
		_scrollThumb.visible = false;
		add(_scrollThumb);

		var footY:Int = py + PANEL_H - 56;
		_statusTxt = MiuixUI.makeText(px + 28, footY + 11, PANEL_W - 200, 'Loading latest notes from GitHub...', 11, OnlineUiKit.TXT_MUTED, false, LEFT, overlayCam);
		add(_statusTxt);

		var okBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(px + PANEL_W - 156, footY, 132, 38, Language.getPhrase('changelog_ok', 'OK'), dismissNow,
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 14, 14, overlayCam), 14);
		add(okBtn);

		// render cached or fallback right away so modal opens instantaneously
		var initialMd:String = _cachedRemoteMd;
		if (initialMd == null) initialMd = loadDiskCache();
		if (initialMd != null && initialMd.trim().length > 0)
		{
			renderMarkdown(initialMd);
			if (_statusTxt != null) { _statusTxt.text = _cachedRemoteMd != null ? 'Live from GitHub' : 'Cached • Checking GitHub...'; }
		}
		else
		{
			renderMarkdown(FALLBACK_MD);
		}
		fetchRemoteAsync(false);
	}

	inline function trRefresh():String
		return Language.getPhrase('changelog_refresh', 'Refresh');

	function clearContentGroup()
	{
		if (_contentGroup == null) return;
		var members = _contentGroup.members.copy();
		_contentGroup.clear();
		for (m in members)
		{
			if (m != null) try { m.destroy(); } catch (_:Dynamic) {}
		}
	}

	function applyInlineFormatting(txt:FlxText, raw:String, baseColor:Int)
	{
		// Convert **bold** -> ⟪bold⟫ and `code` -> ⟦code⟧ for clean FlxText markup
		var s = raw;
		var hasBold = (s.indexOf('**') >= 0);
		var hasCode = (s.indexOf('`') >= 0);
		if (!hasBold && !hasCode)
		{
			txt.text = s;
			return;
		}
		var out = '';
		var i = 0;
		var boldOpen = false;
		var codeOpen = false;
		while (i < s.length)
		{
			if (s.substr(i, 2) == '**')
			{
				out += '**';
				boldOpen = !boldOpen;
				i += 2;
				continue;
			}
			var ch = s.charAt(i);
			if (ch == '`')
			{
				out += '`';
				codeOpen = !codeOpen;
				i++;
				continue;
			}
			out += ch;
			i++;
		}
		if (boldOpen) out += '**';
		if (codeOpen) out += '`';

		var pairs:Array<FlxTextFormatMarkerPair> = [
			new FlxTextFormatMarkerPair(new FlxTextFormat(0xFFFFFFFF, true), '**'),
			new FlxTextFormatMarkerPair(new FlxTextFormat(0xFF7DD3FC, false), '`')
		];
		txt.applyMarkup(out, pairs);
	}

	function renderMarkdown(md:String)
	{
		if (_contentGroup == null || contentCam == null) return;
		if (md == null) md = FALLBACK_MD;
		_renderedMd = md;
		clearContentGroup();

		var clean = md.replace('\r\n', '\n').replace('\r', '\n');
		var lines = clean.split('\n');
		var curY:Float = 12;
		var textW:Int = _viewW - 28;

		for (rawLine in lines)
		{
			var line = rawLine.trim();
			if (line.length == 0)
			{
				curY += 8;
				continue;
			}

			// Horizontal divider: --- or ***
			if (line == '---' || line == '***' || line == '___')
			{
				var sep = new FlxSprite(12, curY + 3).makeGraphic(textW, 1, 0x36FFFFFF);
				sep.scrollFactor.set(1, 1);
				sep.cameras = [contentCam];
				_contentGroup.add(sep);
				curY += 12;
				continue;
			}

			// Headings: # / ## / ###
			if (line.startsWith('### '))
			{
				var h3 = MiuixUI.makeText(12, curY + 2, textW, line.substr(4).trim(), 13, 0xFFE2E8F0, true, LEFT, contentCam);
				h3.scrollFactor.set(1, 1);
				h3.drawFrame(true);
				_contentGroup.add(h3);
				curY += h3.height + 6;
				continue;
			}
			if (line.startsWith('## '))
			{
				if (curY > 16) curY += 6;
				var h2 = MiuixUI.makeText(12, curY, textW, line.substr(3).trim(), 15, 0xFF7CB8FF, true, LEFT, contentCam);
				h2.scrollFactor.set(1, 1);
				h2.drawFrame(true);
				_contentGroup.add(h2);
				curY += h2.height + 6;
				continue;
			}
			if (line.startsWith('# '))
			{
				if (curY > 16) curY += 8;
				var h1 = MiuixUI.makeText(12, curY, textW, line.substr(2).trim(), 19, 0xFFF4F7FC, true, LEFT, contentCam);
				h1.scrollFactor.set(1, 1);
				h1.drawFrame(true);
				_contentGroup.add(h1);
				curY += h1.height + 4;
				var under = new FlxSprite(12, curY).makeGraphic(textW, 1, 0x3CFFFFFF);
				under.scrollFactor.set(1, 1);
				under.cameras = [contentCam];
				_contentGroup.add(under);
				curY += 10;
				continue;
			}

			// Quote / callout: > text
			if (line.startsWith('> '))
			{
				var qText = line.substr(2).trim();
				var qt = MiuixUI.makeText(26, curY + 2, textW - 18, '', 12, 0xFFB8C6DE, false, LEFT, contentCam);
				qt.scrollFactor.set(1, 1);
				applyInlineFormatting(qt, qText, 0xFFB8C6DE);
				qt.drawFrame(true);
				var qBar = MiuixUI.makeRoundedSprite(14, curY + 1, 4, Std.int(Math.max(14, qt.height + 2)), 0xFF3B82F6, 2, 0, 0, contentCam);
				qBar.scrollFactor.set(1, 1);
				_contentGroup.add(qBar);
				_contentGroup.add(qt);
				curY += qt.height + 10;
				continue;
			}

			// Bullet list item: - text or * text (supports [NEW], [FIX], [CHANGE]/[CHANGED], [REMOVED]/[DEL], [WARN] badges!)
			if (line.startsWith('- ') || line.startsWith('* '))
			{
				var itemTxt = line.substr(2).trim();
				var badgeLabel:String = null;
				var badgeBg:Int = 0;
				var badgeFg:Int = 0xFFFFFFFF;
				var upper = itemTxt.toUpperCase();
				if (upper.startsWith('[NEW]')) { badgeLabel = 'NEW'; badgeBg = 0x3822C55E; badgeFg = 0xFF86EFAC; itemTxt = itemTxt.substr(5).trim(); }
				else if (upper.startsWith('[ADD]') || upper.startsWith('[ADDED]'))
				{
					var cut = itemTxt.indexOf(']') + 1;
					badgeLabel = 'NEW'; badgeBg = 0x3822C55E; badgeFg = 0xFF86EFAC; itemTxt = itemTxt.substr(cut).trim();
				}
				else if (upper.startsWith('[FIX]') || upper.startsWith('[FIXED]'))
				{
					var cut = itemTxt.indexOf(']') + 1;
					badgeLabel = 'FIX'; badgeBg = 0x383B82F6; badgeFg = 0xFF93C5FD; itemTxt = itemTxt.substr(cut).trim();
				}
				else if (upper.startsWith('[CHANGE]') || upper.startsWith('[CHANGED]') || upper.startsWith('[UPD]') || upper.startsWith('[UPDATE]'))
				{
					var cut = itemTxt.indexOf(']') + 1;
					badgeLabel = 'UPD'; badgeBg = 0x38F59E0B; badgeFg = 0xFFFDE68A; itemTxt = itemTxt.substr(cut).trim();
				}
				else if (upper.startsWith('[REMOVED]') || upper.startsWith('[DEL]') || upper.startsWith('[REMOVE]'))
				{
					var cut = itemTxt.indexOf(']') + 1;
					badgeLabel = 'DEL'; badgeBg = 0x38EF4444; badgeFg = 0xFFFCA5A5; itemTxt = itemTxt.substr(cut).trim();
				}
				else if (upper.startsWith('[WARN]') || upper.startsWith('[NOTE]'))
				{
					var cut = itemTxt.indexOf(']') + 1;
					badgeLabel = 'NOTE'; badgeBg = 0x38A855F7; badgeFg = 0xFFD8B4FE; itemTxt = itemTxt.substr(cut).trim();
				}

				var tx:Float = 28;
				if (badgeLabel != null)
				{
					var bw = badgeLabel.length > 3 ? 48 : 42;
					var bp = MiuixUI.makeRoundedSprite(14, curY + 2, bw, 17, badgeBg, 6, 0, 0, contentCam);
					bp.scrollFactor.set(1, 1);
					_contentGroup.add(bp);
					var bl = MiuixUI.makeText(14, curY + 3, bw, badgeLabel, 9, badgeFg, true, CENTER, contentCam);
					bl.scrollFactor.set(1, 1);
					_contentGroup.add(bl);
					tx = 14 + bw + 8;
				}
				else
				{
					var dot = MiuixUI.makeRoundedSprite(16, curY + 7, 5, 5, 0xFF7CB8FF, 3, 0, 0, contentCam);
					dot.scrollFactor.set(1, 1);
					_contentGroup.add(dot);
				}

				var bt = MiuixUI.makeText(tx, curY, Math.max(80, textW - (tx - 12)), '', 13, 0xFFEDF2FA, false, LEFT, contentCam);
				bt.scrollFactor.set(1, 1);
				applyInlineFormatting(bt, itemTxt, 0xFFEDF2FA);
				bt.drawFrame(true);
				_contentGroup.add(bt);
				curY += Math.max(19, bt.height + 6);
				continue;
			}

			// Normal paragraph line
			var pt = MiuixUI.makeText(14, curY, textW, '', 12, 0xFFC6D2E6, false, LEFT, contentCam);
			pt.scrollFactor.set(1, 1);
			applyInlineFormatting(pt, line, 0xFFC6D2E6);
			pt.drawFrame(true);
			_contentGroup.add(pt);
			curY += pt.height + 6;
		}

		var totalH:Float = curY + 12;
		_maxScrollY = Math.max(0.0, totalH - _viewH);
		if (_scrollThumb != null)
		{
			var thumbH:Int = (_maxScrollY > 1) ? Std.int(Math.max(32, _viewH * (_viewH / totalH))) : _viewH;
			var trackX:Float = _viewX + _viewW + 4;
			remove(_scrollThumb, true);
			_scrollThumb.destroy();
			_scrollThumb = MiuixUI.makeRoundedSprite(trackX, _viewY, 6, thumbH, OnlineUiKit.BORDER_STRONG, 3, 0, 0, overlayCam);
			_scrollThumb.visible = (_maxScrollY > 1);
			add(_scrollThumb);
		}
		setScroll(_scrollY);
	}

	function setScroll(nextY:Float)
	{
		_scrollY = Math.max(0.0, Math.min(_maxScrollY, nextY));
		if (contentCam != null) contentCam.scroll.y = _scrollY;
		if (_scrollThumb != null && _maxScrollY > 1)
		{
			var usable = Math.max(1.0, _viewH - _scrollThumb.height);
			_scrollThumb.y = _viewY + (_scrollY / _maxScrollY) * usable;
		}
	}

	function dismissNow()
	{
		if (_dismissed) return;
		_dismissed = true;
		Controls.suppressBack(0.25);
		FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
		markCurrentSeen();
		close();
		if (onDismiss != null) onDismiss();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		_openAge += elapsed;

		#if sys
		var newMd:String = null;
		var failed:Bool = false;
		_mutex.acquire();
		if (_pendingMd != null) { newMd = _pendingMd; _pendingMd = null; }
		if (_pendingFailed) { failed = true; _pendingFailed = false; }
		_mutex.release();
		if (newMd != null)
		{
			if (newMd != _renderedMd) renderMarkdown(newMd);
			if (_statusTxt != null) { _statusTxt.text = 'Live from GitHub'; _statusTxt.color = OnlineUiKit.ACCENT_GREEN_TXT; }
		}
		else if (failed && _statusTxt != null)
		{
			_statusTxt.text = (_cachedRemoteMd != null || loadDiskCache() != null) ? 'Offline • Showing cached notes' : 'Offline • Showing built-in notes';
			_statusTxt.color = OnlineUiKit.TXT_MUTED;
		}
		#end

		if (contentCam != null)
		{
			var targetCamX:Float = _viewX + Math.max(0.0, (FlxG.width - backend.WidescreenUtil.BASE_WIDTH) * 0.5);
			if (Math.abs(contentCam.x - targetCamX) > 0.5)
				contentCam.x = targetCamX;
		}

		var wheel:Int = MiuixUI.getPointerWheel();
		if (wheel != 0 && _maxScrollY > 0)
			setScroll(_scrollY - wheel * 38);

		var mp = FlxG.mouse.getScreenPosition(overlayCam);
		var inView = (mp.x >= _viewX && mp.x <= _viewX + _viewW && mp.y >= _viewY && mp.y <= _viewY + _viewH);
		if (FlxG.mouse.justPressed && inView && _maxScrollY > 0)
		{
			_dragging = true;
			_dragLastY = mp.y;
		}
		else if (_dragging)
		{
			if (FlxG.mouse.pressed)
			{
				setScroll(_scrollY - (mp.y - _dragLastY));
				_dragLastY = mp.y;
			}
			else
				_dragging = false;
		}

		if (FlxG.keys.pressed.DOWN || FlxG.keys.pressed.S) setScroll(_scrollY + 260 * elapsed);
		else if (FlxG.keys.pressed.UP || FlxG.keys.pressed.W) setScroll(_scrollY - 260 * elapsed);

		if (_openAge >= 0.22 && (controls.ACCEPT || controls.BACK || FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end))
			dismissNow();
	}

	override function destroy()
	{
		clearContentGroup();
		if (contentCam != null)
		{
			if (FlxG.cameras.list.contains(contentCam)) FlxG.cameras.remove(contentCam, true);
			else contentCam.destroy();
			contentCam = null;
		}
		if (overlayCam != null)
		{
			if (FlxG.cameras.list.contains(overlayCam)) FlxG.cameras.remove(overlayCam, true);
			else overlayCam.destroy();
			overlayCam = null;
		}
		super.destroy();
	}
}
