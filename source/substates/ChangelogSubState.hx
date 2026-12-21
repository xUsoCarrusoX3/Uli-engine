package substates;

import backend.ClientPrefs;
import backend.Controls;
import backend.Language;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import online.OnlineUiKit;
import states.MainMenuState;

using StringTools;

typedef ChangelogEntry =
{
	var ?sectionKey:String;
	var ?sectionDef:String;
	var titleKey:String;
	var titleDef:String;
	var descKey:String;
	var descDef:String;
}

class ChangelogSubState extends MusicBeatSubstate
{
	// confirm these notes with the user before shipping a release
	public static final ENTRIES:Array<ChangelogEntry> = [
		{
			sectionKey: 'changelog_sec_v522_main',
			sectionDef: 'What\'s New in v5.2.2',
			titleKey: 'changelog_v522_1_title',
			titleDef: 'Fixed VLC on PC (again)',
			descKey: 'changelog_v522_1_desc',
			descDef: ''
		},
		{
			titleKey: 'changelog_v522_2_title',
			titleDef: 'Fixed android video support',
			descKey: 'changelog_v522_2_desc',
			descDef: ''
		},
		{
			titleKey: 'changelog_v522_3_title',
			titleDef: 'Fixed online issues',
			descKey: 'changelog_v522_3_desc',
			descDef: ''
		},
		{
			titleKey: 'changelog_v522_4_title',
			titleDef: 'Added Song Favorites',
			descKey: 'changelog_v522_4_desc',
			descDef: ''
		}
	];

	static inline final PANEL_W:Int = 720;
	static inline final PANEL_H:Int = 510;
	// bump revision suffix when refreshing the modal design within the same dev version so testers see it once again
	static inline final CHANGELOG_REV:String = 'r5';

	var overlayCam:FlxCamera;
	var contentCam:FlxCamera;
	var onDismiss:Void->Void;
	var _viewX:Int = 0;
	var _viewY:Int = 0;
	var _viewW:Int = 0;
	var _viewH:Int = 0;
	var _scrollY:Float = 0;
	var _maxScrollY:Float = 0;
	var _scrollThumb:FlxSprite;
	var _dragging:Bool = false;
	var _dragLastY:Float = 0;
	var _openAge:Float = 0;
	var _dismissed:Bool = false;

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

		// Miuix SuperDialog (Light/Dark synced)
		add(OnlineUiKit.makeGlassPanel(px, py, PANEL_W, PANEL_H, OnlineUiKit.BG_PANEL_SOLID, 24, OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));

		var verStr:String = (MainMenuState.ulisegasVersion != null ? MainMenuState.ulisegasVersion.trim() : 'v5.2');
		var hdrLabel:String = Language.getPhrase('changelog_header', 'What\'s New in {1}', [verStr]);
		var headerTxt = MiuixUI.makeText(px + 26, py + 18, PANEL_W - 96, hdrLabel, 22, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam);
		add(headerTxt);

		var closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(px + PANEL_W - 56, py + 14, 34, 34, 'X', dismissNow,
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 11, 13, overlayCam), 11);
		add(closeBtn);

		add(OnlineUiKit.makeDivider(px + 22, py + 60, PANEL_W - 44, OnlineUiKit.BORDER_SUBTLE, overlayCam));

		_viewX = px + 24;
		_viewY = py + 72;
		_viewW = PANEL_W - 60;
		_viewH = PANEL_H - 144;

		var insetBg = OnlineUiKit.makeGlassPanel(_viewX - 4, _viewY - 4, PANEL_W - 40, _viewH + 8, OnlineUiKit.BG_INSET, 16, 0, 0.0, false, overlayCam);
		add(insetBg);

		var camOffX = Math.floor(Math.max(0.0, (FlxG.width - backend.WidescreenUtil.BASE_WIDTH) * 0.5));
		contentCam = new FlxCamera(_viewX + camOffX, _viewY, _viewW, _viewH);
		contentCam.bgColor = 0x00000000;
		FlxG.cameras.add(contentCam, false);

		// scrollFactor must be (1, 1) so contentCam.scroll.y actually moves the text
		var curY:Float = 10;
		var textW:Int = _viewW - 24;
		for (i in 0...ENTRIES.length)
		{
			var e = ENTRIES[i];
			var secTitle:String = (e.sectionKey != null && e.sectionKey.length > 0)
				? Language.getPhrase(e.sectionKey, e.sectionDef)
				: null;
			if (secTitle != null && secTitle.length > 0)
			{
				if (i > 0) curY += 6;
				var secT = MiuixUI.makeText(12, curY, textW, secTitle, 13, OnlineUiKit.ACCENT_BLUE_TXT, true, LEFT, contentCam);
				secT.scrollFactor.set(1, 1);
				secT.drawFrame(true);
				add(secT);
				curY += secT.height + 6;
			}

			var locTitle:String = Language.getPhrase(e.titleKey, e.titleDef);
			var titleT = MiuixUI.makeText(12, curY, textW, '- ' + locTitle, 15, OnlineUiKit.TXT_PRIMARY, true, LEFT, contentCam);
			titleT.scrollFactor.set(1, 1);
			titleT.drawFrame(true);
			add(titleT);
			curY += titleT.height + 3;

			var locDesc:String = (e.descDef != null && e.descDef.trim().length > 0)
				? Language.getPhrase(e.descKey, e.descDef)
				: '';
			if (locDesc != null && locDesc.trim().length > 0)
			{
				var descT = MiuixUI.makeText(24, curY, textW - 14, locDesc, 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, contentCam);
				descT.scrollFactor.set(1, 1);
				descT.drawFrame(true);
				add(descT);
				curY += descT.height + 12;
			}
			else
			{
				curY += 10;
			}

			if (i < ENTRIES.length - 1)
			{
				var sep = new FlxSprite(12, curY - 4).makeGraphic(textW, 1, OnlineUiKit.BORDER_SUBTLE);
				sep.scrollFactor.set(1, 1);
				sep.cameras = [contentCam];
				add(sep);
				curY += 6;
			}
		}

		var footNote = MiuixUI.makeText(12, curY + 4, textW, Language.getPhrase('changelog_footer', 'Feel free to report any bug!'), 12, OnlineUiKit.TXT_MUTED, true, CENTER, contentCam);
		footNote.scrollFactor.set(1, 1);
		footNote.drawFrame(true);
		add(footNote);
		curY += footNote.height + 12;

		var totalH:Float = curY + 8;
		_maxScrollY = Math.max(0.0, totalH - _viewH);

		var trackX:Float = _viewX + _viewW + 4;
		var track = MiuixUI.makeRoundedSprite(trackX, _viewY, 6, _viewH, OnlineUiKit.BG_INSET, 3, 0, 0, overlayCam);
		add(track);
		var thumbH:Int = (_maxScrollY > 1) ? Std.int(Math.max(32, _viewH * (_viewH / totalH))) : _viewH;
		_scrollThumb = MiuixUI.makeRoundedSprite(trackX, _viewY, 6, thumbH, OnlineUiKit.BORDER_STRONG, 3, 0, 0, overlayCam);
		_scrollThumb.visible = (_maxScrollY > 1);
		add(_scrollThumb);

		var footY:Int = py + PANEL_H - 56;
		var okBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(px + PANEL_W - 156, footY, 132, 38, Language.getPhrase('changelog_ok', 'OK'), dismissNow,
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 14, 14, overlayCam), 14);
		add(okBtn);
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
