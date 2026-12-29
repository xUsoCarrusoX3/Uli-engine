package online.substates;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.input.keyboard.FlxKey;
import backend.MusicBeatSubstate;
import backend.Paths;
import backend.Language;
import backend.ClientPrefs;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import online.OnlineManager;
import online.OnlineUiKit;
import online.LocalCoopManager;

using StringTools;

class LocalCoopSubState extends MusicBeatSubstate
{
	var overlayCam:FlxCamera;
	var onChanged:Void->Void;
	var onPickSkin:Int->Void;

	var _p1DevBtn:MiuixButton;
	var _p1BindBtn:MiuixButton;
	var _p1SkinBtn:MiuixButton;
	var _p1HintTxt:FlxText;
	var _p1PadLeds:Array<FlxSprite> = [];
	var _p1PadLedTxts:Array<FlxText> = [];

	var _p2ToggleBtn:MiuixButton;
	var _p2DevBtn:MiuixButton;
	var _p2BindBtn:MiuixButton;
	var _p2SkinBtn:MiuixButton;
	var _p2TeamBtn:MiuixButton;
	var _p2KeyBtns:Array<MiuixButton> = [];
	var _p2PadLeds:Array<FlxSprite> = [];
	var _p2PadLedTxts:Array<FlxText> = [];
	var _p2PadHintTxt:FlxText;

	var _footerTxt:FlxText;

	var _rebindingLane:Int = -1;
	var _bindingPadFor:Int = -1; // 0 = P1, 1 = P2
	var _padPollTimer:Float = 0.0;
	var _lastPadSig:String = '';

	public function new(?onChanged:Void->Void, ?onPickSkin:Int->Void)
	{
		super();
		this.onChanged = onChanged;
		this.onPickSkin = onPickSkin;
	}

	static inline function isEs():Bool
	{
		var l:String = (ClientPrefs.data != null && ClientPrefs.data.language != null) ? ClientPrefs.data.language.toLowerCase() : '';
		return l.startsWith('es');
	}

	static inline function tr(key:String, en:String, es:String):String
		return Language.getPhrase(key, isEs() ? es : en);

	function makeCamPanel(x:Float, y:Float, w:Int, h:Int, fill:Int, radius:Int, border:Int, borderW:Float):FlxSprite
	{
		var sp = OnlineUiKit.makeGlassPanel(x, y, w, h, fill, radius, border, borderW, false);
		sp.cameras = [overlayCam];
		return sp;
	}

	function closeModal()
	{
		MiuixUI.consumePointerClick(0.22);
		if (onChanged != null) onChanged();
		close();
	}

	override function create()
	{
		super.create();
		LocalCoopManager.ensureInitialized();
		FlxG.mouse.visible = true;

		// dedicated overlay camera so the scrim and modal render at native 1:1 resolution above camUI and zoomed stage
		overlayCam = new FlxCamera();
		overlayCam.bgColor.alpha = 0;
		FlxG.cameras.add(overlayCam, false);
		this.cameras = [overlayCam];

		var scrim = new FlxSprite(-32, -32).makeGraphic(FlxG.width + 64, FlxG.height + 64, 0xCC060910);
		scrim.scrollFactor.set();
		scrim.cameras = [overlayCam];
		add(scrim);

		var pw = Std.int(Math.min(940, FlxG.width - 80));
		var ph = Std.int(Math.min(560, FlxG.height - 56));
		var px:Float = Math.floor((FlxG.width - pw) * 0.5);
		var py:Float = Math.floor((FlxG.height - ph) * 0.5);

		add(makeCamPanel(px, py, pw, ph, OnlineUiKit.BG_PANEL, 22, OnlineUiKit.BORDER_STRONG, 1.2));

		// top header
		add(MiuixUI.makeText(px + 28, py + 22, 460,
			tr('online_local_title', 'Local Players', 'Jugadores locales'),
			24, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam));

		var closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(px + pw - 56, py + 18, 36, 36, 'X', function()
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
			closeModal();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_PRIMARY, 10, 15, overlayCam), 10);
		add(closeBtn);

		// side-by-side spacious P1 / P2 cards
		var padX = 28;
		var cardGap = 20;
		var cardW = Math.floor((pw - padX * 2 - cardGap) / 2);
		var cardH:Int = ph - 146;
		var cardY:Float = py + 72;
		var p1X:Float = px + padX;
		var p2X:Float = p1X + cardW + cardGap;
		var innerW:Int = cardW - 36;
		var arrows:Array<String> = ['<', 'v', '^', '>'];

		// p1 card
		add(makeCamPanel(p1X, cardY, cardW, cardH, 0x1EFFFFFF, 18, 0x2CFFFFFF, 1.0));
		add(makeCamPanel(p1X + 18, cardY + 18, 48, 28, 0xFF1D4ED8, 9, 0, 0));
		add(MiuixUI.makeText(p1X + 18, cardY + 22, 48, 'P1', 15, 0xFFFFFFFF, true, CENTER, overlayCam));
		add(MiuixUI.makeText(p1X + 76, cardY + 22, cardW - 96,
			tr('online_local_p1_name', 'Player 1 (Host)', 'Jugador 1 (Principal)'),
			16, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam));

		_p1DevBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(p1X + 18, cardY + 62, innerW, 44, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			_bindingPadFor = -1;
			_rebindingLane = -1;
			LocalCoopManager.cycleDevice(0);
			refreshUi();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_PRIMARY, 12, 15, overlayCam), 12);
		add(_p1DevBtn);

		_p1BindBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(p1X + 18, cardY + 116, innerW, 40, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			_rebindingLane = -1;
			_bindingPadFor = (_bindingPadFor == 0) ? -1 : 0;
			refreshUi();
		}, OnlineUiKit.BG_PANEL, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_SECONDARY, 11, 14, overlayCam), 11);
		add(_p1BindBtn);

		_p1SkinBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(p1X + 18, cardY + 166, innerW, 42, '', function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
			var cb = onPickSkin;
			closeModal();
			if (cb != null) cb(0);
		}, OnlineUiKit.BG_PANEL, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_PRIMARY, 11, 14, overlayCam), 11);
		add(_p1SkinBtn);

		var keyGap = 10;
		var keyW = Math.floor((innerW - keyGap * 3) / 4);
		var ledY:Float = cardY + 266;
		for (i in 0...4)
		{
			var lx:Float = p1X + 18 + i * (keyW + keyGap);
			var led = makeCamPanel(lx, ledY, keyW, 50, OnlineUiKit.BG_PANEL, 10, OnlineUiKit.BORDER_SUBTLE, 1.0);
			led.visible = false;
			add(led);
			_p1PadLeds.push(led);

			var ltxt = MiuixUI.makeText(lx, ledY + 13, keyW, arrows[i], 18, OnlineUiKit.TXT_SECONDARY, true, CENTER, overlayCam);
			ltxt.visible = false;
			add(ltxt);
			_p1PadLedTxts.push(ltxt);
		}

		_p1HintTxt = MiuixUI.makeText(p1X + 18, cardY + 236, innerW, '', 13, OnlineUiKit.TXT_SECONDARY, false, LEFT, overlayCam);
		add(_p1HintTxt);

		// p2 card
		add(makeCamPanel(p2X, cardY, cardW, cardH, 0x1EFFFFFF, 18, 0x2CFFFFFF, 1.0));
		add(makeCamPanel(p2X + 18, cardY + 18, 48, 28, 0xFFDC2626, 9, 0, 0));
		add(MiuixUI.makeText(p2X + 18, cardY + 22, 48, 'P2', 15, 0xFFFFFFFF, true, CENTER, overlayCam));
		add(MiuixUI.makeText(p2X + 76, cardY + 22, cardW - 210,
			tr('online_local_p2_name', 'Player 2', 'Jugador 2'),
			16, OnlineUiKit.TXT_PRIMARY, true, LEFT, overlayCam));

		_p2ToggleBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(p2X + cardW - 132, cardY + 16, 114, 34, '', function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
			LocalCoopManager.enabled = !LocalCoopManager.enabled;
			if (LocalCoopManager.enabled)
				LocalCoopManager.autoConfigureDefaults();
			_bindingPadFor = -1;
			_rebindingLane = -1;
			if (onChanged != null) onChanged();
			refreshUi();
		}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 10, 14, overlayCam), 10);
		add(_p2ToggleBtn);

		_p2DevBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(p2X + 18, cardY + 62, innerW, 44, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			if (!LocalCoopManager.enabled) LocalCoopManager.enabled = true;
			_bindingPadFor = -1;
			_rebindingLane = -1;
			LocalCoopManager.cycleDevice(1);
			if (onChanged != null) onChanged();
			refreshUi();
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_PRIMARY, 12, 15, overlayCam), 12);
		add(_p2DevBtn);

		_p2BindBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(p2X + 18, cardY + 116, innerW, 40, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			if (!LocalCoopManager.enabled) LocalCoopManager.enabled = true;
			_rebindingLane = -1;
			_bindingPadFor = (_bindingPadFor == 1) ? -1 : 1;
			refreshUi();
		}, OnlineUiKit.BG_PANEL, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_SECONDARY, 11, 14, overlayCam), 11);
		add(_p2BindBtn);

		_p2SkinBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(p2X + 18, cardY + 166, innerW, 42, '', function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
			if (!LocalCoopManager.enabled)
			{
				LocalCoopManager.enabled = true;
				LocalCoopManager.autoConfigureDefaults();
			}
			var cb = onPickSkin;
			closeModal();
			if (cb != null) cb(1);
		}, OnlineUiKit.BG_PANEL, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_PRIMARY, 11, 14, overlayCam), 11);
		add(_p2SkinBtn);

		_p2TeamBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(p2X + 18, cardY + 216, innerW, 38, '', function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			if (!LocalCoopManager.enabled)
			{
				LocalCoopManager.enabled = true;
				LocalCoopManager.autoConfigureDefaults();
			}
			LocalCoopManager.p2SameTeam = !LocalCoopManager.p2SameTeam;
			if (onChanged != null) onChanged();
			refreshUi();
		}, OnlineUiKit.BG_PANEL, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_PRIMARY, 11, 14, overlayCam), 11);
		add(_p2TeamBtn);

		// 4 keycap buttons (when P2 uses keyboard) OR 4 live full-controller test LEDs
		for (i in 0...4)
		{
			var laneIdx:Int = i;
			var kx:Float = p2X + 18 + i * (keyW + keyGap);
			var kb = OnlineUiKit.styleMiuixSecondary(new MiuixButton(kx, ledY, keyW, 50, '', function()
			{
				if (!LocalCoopManager.enabled) LocalCoopManager.enabled = true;
				if (LocalCoopManager.isDeviceGamepad(LocalCoopManager.p2Device)) return;
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
				_bindingPadFor = -1;
				_rebindingLane = (_rebindingLane == laneIdx) ? -1 : laneIdx;
				refreshUi();
			}, OnlineUiKit.BG_PANEL, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.TXT_PRIMARY, 10, 16, overlayCam), 10);
			add(kb);
			_p2KeyBtns.push(kb);

			var led = makeCamPanel(kx, ledY, keyW, 50, OnlineUiKit.BG_PANEL, 10, OnlineUiKit.BORDER_SUBTLE, 1.0);
			led.visible = false;
			add(led);
			_p2PadLeds.push(led);

			var ltxt = MiuixUI.makeText(kx, ledY + 13, keyW, arrows[i], 18, OnlineUiKit.TXT_SECONDARY, true, CENTER, overlayCam);
			ltxt.visible = false;
			add(ltxt);
			_p2PadLedTxts.push(ltxt);
		}

		_p2PadHintTxt = MiuixUI.makeText(p2X + 18, ledY + 58, innerW, '', 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, overlayCam);
		add(_p2PadHintTxt);

		// footer bar
		_footerTxt = MiuixUI.makeText(px + 28, py + ph - 48, pw - 190, '', 14, OnlineUiKit.TXT_SECONDARY, false, LEFT, overlayCam);
		add(_footerTxt);

		var doneBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(px + pw - 154, py + ph - 58, 126, 42,
			tr('online_done', 'Done', 'Listo'), function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
			closeModal();
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 15, overlayCam), 12);
		add(doneBtn);

		refreshUi();
	}

	static function formatSkinLabel(raw:String, es:Bool):String
	{
		if (raw == null || raw.trim().length == 0)
			return es ? 'Por defecto' : 'Default';
		var s = raw.trim();
		var sep:Int = s.indexOf('::');
		if (sep >= 0 && sep + 2 < s.length) s = s.substr(sep + 2);
		var slash:Int = s.lastIndexOf('/');
		if (slash >= 0 && slash + 1 < s.length) s = s.substr(slash + 1);
		if (s.length > 18) s = s.substr(0, 16) + '..';
		return s;
	}

	function refreshUi()
	{
		var es:Bool = isEs();
		var on:Bool = LocalCoopManager.enabled;
		var p1UsesPad:Bool = LocalCoopManager.isDeviceGamepad(LocalCoopManager.p1Device);
		var p2UsesPad:Bool = LocalCoopManager.isDeviceGamepad(LocalCoopManager.p2Device);

		if (_p1DevBtn != null)
			_p1DevBtn.setText((es ? 'Control: ' : 'Input: ') + LocalCoopManager.getDeviceLabel(0, es));

		if (_p1BindBtn != null)
		{
			var waitP1 = (_bindingPadFor == 0);
			_p1BindBtn.setText(waitP1
				? tr('online_local_press_pad', 'Press any button on controller...', 'Presiona un botón del mando...')
				: tr('online_local_bind_pad', 'Assign controller (1 press)', 'Asignar mando (1 toque)'));
			OnlineUiKit.styleModernButton(_p1BindBtn,
				waitP1 ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.BG_PANEL,
				waitP1 ? OnlineUiKit.ACCENT_BLUE_HOVER : OnlineUiKit.BTN_SECONDARY_HOVER,
				waitP1 ? 0 : OnlineUiKit.BORDER_SUBTLE,
				waitP1 ? 0xFFFFFFFF : OnlineUiKit.TXT_SECONDARY, 11);
		}

		if (_p1SkinBtn != null)
			_p1SkinBtn.setText((es ? 'Skin: ' : 'Skin: ') + formatSkinLabel(OnlineManager.getSkin(), es));

		for (i in 0...4)
		{
			if (_p1PadLeds[i] != null) _p1PadLeds[i].visible = p1UsesPad;
			if (_p1PadLedTxts[i] != null) _p1PadLedTxts[i].visible = p1UsesPad;
		}
		if (_p1HintTxt != null)
		{
			_p1HintTxt.y = p1UsesPad ? (_p1PadLeds[0].y + 58) : (_p1PadLeds[0].y + 8);
			_p1HintTxt.text = p1UsesPad
				? tr('online_local_pad_layout', 'D-Pad, Face buttons, L2/L1/R1/R2 & Sticks active.', 'Cruceta, botones, L2/L1/R1/R2 y joysticks activos.')
				: tr('online_local_p1_note', 'Isolated keyboard: controllers assigned to P2 will never affect P1.', 'Teclado aislado: el mando de P2 nunca afectará a P1.');
		}

		if (_p2ToggleBtn != null)
		{
			_p2ToggleBtn.setText(on ? tr('online_local_remove', 'Remove', 'Quitar') : tr('online_local_add', '+ Add', '+ Añadir'));
			if (on)
				OnlineUiKit.styleModernButton(_p2ToggleBtn, 0xFF3A1A1F, 0xFF522229, 0xFFEF4444, 0xFFFCA5A5, 10);
			else
				OnlineUiKit.styleModernButton(_p2ToggleBtn, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0, 0xFFFFFFFF, 10);
		}

		if (_p2DevBtn != null)
		{
			_p2DevBtn.setText(on
				? ((es ? 'Control: ' : 'Input: ') + LocalCoopManager.getDeviceLabel(1, es))
				: tr('online_local_p2_off', 'Disabled', 'Desactivado'));
			_p2DevBtn.alpha = on ? 1.0 : 0.45;
		}

		if (_p2BindBtn != null)
		{
			var waitP2 = (_bindingPadFor == 1);
			_p2BindBtn.setText(waitP2
				? tr('online_local_press_pad', 'Press any button on controller...', 'Presiona un botón del mando...')
				: tr('online_local_bind_pad', 'Assign controller (1 press)', 'Asignar mando (1 toque)'));
			_p2BindBtn.alpha = on ? 1.0 : 0.45;
			OnlineUiKit.styleModernButton(_p2BindBtn,
				waitP2 ? OnlineUiKit.ACCENT_BLUE : OnlineUiKit.BG_PANEL,
				waitP2 ? OnlineUiKit.ACCENT_BLUE_HOVER : OnlineUiKit.BTN_SECONDARY_HOVER,
				waitP2 ? 0 : OnlineUiKit.BORDER_SUBTLE,
				waitP2 ? 0xFFFFFFFF : OnlineUiKit.TXT_SECONDARY, 11);
		}

		if (_p2SkinBtn != null)
		{
			_p2SkinBtn.setText((es ? 'Skin P2: ' : 'P2 Skin: ') + LocalCoopManager.getP2SkinLabel(es));
			_p2SkinBtn.alpha = on ? 1.0 : 0.45;
		}

		if (_p2TeamBtn != null)
		{
			var same:Bool = LocalCoopManager.p2SameTeam;
			_p2TeamBtn.setText(same
				? tr('online_local_team_coop', 'Team: Same Team (Co-op)', 'Equipo: Mismo equipo (Co-op)')
				: tr('online_local_team_vs', 'Team: Versus (Opposite)', 'Equipo: Versus (Opuesto)'));
			_p2TeamBtn.alpha = on ? 1.0 : 0.45;
			OnlineUiKit.styleModernButton(_p2TeamBtn,
				same ? 0xFF143528 : OnlineUiKit.BG_PANEL,
				same ? 0xFF1B4A38 : OnlineUiKit.BTN_SECONDARY_HOVER,
				same ? 0xFF22C55E : OnlineUiKit.BORDER_SUBTLE,
				same ? 0xFF86EFAC : OnlineUiKit.TXT_PRIMARY, 11);
		}

		for (i in 0...4)
		{
			var kb = _p2KeyBtns[i];
			var led = _p2PadLeds[i];
			var ltxt = _p2PadLedTxts[i];

			if (kb != null)
			{
				kb.visible = !p2UsesPad;
				kb.alpha = on ? 1.0 : 0.35;
				if (_rebindingLane == i)
				{
					kb.setText('...');
					OnlineUiKit.styleModernButton(kb, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0, 0xFFFFFFFF, 10);
				}
				else
				{
					var kName:String = (i < LocalCoopManager.p2Keys.length) ? LocalCoopManager.keyLabel(LocalCoopManager.p2Keys[i]) : '-';
					kb.setText(kName);
					OnlineUiKit.styleModernButton(kb, OnlineUiKit.BG_PANEL, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BORDER_SUBTLE, OnlineUiKit.TXT_PRIMARY, 10);
				}
			}
			if (led != null) { led.visible = p2UsesPad; led.alpha = on ? 1.0 : 0.35; }
			if (ltxt != null) { ltxt.visible = p2UsesPad; ltxt.alpha = on ? 1.0 : 0.35; }
		}

		if (_p2PadHintTxt != null)
		{
			_p2PadHintTxt.alpha = on ? 1.0 : 0.45;
			_p2PadHintTxt.text = p2UsesPad
				? tr('online_local_pad_layout', 'D-Pad, Face buttons, L2/L1/R1/R2 & Sticks active.', 'Cruceta, botones, L2/L1/R1/R2 y joysticks activos.')
				: tr('online_local_p2_keys_hint', 'Click any lane above to change P2 keys.', 'Haz clic en una tecla arriba para cambiar los controles de P2.');
		}

		var pads = LocalCoopManager.getConnectedGamepads();
		if (_footerTxt != null)
		{
			if (_rebindingLane >= 0)
			{
				_footerTxt.color = OnlineUiKit.ACCENT_AMBER_TXT;
				_footerTxt.text = tr('online_local_key_hint', 'Press a key (ESC cancels)', 'Presiona una tecla (ESC cancela)');
			}
			else if (_bindingPadFor >= 0)
			{
				_footerTxt.color = OnlineUiKit.ACCENT_CYAN;
				_footerTxt.text = tr('online_local_pad_hint', 'Press any button on your USB/BT controller...', 'Presiona cualquier botón en tu mando USB/BT...');
			}
			else if (pads.length == 0)
			{
				_footerTxt.color = OnlineUiKit.TXT_SECONDARY;
				_footerTxt.text = tr('online_local_0pads', 'No controllers connected (USB / Bluetooth)', 'Sin mandos conectados (USB / Bluetooth)');
			}
			else
			{
				_footerTxt.color = OnlineUiKit.ACCENT_GREEN_TXT;
				var nms:Array<String> = [for (p in pads) p.name];
				_footerTxt.text = '${pads.length} ' + tr('online_local_npads', 'controller(s): ', 'mando(s): ') + nms.join(', ');
			}
		}
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		LocalCoopManager.pollFrame();

		// live full-controller LED feedback for P1 & P2
		if (LocalCoopManager.isDeviceGamepad(LocalCoopManager.p1Device))
		{
			for (i in 0...4)
			{
				var down:Bool = LocalCoopManager.isGamepadPressed(LocalCoopManager.p1Device, i);
				if (_p1PadLeds[i] != null) _p1PadLeds[i].color = down ? 0xFF38BDF8 : 0xFFFFFFFF;
				if (_p1PadLedTxts[i] != null) _p1PadLedTxts[i].color = down ? 0xFF38BDF8 : OnlineUiKit.TXT_SECONDARY;
			}
		}
		if (LocalCoopManager.enabled && LocalCoopManager.isDeviceGamepad(LocalCoopManager.p2Device))
		{
			for (i in 0...4)
			{
				var down:Bool = LocalCoopManager.isGamepadPressed(LocalCoopManager.p2Device, i);
				if (_p2PadLeds[i] != null) _p2PadLeds[i].color = down ? 0xFF4ADE80 : 0xFFFFFFFF;
				if (_p2PadLedTxts[i] != null) _p2PadLedTxts[i].color = down ? 0xFF4ADE80 : OnlineUiKit.TXT_SECONDARY;
			}
		}

		// instant 1-press controller assignment (USB or bluetooth)
		if (_bindingPadFor >= 0)
		{
			var pressedDev:Int = LocalCoopManager.consumeRecentlyPressedDevice();
			if (pressedDev != -1)
			{
				LocalCoopManager.assignDevice(_bindingPadFor, pressedDev);
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
				_bindingPadFor = -1;
				if (onChanged != null) onChanged();
				refreshUi();
				return;
			}
		}

		_padPollTimer += elapsed;
		if (_padPollTimer >= 0.35)
		{
			_padPollTimer = 0.0;
			var pads = LocalCoopManager.getConnectedGamepads();
			var sig = [for (p in pads) '${p.id}:${p.name}'].join('|');
			if (sig != _lastPadSig)
			{
				_lastPadSig = sig;
				refreshUi();
			}
		}

		#if FLX_KEYBOARD
		if (_rebindingLane >= 0)
		{
			if (FlxG.keys.justPressed.ESCAPE)
			{
				_rebindingLane = -1;
				refreshUi();
				return;
			}
			var k:FlxKey = FlxG.keys.firstJustPressed();
			if (k != FlxKey.NONE && k != FlxKey.ESCAPE && k != FlxKey.ENTER)
			{
				if (_rebindingLane < LocalCoopManager.p2Keys.length)
					LocalCoopManager.p2Keys[_rebindingLane] = k;
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.5);
				_rebindingLane = -1;
				refreshUi();
			}
			return;
		}

		if (FlxG.keys.justPressed.ESCAPE)
		{
			if (_bindingPadFor >= 0)
			{
				_bindingPadFor = -1;
				refreshUi();
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
				closeModal();
			}
		}
		#end
	}

	override function destroy()
	{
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
