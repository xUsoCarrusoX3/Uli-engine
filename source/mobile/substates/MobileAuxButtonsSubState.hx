package mobile.substates;

import backend.ClientPrefs.AuxButtonConfig;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import mobile.TouchAuxButtons.AuxTouchButton;
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.Shape;
import openfl.geom.Matrix;

class MobileAuxButtonsSubState extends MusicBeatSubstate
{
	private static final KB_KEYS:Array<Array<String>> = [
		['Esc', '', 'F1', 'F2', 'F3', 'F4', '', 'F5', 'F6', 'F7', 'F8', '', 'F9', 'F10', 'F11', 'F12'],
		['`', '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '+', 'BckSpc', '', 'Ins', 'Home', 'PgUp'],
		['Tab', 'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', '[', ']', '\\', '', 'Del', 'End', 'PgDown'],
		['Caps', 'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', ';', "'", 'Enter', '', '', 'Up', ''],
		['Shift', 'Z', 'X', 'C', 'V', 'B', 'N', 'M', ',', '.', '/', 'Shift', '', 'Left', 'Down', 'Right'],
		['Ctrl', 'Alt', 'Space', 'Alt', 'Ctrl', '', '#7', '#8', '#9', '#4', '#5', '#6', '#1', '#2', '#3', '#0']
	];

	private static final KB_WIDTHS:Array<Array<Float>> = [
		[1.2, 0.8, 1, 1, 1, 1, 0.5, 1, 1, 1, 1, 0.5, 1, 1, 1, 1],
		[1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.8, 0.5, 1, 1, 1],
		[1.4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.4, 0.5, 1, 1, 1],
		[1.6, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2.2, 0.5, 1, 1, 1],
		[2.0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2.0, 0.5, 1, 1, 1],
		[1.4, 1.4, 4.4, 1.4, 1.4, 0.5, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85]
	];

	private static final PRESET_NAMES:Array<String> = [
		'Menu Pad (6)',
		'Arrows + Enter (5)',
		'Action Orbs (2)',
		'WASD + Space (5)'
	];

	private var camOverlay:FlxCamera;
	private var canvasGroup:FlxSpriteGroup;
	private var auxButtons:Array<AuxTouchButton> = [];
	private var selectedIndex:Int = -1;

	// top bar
	private var headerTxt:FlxText;
	private var btnAdd:AuxPillBtn;
	private var btnPreset:AuxPillBtn;
	private var btnReset:AuxPillBtn;
	private var btnSave:AuxPillBtn;

	// inspector bar (docks bottom by default, can flip to top below header)
	private var inspectorGroup:FlxSpriteGroup;
	private var inspectorDockedTop:Bool = false;
	private var inspectorY:Float = 0;
	private var inspectorH:Int = 58;
	private var headerH:Int = 50;
	private var inspectorEmptyTxt:FlxText;
	private var btnDockFlip:AuxPillBtn;
	private var btnPickKey:AuxPillBtn;
	private var btnSizeDec:AuxPillBtn;
	private var btnSizeInc:AuxPillBtn;
	private var txtSizeVal:FlxText;
	private var btnAlphaDec:AuxPillBtn;
	private var btnAlphaInc:AuxPillBtn;
	private var txtAlphaVal:FlxText;
	private var btnXDec:AuxPillBtn;
	private var btnXInc:AuxPillBtn;
	private var btnYDec:AuxPillBtn;
	private var btnYInc:AuxPillBtn;
	private var txtXYVal:FlxText;
	private var btnDelete:AuxPillBtn;

	// keyboard picker modal
	private var kbModalGroup:FlxSpriteGroup;
	private var kbCaps:Array<AuxKeyCap> = [];
	private var kbValues:Array<String> = [];
	private var kbCloseBtn:AuxPillBtn;
	private var kbModalOpen:Bool = false;

	// toast
	private var toastTxt:FlxText;
	private var toastTimer:Float = 0;

	// drag state
	private var draggingIdx:Int = -1;
	private var dragTouchId:Int = -1;
	private var dragOffsetX:Float = 0;
	private var dragOffsetY:Float = 0;
	private var presetCycle:Int = 0;
	private var inputCooldown:Float = 0.22;
	private var isClosing:Bool = false;

	public var onChanged:Void->Void = null;

	override public function create()
	{
		super.create();

		#if mobile
		if (touchPad != null)
		{
			touchPad.deactivate();
			remove(touchPad, true);
			touchPad.destroy();
			touchPad = null;
		}
		#end

		camOverlay = new FlxCamera();
		camOverlay.bgColor = 0x00000000;
		camOverlay.scroll.set(0, 0);
		camOverlay.zoom = 1;
		FlxG.cameras.add(camOverlay, false);
		cameras = [camOverlay];

		var sw:Int = FlxG.width;
		var sh:Int = FlxG.height;

		// dark workspace with subtle alignment grid
		var bgBmp = new BitmapData(sw, sh, false, 0x0B0E16);
		var gShape = new Shape();
		gShape.graphics.lineStyle(1, 0x1E273B, 0.55);
		var step = 48;
		var gx:Int = step;
		while (gx < sw)
		{
			gShape.graphics.moveTo(gx, headerH);
			gShape.graphics.lineTo(gx, sh);
			gx += step;
		}
		var gy:Int = headerH + step;
		while (gy < sh)
		{
			gShape.graphics.moveTo(0, gy);
			gShape.graphics.lineTo(sw, gy);
			gy += step;
		}
		// subtle center crosshair
		gShape.graphics.lineStyle(1.2, 0x334155, 0.65);
		gShape.graphics.moveTo(sw * 0.5, headerH);
		gShape.graphics.lineTo(sw * 0.5, sh);
		gShape.graphics.moveTo(0, sh * 0.5);
		gShape.graphics.lineTo(sw, sh * 0.5);
		bgBmp.draw(gShape);

		var bg = new FlxSprite(0, 0, bgBmp);
		bg.scrollFactor.set();
		add(bg);

		// interactive button canvas
		canvasGroup = new FlxSpriteGroup();
		canvasGroup.scrollFactor.set();
		add(canvasGroup);

		var topBar = new FlxSprite(0, 0).makeGraphic(sw, headerH, 0xEC131824);
		topBar.scrollFactor.set();
		add(topBar);
		var topLine = new FlxSprite(0, headerH - 1).makeGraphic(sw, 1, 0xFF28344E);
		topLine.scrollFactor.set();
		add(topLine);

		var btnH = 34;
		var btnY = (headerH - btnH) * 0.5;
		var saveW = 112;
		var resetW = 96;
		var presetW = 108;
		var addW = 94;
		var gap = 8;

		var rx:Float = sw - 14 - saveW;
		btnSave = new AuxPillBtn(rx, btnY, saveW, btnH, Language.getPhrase('mobile_aux_save', 'SAVE'), 0xFF166534, 0xFF22C55E);
		add(btnSave);

		rx -= (gap + resetW);
		btnReset = new AuxPillBtn(rx, btnY, resetW, btnH, Language.getPhrase('mobile_aux_reset', 'RESET'), 0xFF7F1D1D, 0xFFEF4444);
		add(btnReset);

		rx -= (gap + presetW);
		btnPreset = new AuxPillBtn(rx, btnY, presetW, btnH, Language.getPhrase('mobile_aux_preset', 'PRESET'), 0xFF4C1D95, 0xFF8B5CF6);
		add(btnPreset);

		rx -= (gap + addW);
		btnAdd = new AuxPillBtn(rx, btnY, addW, btnH, Language.getPhrase('mobile_aux_add', '+ ADD'), 0xFF1D4ED8, 0xFF3B82F6);
		add(btnAdd);

		var titleW = Math.max(200, rx - 28);
		headerTxt = new FlxText(16, 0, titleW, '', 18);
		headerTxt.setFormat(Paths.font('vcr.ttf'), 18, 0xFFF3F4F6, LEFT);
		headerTxt.y = (headerH - 22) * 0.5;
		headerTxt.scrollFactor.set();
		add(headerTxt);

		// toast banner right below header
		toastTxt = new FlxText(0, headerH + 8, sw, '', 16);
		toastTxt.setFormat(Paths.font('vcr.ttf'), 16, 0xFF7DD3FC, CENTER, FlxTextBorderStyle.OUTLINE, 0xFF090D16);
		toastTxt.scrollFactor.set();
		toastTxt.alpha = 0;
		add(toastTxt);

		buildInspectorBar(sw, sh);

		loadButtonsFromList(ClientPrefs.getAuxButtons());

		buildKeyboardModal(sw, sh);

		FlxG.mouse.visible = true;
	}

	private function buildInspectorBar(sw:Int, sh:Int)
	{
		inspectorGroup = new FlxSpriteGroup();
		inspectorGroup.scrollFactor.set();
		add(inspectorGroup);

		inspectorY = sh - inspectorH;
		var barBg = new FlxSprite(0, 0).makeGraphic(sw, inspectorH, 0xEE131824);
		barBg.scrollFactor.set();
		inspectorGroup.add(barBg);

		var barLine = new FlxSprite(0, 0).makeGraphic(sw, 1, 0xFF28344E);
		barLine.scrollFactor.set();
		inspectorGroup.add(barLine);

		inspectorEmptyTxt = new FlxText(0, 18, sw,
			Language.getPhrase('mobile_aux_empty_hint', 'Tap a button to drag & edit  |  Tap + ADD to create a new button'), 16);
		inspectorEmptyTxt.setFormat(Paths.font('vcr.ttf'), 16, 0xFF94A3B8, CENTER);
		inspectorEmptyTxt.scrollFactor.set();
		inspectorGroup.add(inspectorEmptyTxt);

		// responsive compact controls laid out left-to-right across the bar
		var cy = (inspectorH - 36) * 0.5;
		var compact = sw < 1340;
		var cx:Float = 12;

		btnDockFlip = new AuxPillBtn(cx, cy, 42, 36, '^', 0xFF3C3C3C, 0xFF525252);
		inspectorGroup.add(btnDockFlip);
		cx += 50;

		var keyW:Int = compact ? 156 : 186;
		btnPickKey = new AuxPillBtn(cx, cy, keyW, 36, 'KEY: Enter', 0xFF0D84FF, 0xFF389BFF);
		inspectorGroup.add(btnPickKey);
		cx += keyW + 14;

		// size group
		var lblSize = new FlxText(cx, 4, 126, Language.getPhrase('mobile_aux_size', 'SIZE'), 11);
		lblSize.setFormat(Paths.font('vcr.ttf'), 11, 0xFFB0B0B0, CENTER);
		lblSize.scrollFactor.set();
		inspectorGroup.add(lblSize);

		btnSizeDec = new AuxPillBtn(cx, 20, 34, 30, '-', 0xFF3C3C3C, 0xFF525252);
		inspectorGroup.add(btnSizeDec);
		txtSizeVal = new FlxText(cx + 34, 26, 58, '1.0x', 15);
		txtSizeVal.setFormat(Paths.font('vcr.ttf'), 15, 0xFFFFFFFF, CENTER);
		txtSizeVal.scrollFactor.set();
		inspectorGroup.add(txtSizeVal);
		btnSizeInc = new AuxPillBtn(cx + 92, 20, 34, 30, '+', 0xFF3C3C3C, 0xFF525252);
		inspectorGroup.add(btnSizeInc);
		cx += 138;

		// alpha group
		var lblAlpha = new FlxText(cx, 4, 130, Language.getPhrase('mobile_aux_alpha', 'OPACITY'), 11);
		lblAlpha.setFormat(Paths.font('vcr.ttf'), 11, 0xFFB0B0B0, CENTER);
		lblAlpha.scrollFactor.set();
		inspectorGroup.add(lblAlpha);

		btnAlphaDec = new AuxPillBtn(cx, 20, 34, 30, '-', 0xFF3C3C3C, 0xFF525252);
		inspectorGroup.add(btnAlphaDec);
		txtAlphaVal = new FlxText(cx + 34, 26, 62, '78%', 15);
		txtAlphaVal.setFormat(Paths.font('vcr.ttf'), 15, 0xFFFFFFFF, CENTER);
		txtAlphaVal.scrollFactor.set();
		inspectorGroup.add(txtAlphaVal);
		btnAlphaInc = new AuxPillBtn(cx + 96, 20, 34, 30, '+', 0xFF3C3C3C, 0xFF525252);
		inspectorGroup.add(btnAlphaInc);
		cx += 142;

		// fine X/Y position nudge + numeric readout
		var xyBlockW:Int = compact ? 236 : 264;
		txtXYVal = new FlxText(cx, 4, xyBlockW, 'X: 0  Y: 0', 12);
		txtXYVal.setFormat(Paths.font('vcr.ttf'), 12, 0xFFD4D4D4, CENTER);
		txtXYVal.scrollFactor.set();
		inspectorGroup.add(txtXYVal);

		var nBtnW:Int = compact ? 52 : 58;
		var nGap = 6;
		btnXDec = new AuxPillBtn(cx, 20, nBtnW, 30, 'X-', 0xFF3C3C3C, 0xFF525252);
		btnXInc = new AuxPillBtn(cx + (nBtnW + nGap), 20, nBtnW, 30, 'X+', 0xFF3C3C3C, 0xFF525252);
		btnYDec = new AuxPillBtn(cx + (nBtnW + nGap) * 2, 20, nBtnW, 30, 'Y-', 0xFF3C3C3C, 0xFF525252);
		btnYInc = new AuxPillBtn(cx + (nBtnW + nGap) * 3, 20, nBtnW, 30, 'Y+', 0xFF3C3C3C, 0xFF525252);
		inspectorGroup.add(btnXDec);
		inspectorGroup.add(btnXInc);
		inspectorGroup.add(btnYDec);
		inspectorGroup.add(btnYInc);

		var delW = 84;
		btnDelete = new AuxPillBtn(sw - 14 - delW, cy, delW, 36, Language.getPhrase('mobile_aux_delete', 'DEL'), 0xFF991B1B, 0xFFEF4444);
		inspectorGroup.add(btnDelete);

		positionInspectorBar(false);
	}

	private function positionInspectorBar(dockTop:Bool)
	{
		inspectorDockedTop = dockTop;
		inspectorY = dockTop ? headerH : (FlxG.height - inspectorH);
		inspectorGroup.setPosition(0, inspectorY);
		if (btnDockFlip != null)
			btnDockFlip.setLabel(dockTop ? 'v' : '^');
	}

	private function buildKeyboardModal(sw:Int, sh:Int)
	{
		kbModalGroup = new FlxSpriteGroup();
		kbModalGroup.scrollFactor.set();
		add(kbModalGroup);

		var dim = new FlxSprite(0, 0).makeGraphic(sw, sh, 0xE6141414);
		dim.scrollFactor.set();
		kbModalGroup.add(dim);

		var modalTitle = new FlxText(20, 14, sw - 180,
			Language.getPhrase('mobile_aux_pick_key_header', 'SELECT KEY FOR AUXILIARY BUTTON'), 20);
		modalTitle.setFormat(Paths.font('vcr.ttf'), 20, 0xFFFFFFFF, LEFT);
		modalTitle.scrollFactor.set();
		kbModalGroup.add(modalTitle);

		kbCloseBtn = new AuxPillBtn(sw - 140, 10, 122, 34, Language.getPhrase('mobile_aux_cancel', 'CANCEL'), 0xFF3C3C3C, 0xFF525252);
		kbModalGroup.add(kbCloseBtn);

		var kbTop:Float = 60;
		var kbBottom:Float = sh - 20;
		var kbAvailH:Float = kbBottom - kbTop;
		var gap:Float = 5;
		var margin:Float = 16;

		var unit:Float = 99999;
		for (r in 0...KB_WIDTHS.length)
		{
			var sum:Float = 0;
			for (u in KB_WIDTHS[r]) sum += u;
			var availW:Float = sw - margin * 2 - gap * (KB_WIDTHS[r].length - 1);
			unit = Math.min(unit, availW / sum);
		}
		unit = Math.max(22, Math.min(68, unit));

		var maxRowW:Float = 0;
		for (r in 0...KB_WIDTHS.length)
		{
			var sum:Float = 0;
			for (u in KB_WIDTHS[r]) sum += u;
			maxRowW = Math.max(maxRowW, sum * unit + gap * (KB_WIDTHS[r].length - 1));
		}

		var rowGap:Float = 8;
		var keyH = Std.int(Math.max(44, Math.min(76, (kbAvailH - rowGap * (KB_KEYS.length - 1)) / KB_KEYS.length)));
		var totalH:Float = keyH * KB_KEYS.length + rowGap * (KB_KEYS.length - 1);
		var startY:Float = kbTop + Math.max(0, (kbAvailH - totalH) * 0.5);
		var startX = (sw - maxRowW) * 0.5;

		for (r in 0...KB_KEYS.length)
		{
			var x:Float = startX;
			var y:Float = startY + (keyH + rowGap) * r;
			for (c in 0...KB_KEYS[r].length)
			{
				var w = Std.int(Math.round(unit * KB_WIDTHS[r][c]));
				var val:String = KB_KEYS[r][c];
				if (val != null && val != '')
				{
					var cap = new AuxKeyCap(x, y, w, keyH, val);
					kbCaps.push(cap);
					kbValues.push(val);
					kbModalGroup.add(cap);
				}
				x += w + gap;
			}
		}

		setKeyboardModalOpen(false);
	}

	private function setKeyboardModalOpen(open:Bool)
	{
		kbModalOpen = open;
		kbModalGroup.visible = open;
		kbModalGroup.active = open;
		if (open && selectedIndex >= 0 && selectedIndex < auxButtons.length)
		{
			var curNorm:String = mobile.TouchHitbox.normalizeExtraKeyName(auxButtons[selectedIndex].config.key);
			for (i in 0...kbCaps.length)
				kbCaps[i].setSelected(mobile.TouchHitbox.normalizeExtraKeyName(kbValues[i]) == curNorm);
		}
	}

	private function loadButtonsFromList(list:Array<AuxButtonConfig>)
	{
		for (b in auxButtons)
		{
			if (b != null)
			{
				canvasGroup.remove(b, true);
				b.destroy();
			}
		}
		auxButtons = [];
		draggingIdx = -1;
		dragTouchId = -1;

		if (list != null)
		{
			for (cfg in list)
			{
				if (auxButtons.length >= ClientPrefs.MAX_AUX_BUTTONS) break;
				var btn = new AuxTouchButton(cfg, FlxG.width, FlxG.height);
				auxButtons.push(btn);
				canvasGroup.add(btn);
			}
		}

		selectButton(auxButtons.length > 0 ? 0 : -1);
		refreshHeaderAndInspector();
	}

	private function selectButton(idx:Int)
	{
		if (idx < -1 || idx >= auxButtons.length) idx = auxButtons.length > 0 ? 0 : -1;
		selectedIndex = idx;
		for (i in 0...auxButtons.length)
			auxButtons[i].setEditorSelected(i == selectedIndex);
		refreshHeaderAndInspector();
	}

	private function refreshHeaderAndInspector()
	{
		var titlePrefix:String = Language.getPhrase('mobile_aux_header', 'AUX BUTTONS');
		headerTxt.text = '$titlePrefix (${auxButtons.length}/${ClientPrefs.MAX_AUX_BUTTONS})';

		var hasSel = (selectedIndex >= 0 && selectedIndex < auxButtons.length);
		inspectorEmptyTxt.visible = !hasSel;
		btnPickKey.visible = btnPickKey.active = hasSel;
		btnSizeDec.visible = btnSizeDec.active = hasSel;
		btnSizeInc.visible = btnSizeInc.active = hasSel;
		txtSizeVal.visible = hasSel;
		btnAlphaDec.visible = btnAlphaDec.active = hasSel;
		btnAlphaInc.visible = btnAlphaInc.active = hasSel;
		txtAlphaVal.visible = hasSel;
		btnXDec.visible = btnXDec.active = hasSel;
		btnXInc.visible = btnXInc.active = hasSel;
		btnYDec.visible = btnYDec.active = hasSel;
		btnYInc.visible = btnYInc.active = hasSel;
		txtXYVal.visible = hasSel;
		btnDelete.visible = btnDelete.active = hasSel;

		if (hasSel)
		{
			var b = auxButtons[selectedIndex];
			var keyPrefix:String = Language.getPhrase('mobile_aux_key_prefix', 'KEY');
			btnPickKey.setLabel('$keyPrefix: ${b.config.key}');
			txtSizeVal.text = '${Std.int(Math.round(b.config.scale * 10)) / 10.0}x';
			txtAlphaVal.text = '${Std.int(Math.round(b.config.alpha * 100))}%';
			txtXYVal.text = 'X: ${Math.round(b.centerX)}   Y: ${Math.round(b.centerY)}';
		}
	}

	private function showToast(msg:String)
	{
		toastTxt.text = msg;
		toastTxt.alpha = 1.0;
		toastTimer = 1.8;
	}

	private function addNewButton()
	{
		if (auxButtons.length >= ClientPrefs.MAX_AUX_BUTTONS)
		{
			showToast(Language.getPhrase('mobile_aux_max_reached', 'Max 12 auxiliary buttons reached'));
			FlxG.sound.play(Paths.sound('cancelMenu'));
			return;
		}
		// pick a clean default key not yet heavily duplicated
		var candidates:Array<String> = ['Enter', 'Space', 'Shift', 'Esc', 'Up', 'Down', 'Left', 'Right', 'Z', 'X', 'E', 'Tab'];
		var used:Map<String, Bool> = new Map();
		for (b in auxButtons) used.set(mobile.TouchHitbox.normalizeExtraKeyName(b.config.key), true);
		var nextKey = 'Space';
		for (c in candidates)
		{
			if (!used.exists(mobile.TouchHitbox.normalizeExtraKeyName(c)))
			{
				nextKey = c;
				break;
			}
		}
		var offsetStep:Int = auxButtons.length % 5;
		var cfg:AuxButtonConfig = {
			key: nextKey,
			x: 0.42 + offsetStep * 0.04,
			y: 0.46 + (offsetStep % 2) * 0.06,
			scale: 1.0,
			alpha: 0.80
		};
		var btn = new AuxTouchButton(cfg, FlxG.width, FlxG.height);
		auxButtons.push(btn);
		canvasGroup.add(btn);
		selectButton(auxButtons.length - 1);
		FlxG.sound.play(Paths.sound('scrollMenu'));
	}

	private function deleteSelectedButton()
	{
		if (selectedIndex < 0 || selectedIndex >= auxButtons.length) return;
		var b = auxButtons[selectedIndex];
		auxButtons.splice(selectedIndex, 1);
		if (b != null)
		{
			canvasGroup.remove(b, true);
			b.destroy();
		}
		draggingIdx = -1;
		dragTouchId = -1;
		selectButton(auxButtons.length > 0 ? Std.int(Math.min(selectedIndex, auxButtons.length - 1)) : -1);
		FlxG.sound.play(Paths.sound('cancelMenu'));
	}

	private function adjustSelectedScale(delta:Float)
	{
		if (selectedIndex < 0 || selectedIndex >= auxButtons.length) return;
		var b = auxButtons[selectedIndex];
		b.config.scale = Math.round(FlxMath.bound(b.config.scale + delta, 0.5, 1.8) * 10.0) / 10.0;
		b.rebuildVisual(FlxG.width, FlxG.height);
		b.setEditorSelected(true);
		refreshHeaderAndInspector();
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
	}

	private function adjustSelectedAlpha(delta:Float)
	{
		if (selectedIndex < 0 || selectedIndex >= auxButtons.length) return;
		var b = auxButtons[selectedIndex];
		b.config.alpha = Math.round(FlxMath.bound(b.config.alpha + delta, 0.15, 1.0) * 20.0) / 20.0;
		b.applyRestAlpha(1.0);
		refreshHeaderAndInspector();
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
	}

	private function nudgeSelectedXY(dx:Float, dy:Float)
	{
		if (selectedIndex < 0 || selectedIndex >= auxButtons.length) return;
		var b = auxButtons[selectedIndex];
		b.setCenterPixels(b.centerX + dx, b.centerY + dy, FlxG.width, FlxG.height);
		refreshHeaderAndInspector();
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.3);
	}

	private function saveAndClose()
	{
		if (isClosing) return;
		isClosing = true;
		var out:Array<AuxButtonConfig> = [];
		for (b in auxButtons)
		{
			if (b != null)
				out.push(b.config);
		}
		ClientPrefs.setAuxButtons(out);
		ClientPrefs.saveSettings();
		if (onChanged != null) onChanged();
		FlxG.sound.play(Paths.sound('confirmMenu'));
		close();
	}

	private function isPointInUiBars(sx:Float, sy:Float):Bool
	{
		if (sy <= headerH) return true;
		if (sy >= inspectorY && sy <= inspectorY + inspectorH) return true;
		return false;
	}

	private function handleTapPoint(sx:Float, sy:Float):Bool
	{
		if (kbModalOpen)
		{
			if (kbCloseBtn.hitTest(sx, sy))
			{
				setKeyboardModalOpen(false);
				FlxG.sound.play(Paths.sound('cancelMenu'));
				return true;
			}
			for (i in 0...kbCaps.length)
			{
				if (kbCaps[i].hitTest(sx, sy))
				{
					if (selectedIndex >= 0 && selectedIndex < auxButtons.length)
					{
						var b = auxButtons[selectedIndex];
						b.config.key = kbValues[i];
						b.rebuildVisual(FlxG.width, FlxG.height);
						b.setEditorSelected(true);
						refreshHeaderAndInspector();
					}
					setKeyboardModalOpen(false);
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
					return true;
				}
			}
			return true;
		}

		// top bar actions
		if (btnSave.hitTest(sx, sy))
		{
			saveAndClose();
			return true;
		}
		if (btnAdd.hitTest(sx, sy))
		{
			addNewButton();
			return true;
		}
		if (btnPreset.hitTest(sx, sy))
		{
			presetCycle = (presetCycle + 1) % PRESET_NAMES.length;
			loadButtonsFromList(ClientPrefs.getAuxButtonsPreset(presetCycle));
			showToast(Language.getPhrase('mobile_aux_preset_loaded', 'Preset: {1}', [PRESET_NAMES[presetCycle]]));
			FlxG.sound.play(Paths.sound('scrollMenu'));
			return true;
		}
		if (btnReset.hitTest(sx, sy))
		{
			presetCycle = 0;
			loadButtonsFromList(ClientPrefs.getDefaultAuxButtons());
			showToast(Language.getPhrase('mobile_aux_reset_done', 'Reset to default Menu Pad'));
			FlxG.sound.play(Paths.sound('cancelMenu'));
			return true;
		}

		// inspector bar actions
		if (btnDockFlip.hitTest(sx, sy))
		{
			positionInspectorBar(!inspectorDockedTop);
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			return true;
		}

		if (selectedIndex >= 0 && selectedIndex < auxButtons.length)
		{
			if (btnPickKey.hitTest(sx, sy))
			{
				setKeyboardModalOpen(true);
				FlxG.sound.play(Paths.sound('scrollMenu'));
				return true;
			}
			if (btnSizeDec.hitTest(sx, sy)) { adjustSelectedScale(-0.1); return true; }
			if (btnSizeInc.hitTest(sx, sy)) { adjustSelectedScale(0.1); return true; }
			if (btnAlphaDec.hitTest(sx, sy)) { adjustSelectedAlpha(-0.05); return true; }
			if (btnAlphaInc.hitTest(sx, sy)) { adjustSelectedAlpha(0.05); return true; }
			if (btnXDec.hitTest(sx, sy)) { nudgeSelectedXY(-8, 0); return true; }
			if (btnXInc.hitTest(sx, sy)) { nudgeSelectedXY(8, 0); return true; }
			if (btnYDec.hitTest(sx, sy)) { nudgeSelectedXY(0, -8); return true; }
			if (btnYInc.hitTest(sx, sy)) { nudgeSelectedXY(0, 8); return true; }
			if (btnDelete.hitTest(sx, sy)) { deleteSelectedButton(); return true; }
		}

		return isPointInUiBars(sx, sy);
	}

	private function findTopButtonAt(sx:Float, sy:Float):Int
	{
		var idx:Int = auxButtons.length - 1;
		while (idx >= 0)
		{
			if (auxButtons[idx].containsScreenPoint(sx, sy, 8.0))
				return idx;
			idx--;
		}
		return -1;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (isClosing) return;

		if (toastTimer > 0)
		{
			toastTimer -= elapsed;
			if (toastTimer <= 0.35)
				toastTxt.alpha = Math.max(0, toastTimer / 0.35);
		}

		if (inputCooldown > 0)
		{
			inputCooldown -= elapsed;
			return;
		}

		// hardware back / ESC closes keyboard modal first, otherwise saves & exits
		var backPressed:Bool = FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end;
		if (backPressed)
		{
			if (kbModalOpen)
			{
				setKeyboardModalOpen(false);
				FlxG.sound.play(Paths.sound('cancelMenu'));
			}
			else
			{
				saveAndClose();
			}
			return;
		}

		// active touch dragging (Android)
		#if FLX_TOUCH
		if (draggingIdx >= 0 && draggingIdx < auxButtons.length && dragTouchId >= 0)
		{
			var stillHeld = false;
			for (touch in FlxG.touches.list)
			{
				if (touch.touchPointID == dragTouchId && touch.pressed)
				{
					stillHeld = true;
					var sp = touch.getScreenPosition(camOverlay);
					var b = auxButtons[draggingIdx];
					b.setCenterPixels(sp.x - dragOffsetX, sp.y - dragOffsetY, FlxG.width, FlxG.height);
					// auto-flip inspector bar out of the way if dragging near it
					if (!inspectorDockedTop && b.centerY > FlxG.height - inspectorH - 24)
						positionInspectorBar(true);
					else if (inspectorDockedTop && b.centerY < headerH + inspectorH + 24)
						positionInspectorBar(false);
					refreshHeaderAndInspector();
					sp.put();
					break;
				}
			}
			if (!stillHeld)
			{
				draggingIdx = -1;
				dragTouchId = -1;
			}
			return;
		}

		for (touch in FlxG.touches.list)
		{
			if (!touch.justPressed) continue;
			var sp = touch.getScreenPosition(camOverlay);
			var sx:Float = sp.x;
			var sy:Float = sp.y;
			sp.put();

			if (handleTapPoint(sx, sy))
				return;

			var hitIdx:Int = findTopButtonAt(sx, sy);
			if (hitIdx >= 0)
			{
				selectButton(hitIdx);
				draggingIdx = hitIdx;
				dragTouchId = touch.touchPointID;
				dragOffsetX = sx - auxButtons[hitIdx].centerX;
				dragOffsetY = sy - auxButtons[hitIdx].centerY;
				return;
			}
		}
		#end

		// desktop / mouse drag support
		#if !mobile
		if (draggingIdx >= 0 && draggingIdx < auxButtons.length)
		{
			if (FlxG.mouse.pressed)
			{
				var mp = FlxG.mouse.getScreenPosition(camOverlay);
				var b = auxButtons[draggingIdx];
				b.setCenterPixels(mp.x - dragOffsetX, mp.y - dragOffsetY, FlxG.width, FlxG.height);
				if (!inspectorDockedTop && b.centerY > FlxG.height - inspectorH - 24)
					positionInspectorBar(true);
				else if (inspectorDockedTop && b.centerY < headerH + inspectorH + 24)
					positionInspectorBar(false);
				refreshHeaderAndInspector();
				mp.put();
			}
			else
			{
				draggingIdx = -1;
			}
			return;
		}

		if (FlxG.mouse.justPressed)
		{
			var mp = FlxG.mouse.getScreenPosition(camOverlay);
			var sx:Float = mp.x;
			var sy:Float = mp.y;
			mp.put();

			if (handleTapPoint(sx, sy))
				return;

			var hitIdx:Int = findTopButtonAt(sx, sy);
			if (hitIdx >= 0)
			{
				selectButton(hitIdx);
				draggingIdx = hitIdx;
				dragOffsetX = sx - auxButtons[hitIdx].centerX;
				dragOffsetY = sy - auxButtons[hitIdx].centerY;
			}
		}
		#end
	}

	override public function destroy()
	{
		super.destroy();
		if (camOverlay != null)
		{
			if (FlxG.cameras.list.contains(camOverlay))
				FlxG.cameras.remove(camOverlay, true);
			else
				camOverlay.destroy();
			camOverlay = null;
		}
	}
}

private class AuxPillBtn extends FlxSpriteGroup
{
	private var bw:Int;
	private var bh:Int;
	private var lbl:FlxText;

	public function new(px:Float, py:Float, w:Int, h:Int, text:String, fillHex:Int, borderHex:Int)
	{
		super(px, py);
		scrollFactor.set();
		bw = w;
		bh = h;

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var s = new Shape();
		s.graphics.beginFill(fillHex & 0x00FFFFFF, 0.94);
		s.graphics.drawRoundRect(1, 1, w - 2, h - 2, 12, 12);
		s.graphics.endFill();
		s.graphics.lineStyle(1.6, borderHex & 0x00FFFFFF, 0.92);
		s.graphics.drawRoundRect(1, 1, w - 2, h - 2, 12, 12);
		bmp.draw(s, null, null, null, null, true);

		var bg = new FlxSprite(0, 0, bmp);
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set();
		add(bg);

		var fontSz:Int = h <= 30 ? 14 : 15;
		lbl = new FlxText(0, 0, w, text, fontSz);
		lbl.setFormat(Paths.font('vcr.ttf'), fontSz, 0xFFF8FAFC, CENTER);
		lbl.y = Math.round((h - lbl.height) * 0.5);
		lbl.scrollFactor.set();
		add(lbl);
	}

	public function setLabel(text:String)
	{
		if (lbl != null)
		{
			lbl.text = text;
			lbl.y = y + Math.round((bh - lbl.height) * 0.5);
		}
	}

	public inline function hitTest(sx:Float, sy:Float):Bool
	{
		return visible && active && sx >= x && sx <= (x + bw) && sy >= y && sy <= (y + bh);
	}
}

private class AuxKeyCap extends FlxSpriteGroup
{
	private var kw:Int;
	private var kh:Int;
	private var bgNormal:FlxSprite;
	private var bgSelected:FlxSprite;
	private var txt:FlxText;

	public function new(px:Float, py:Float, w:Int, h:Int, label:String)
	{
		super(px, py);
		scrollFactor.set();
		kw = w;
		kh = h;

		bgNormal = new FlxSprite(0, 0, makeKeyBmp(w, h, 0x1E2638, 0x334155));
		bgNormal.antialiasing = ClientPrefs.data.antialiasing;
		bgNormal.scrollFactor.set();
		add(bgNormal);

		bgSelected = new FlxSprite(0, 0, makeKeyBmp(w, h, 0x166534, 0x22C55E));
		bgSelected.antialiasing = ClientPrefs.data.antialiasing;
		bgSelected.scrollFactor.set();
		bgSelected.visible = false;
		add(bgSelected);

		var fsz:Int = label.length <= 2 ? 17 : (label.length <= 4 ? 14 : 12);
		txt = new FlxText(0, 0, w, label, fsz);
		txt.setFormat(Paths.font('vcr.ttf'), fsz, 0xFFF1F5F9, CENTER);
		txt.y = Math.round((h - txt.height) * 0.5);
		txt.scrollFactor.set();
		add(txt);
	}

	private static function makeKeyBmp(w:Int, h:Int, fillRgb:Int, borderRgb:Int):BitmapData
	{
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var s = new Shape();
		var mat = new Matrix();
		mat.createGradientBox(w, h, Math.PI * 0.5, 0, 0);
		s.graphics.beginGradientFill(GradientType.LINEAR, [fillRgb, (fillRgb & 0xFEFEFE) >> 1], [0.95, 0.95], [0, 255], mat);
		s.graphics.drawRoundRect(1, 1, w - 2, h - 2, 10, 10);
		s.graphics.endFill();
		s.graphics.lineStyle(1.6, borderRgb, 0.92);
		s.graphics.drawRoundRect(1, 1, w - 2, h - 2, 10, 10);
		bmp.draw(s, null, null, null, null, true);
		return bmp;
	}

	public function setSelected(sel:Bool)
	{
		bgNormal.visible = !sel;
		bgSelected.visible = sel;
	}

	public inline function hitTest(sx:Float, sy:Float):Bool
	{
		return sx >= x && sx <= (x + kw) && sy >= y && sy <= (y + kh);
	}
}
