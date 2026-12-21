package mobile.substates;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.Shape;
import openfl.geom.Matrix;

class MobileExtraControl extends MusicBeatSubstate
{
	private static final RETURN_ARRAY:Array<Array<String>> = [
		['Esc', '', 'F1', 'F2', 'F3', 'F4', '', 'F5', 'F6', 'F7', 'F8', '', 'F9', 'F10', 'F11', 'F12', '', 'PrtScrn', 'ScrLk', 'Break'],
		['`', '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '+', 'BckSpc', '', 'Ins', 'Home', 'PgUp', '', 'NumLk', '#/', '#*', '#-'],
		['Tab', 'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', '[', ']', '\\', '', 'Del', 'End', 'PgDown', '', '#7', '#8', '#9', '#+'],
		['Caps', 'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', ';', "'", 'Enter', '', '', '', '', '', '#4', '#5', '#6', ''],
		['Shift', 'Z', 'X', 'C', 'V', 'B', 'N', 'M', ',', '.', '/', 'Shift', '', '', 'Up', '', '', '#1', '#2', '#3', ''],
		['Ctrl', 'Win', 'Alt', 'Space', 'Alt', 'Win', 'Menu', 'Ctrl', '', 'Left', 'Down', 'Right', '', '#0', '#.', ''],
	];

	private static final DISPLAY_ARRAY:Array<Array<String>> = [
		['Esc', '', 'F1', 'F2', 'F3', 'F4', '', 'F5', 'F6', 'F7', 'F8', '', 'F9', 'F10', 'F11', 'F12', '', 'Prt\nScrn', 'Scr\nLk', 'Break'],
		['`', '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '+', 'Back\nSpace', '', 'Ins', 'Home', 'Pg\nUp', '', 'Num\nLk', '#/', '#*', '#-'],
		['Tab', 'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', '[', ']', '\\', '', 'Del', 'End', 'Pg\nDown', '', '#7', '#8', '#9', '#+'],
		['Caps', 'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', ';', "'", 'Enter', '', '', '', '', '', '#4', '#5', '#6', ''],
		['Shift', 'Z', 'X', 'C', 'V', 'B', 'N', 'M', ',', '.', '/', 'Shift', '', '', 'Up', '', '', '#1', '#2', '#3', ''],
		['Ctrl', 'Win', 'Alt', 'Space', 'Alt', 'Win', 'Menu', 'Ctrl', '', 'Left', 'Down', 'Right', '', '#0', '#.', ''],
	];

	private static final WIDTH_UNITS:Array<Array<Float>> = [
		[1, 1.5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.5, 1.25, 1.25, 1.25],
		[1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 1.5, 1, 1, 1, 1.5, 1, 1, 1, 1],
		[1.5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.5, 1.5, 1, 1, 1, 1.5, 1, 1, 1, 1],
		[1.75, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2.37, 1.5, 1, 1, 1, 1.5, 1, 1, 1, 1],
		[2.25, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2.96, 1.5, 1, 1, 1, 1.5, 1, 1, 1, 1],
		[1.25, 1.25, 1.25, 6.25, 1.25, 1.25, 1.25, 2, 1.5, 1, 1, 1, 1.5, 2.2, 1, 1],
	];

	private var camOverlay:FlxCamera;
	private var slotButtons:Array<ExtraSlotCard> = [];
	private var keyButtons:Array<KeyboardKeyCap> = [];
	private var keyValues:Array<String> = [];
	private var resetBtn:ActionPillBtn;
	private var saveBtn:ActionPillBtn;

	private var selectedSlot:Int = 0;
	private var inputCooldown:Float = 0.2;
	private var isClosing:Bool = false;

	public var onChanged:Void->Void = null;

	override public function create()
	{
		super.create();
		ClientPrefs.sanitizeExtraKeys();

		#if mobile
		if (touchPad != null)
		{
			touchPad.deactivate();
			remove(touchPad, true);
			touchPad.destroy();
			touchPad = null;
		}
		#end

		// dedicated clean overlay camera with zero scroll offset (removed in destroy after super.destroy)
		camOverlay = new FlxCamera();
		camOverlay.bgColor = 0x00000000;
		camOverlay.scroll.set(0, 0);
		camOverlay.zoom = 1;
		FlxG.cameras.add(camOverlay, false);
		cameras = [camOverlay];

		var sw:Int = FlxG.width;
		var sh:Int = FlxG.height;

		// fully opaque dark surface so MobileSettingsSubState never bleeds through
		var bg = new FlxSprite(0, 0).makeGraphic(sw, sh, 0xFF0C0E15);
		bg.scrollFactor.set();
		add(bg);

		var headerH = 52;
		var topBar = new FlxSprite(0, 0).makeGraphic(sw, headerH, 0xFF141824);
		topBar.scrollFactor.set();
		add(topBar);

		var topDivider = new FlxSprite(0, headerH - 1).makeGraphic(sw, 1, 0xFF28334D);
		topDivider.scrollFactor.set();
		add(topDivider);

		var btnSaveW = 152;
		var btnResetW = 128;
		var btnH = 36;
		var btnY = (headerH - btnH) * 0.5;
		var saveX:Float = sw - btnSaveW - 18;
		var resetX:Float = saveX - btnResetW - 12;

		var headerTitleW = Math.max(300, resetX - 36);
		var header = new FlxText(22, 0, headerTitleW,
			Language.getPhrase('mobile_extra_header', 'EXTRA KEYS CONFIG — Tap a Slot, then tap any Key'), 20);
		header.setFormat(Paths.font('vcr.ttf'), 20, 0xFFF3F4F6, LEFT);
		header.y = (headerH - header.height) * 0.5;
		header.scrollFactor.set();
		add(header);

		resetBtn = new ActionPillBtn(resetX, btnY, btnResetW, btnH,
			Language.getPhrase('mobile_extra_reset', 'RESET'), 0xFF7F1D1D, 0xFFEF4444);
		add(resetBtn);

		saveBtn = new ActionPillBtn(saveX, btnY, btnSaveW, btnH,
			Language.getPhrase('mobile_extra_save', 'SAVE & BACK'), 0xFF166534, 0xFF22C55E);
		add(saveBtn);

		// 8 extra key slot cards (2 rows x 4 columns)
		var slotCols = 4;
		var slotRows = 2;
		var slotY:Float = headerH + 10;
		var slotH = 54;
		var slotGapX = 14;
		var slotGapY = 8;
		var slotMargin = 24;
		var slotW = Std.int(Math.min(290, (sw - slotMargin * 2 - slotGapX * (slotCols - 1)) / slotCols));
		var totalSlotsW:Float = slotCols * slotW + (slotCols - 1) * slotGapX;
		var slotStartX = (sw - totalSlotsW) * 0.5;
		var activeExtraCount = Std.int(Math.max(0, Math.min(ClientPrefs.MAX_EXTRA_KEYS, ClientPrefs.data.extraKey)));

		for (i in 0...ClientPrefs.MAX_EXTRA_KEYS)
		{
			var col:Int = i % slotCols;
			var row = Std.int(i / slotCols);
			var val:String = getSlotValue(i);
			var slotLabel:String = Language.getPhrase('mobile_extra_slot', 'Extra Key {1}', [Std.string(i + 1)]);
			var isEnabledInHud = (i < activeExtraCount);
			var cx:Float = slotStartX + col * (slotW + slotGapX);
			var cy:Float = slotY + row * (slotH + slotGapY);
			var card = new ExtraSlotCard(cx, cy, slotW, slotH, val, slotLabel, isEnabledInHud);
			slotButtons.push(card);
			add(card);
		}

		// responsive full keyboard grid filling the workspace
		var kbTop:Float = slotY + slotRows * slotH + (slotRows - 1) * slotGapY + 12;
		var footerH = 34;
		var kbBottom:Float = sh - footerH - 6;
		var kbAvailH:Float = kbBottom - kbTop;

		var gap:Float = 5;
		var margin:Float = 18;
		var unit:Float = 99999;
		for (row in 0...WIDTH_UNITS.length)
		{
			var totalUnits:Float = 0;
			for (u in WIDTH_UNITS[row]) totalUnits += u;
			var availableW:Float = sw - margin * 2 - gap * (WIDTH_UNITS[row].length - 1);
			unit = Math.min(unit, availableW / totalUnits);
		}
		unit = Math.max(20, Math.min(62, unit));

		var maxRowWidth:Float = 0;
		for (row in 0...WIDTH_UNITS.length)
		{
			var totalUnits:Float = 0;
			for (u in WIDTH_UNITS[row]) totalUnits += u;
			maxRowWidth = Math.max(maxRowWidth, totalUnits * unit + gap * (WIDTH_UNITS[row].length - 1));
		}

		var rowGap:Float = 8;
		var maxKeyH = (kbAvailH - rowGap * (RETURN_ARRAY.length - 1)) / RETURN_ARRAY.length;
		var keyHeight = Std.int(Math.max(44, Math.min(72, maxKeyH)));
		var totalKbH:Float = keyHeight * RETURN_ARRAY.length + rowGap * (RETURN_ARRAY.length - 1);
		var startY:Float = kbTop + Math.max(0, (kbAvailH - totalKbH) * 0.5);
		var startX = (sw - maxRowWidth) * 0.5;

		for (row in 0...RETURN_ARRAY.length)
		{
			var x:Float = startX;
			var y:Float = startY + (keyHeight + rowGap) * row;
			for (col in 0...RETURN_ARRAY[row].length)
			{
				var w = Std.int(Math.round(unit * WIDTH_UNITS[row][col]));
				var ret:String = RETURN_ARRAY[row][col];
				if (ret != null && ret != '')
				{
					var disp:String = DISPLAY_ARRAY[row][col];
					var h:Int = (ret == '#+') ? (keyHeight * 2 + Std.int(rowGap)) : keyHeight;
					var cap = new KeyboardKeyCap(x, y, w, h, disp);
					keyButtons.push(cap);
					keyValues.push(ret);
					add(cap);
				}
				x += w + gap;
			}
		}

		// footer bar
		var footer = new FlxText(0, sh - footerH + 6, sw,
			Language.getPhrase('mobile_extra_footer', 'Tap SAVE & BACK or press ESC / Back to Save  |  Green = Assigned to Selected Slot'), 16);
		footer.setFormat(Paths.font('vcr.ttf'), 16, 0xFF94A3B8, CENTER);
		footer.scrollFactor.set();
		add(footer);

		refreshVisualStates();
		FlxG.mouse.visible = true;
	}

	private inline function getSlotValue(slotIdx:Int):String
	{
		var val:Dynamic = Reflect.field(ClientPrefs.data, 'extraKeyReturn' + (slotIdx + 1));
		return ClientPrefs.isValidExtraKeyName(val) ? cast(val, String) : ClientPrefs.DEFAULT_EXTRA_KEYS[slotIdx];
	}

	private function refreshVisualStates()
	{
		var curValNorm:String = mobile.TouchHitbox.normalizeExtraKeyName(getSlotValue(selectedSlot));
		var otherNorms:Map<String, Bool> = new Map();
		for (i in 0...ClientPrefs.MAX_EXTRA_KEYS)
		{
			slotButtons[i].setMainText(getSlotValue(i));
			slotButtons[i].setSelected(i == selectedSlot);
			if (i != selectedSlot)
				otherNorms.set(mobile.TouchHitbox.normalizeExtraKeyName(getSlotValue(i)), true);
		}

		for (i in 0...keyButtons.length)
		{
			var kNorm:String = mobile.TouchHitbox.normalizeExtraKeyName(keyValues[i]);
			if (kNorm == curValNorm)
				keyButtons[i].setKeyState(2); // assigned to currently selected slot (bright green)
			else if (otherNorms.exists(kNorm))
				keyButtons[i].setKeyState(1); // assigned to another slot (cyan accent border)
			else
				keyButtons[i].setKeyState(0); // unassigned
		}
	}

	private function saveAndClose()
	{
		if (isClosing) return;
		isClosing = true;
		ClientPrefs.saveSettings();
		if (onChanged != null) onChanged();
		FlxG.sound.play(Paths.sound('cancelMenu'));
		#if mobile
		mobile.MobileHaptic.vibrate(18, 115);
		#end
		close();
	}

	private function resetAllSlots()
	{
		for (i in 0...ClientPrefs.MAX_EXTRA_KEYS)
			Reflect.setField(ClientPrefs.data, 'extraKeyReturn' + (i + 1), ClientPrefs.DEFAULT_EXTRA_KEYS[i]);
		ClientPrefs.saveSettings();
		refreshVisualStates();
		if (onChanged != null) onChanged();
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.85);
		#if mobile
		mobile.MobileHaptic.vibrate(24, 140);
		#end
	}

	private function getTapPoint():FlxPoint
	{
		#if FLX_TOUCH
		for (t in FlxG.touches.justStarted())
		{
			if (t != null)
				return t.getScreenPosition(camOverlay);
		}
		#end
		if (FlxG.mouse.justPressed)
			return FlxG.mouse.getScreenPosition(camOverlay);
		return null;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (isClosing) return;

		if (inputCooldown > 0)
		{
			inputCooldown -= elapsed;
			return;
		}

		if (controls.UI_LEFT_P)
		{
			selectedSlot = (selectedSlot - 1 + ClientPrefs.MAX_EXTRA_KEYS) % ClientPrefs.MAX_EXTRA_KEYS;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			refreshVisualStates();
		}
		else if (controls.UI_RIGHT_P)
		{
			selectedSlot = (selectedSlot + 1) % ClientPrefs.MAX_EXTRA_KEYS;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			refreshVisualStates();
		}
		else if (controls.UI_UP_P || controls.UI_DOWN_P)
		{
			selectedSlot = (selectedSlot + 4) % ClientPrefs.MAX_EXTRA_KEYS;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			refreshVisualStates();
		}

		if (controls.RESET)
		{
			resetAllSlots();
			return;
		}

		if (controls.BACK || FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			saveAndClose();
			return;
		}

		var pt:FlxPoint = getTapPoint();
		if (pt != null)
		{
			var px:Float = pt.x;
			var py:Float = pt.y;
			pt.put();

			if (saveBtn != null && saveBtn.hitTest(px, py))
			{
				saveAndClose();
				return;
			}

			if (resetBtn != null && resetBtn.hitTest(px, py))
			{
				resetAllSlots();
				return;
			}

			for (i in 0...slotButtons.length)
			{
				if (slotButtons[i].hitTest(px, py))
				{
					selectedSlot = i;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.65);
					#if mobile
					mobile.MobileHaptic.vibrate(14, 95);
					#end
					refreshVisualStates();
					return;
				}
			}

			for (i in 0...keyButtons.length)
			{
				if (keyButtons[i].hitTest(px, py))
				{
					var picked:String = keyValues[i];
					Reflect.setField(ClientPrefs.data, 'extraKeyReturn' + (selectedSlot + 1), picked);
					ClientPrefs.saveSettings();
					keyButtons[i].flashTap();
					refreshVisualStates();
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.7);
					#if mobile
					mobile.MobileHaptic.vibrate(18, 120);
					#end
					if (onChanged != null) onChanged();
					return;
				}
			}
		}
	}

	override public function destroy()
	{
		super.destroy();
		if (camOverlay != null)
		{
			FlxG.cameras.remove(camOverlay, true);
			camOverlay = null;
		}
	}
}

private class ExtraSlotCard extends FlxSpriteGroup
{
	public var bx:Float;
	public var by:Float;
	public var bw:Int;
	public var bh:Int;

	private var normalBg:FlxSprite;
	private var selectedBg:FlxSprite;
	private var titleTxt:FlxText;
	private var valueTxt:FlxText;

	public function new(x:Float, y:Float, w:Int, h:Int, value:String, title:String, activeInHud:Bool)
	{
		super(x, y);
		this.bx = x;
		this.by = y;
		this.bw = w;
		this.bh = h;
		scrollFactor.set();

		normalBg = new FlxSprite(0, 0).loadGraphic(getCachedCardGraphic(w, h, 'norm_' + (activeInHud ? '1' : '0'), 0x1A2132, 0x141926, 0x33415E, 1.5, 14, activeInHud ? 0x22C55E : 0x64748B));
		normalBg.antialiasing = ClientPrefs.data.antialiasing;
		normalBg.scrollFactor.set();
		add(normalBg);

		selectedBg = new FlxSprite(0, 0).loadGraphic(getCachedCardGraphic(w, h, 'sel_' + (activeInHud ? '1' : '0'), 0x2563EB, 0x1D4ED8, 0x93C5FD, 2.5, 14, activeInHud ? 0x4ADE80 : 0xCBD5E1));
		selectedBg.antialiasing = ClientPrefs.data.antialiasing;
		selectedBg.scrollFactor.set();
		selectedBg.visible = false;
		add(selectedBg);

		titleTxt = new FlxText(10, 5, w - 20, title, 13);
		titleTxt.setFormat(Paths.font('vcr.ttf'), 13, 0xFF94A3B8, CENTER);
		titleTxt.scrollFactor.set();
		add(titleTxt);

		valueTxt = new FlxText(8, 22, w - 16, value, 22);
		valueTxt.setFormat(Paths.font('vcr.ttf'), 22, 0xFFFFFFFF, CENTER);
		valueTxt.scrollFactor.set();
		add(valueTxt);
		recenterValue();
	}

	private static function getCachedCardGraphic(w:Int, h:Int, tag:String, topCol:Int, botCol:Int, borderCol:Int, borderW:Float, radius:Float, dotCol:Int):flixel.graphics.FlxGraphic
	{
		var key = 'extra_slot_card_${tag}_${w}x${h}';
		var existing = FlxG.bitmap.get(key);
		if (existing != null) return existing;
		var bmp = drawCardBitmap(w, h, topCol, botCol, borderCol, borderW, radius, dotCol);
		var g = FlxG.bitmap.add(bmp, false, key);
		g.persist = false;
		return g;
	}

	private static function drawCardBitmap(w:Int, h:Int, topCol:Int, botCol:Int, borderCol:Int, borderW:Float, radius:Float, dotCol:Int):BitmapData
	{
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new Shape();
		var mat = new Matrix();
		mat.createGradientBox(w, h, Math.PI * 0.5, 0, 0);
		sh.graphics.beginGradientFill(GradientType.LINEAR, [topCol, botCol], [1.0, 1.0], [0, 255], mat);
		sh.graphics.drawRoundRect(1.5, 1.5, w - 3, h - 3, radius, radius);
		sh.graphics.endFill();
		sh.graphics.lineStyle(borderW, borderCol, 0.95);
		sh.graphics.drawRoundRect(1.5, 1.5, w - 3, h - 3, radius, radius);
		sh.graphics.lineStyle();
		sh.graphics.beginFill(dotCol, 0.95);
		sh.graphics.drawCircle(w - 15, 16, 4.5);
		sh.graphics.endFill();
		bmp.draw(sh);
		return bmp;
	}

	private function recenterValue()
	{
		valueTxt.y = by + 20 + Math.max(0, (bh - 24 - valueTxt.height) * 0.5);
	}

	public function setMainText(t:String)
	{
		valueTxt.text = t;
		recenterValue();
	}

	public function setSelected(sel:Bool)
	{
		normalBg.visible = !sel;
		selectedBg.visible = sel;
		titleTxt.color = sel ? 0xFFDBEAFE : 0xFF94A3B8;
	}

	public inline function hitTest(px:Float, py:Float):Bool
		return px >= bx && px <= bx + bw && py >= by && py <= by + bh;
}

private class KeyboardKeyCap extends FlxSpriteGroup
{
	public var bx:Float;
	public var by:Float;
	public var bw:Int;
	public var bh:Int;

	private var normalBg:FlxSprite;
	private var otherBg:FlxSprite;
	private var activeBg:FlxSprite;
	private var flashBg:FlxSprite;
	private var labelTxt:FlxText;
	private var flashTimer:Float = 0;

	public function new(x:Float, y:Float, w:Int, h:Int, label:String)
	{
		super(x, y);
		this.bx = x;
		this.by = y;
		this.bw = w;
		this.bh = h;
		scrollFactor.set();

		normalBg = new FlxSprite(0, 0).loadGraphic(getCachedKeyGraphic(w, h, 'norm', 0x22293B, 0x181D2B, 0x3B4968, 1.3));
		normalBg.antialiasing = ClientPrefs.data.antialiasing;
		normalBg.scrollFactor.set();
		add(normalBg);

		otherBg = new FlxSprite(0, 0).loadGraphic(getCachedKeyGraphic(w, h, 'other', 0x1E3A5F, 0x172554, 0x38BDF8, 1.8));
		otherBg.antialiasing = ClientPrefs.data.antialiasing;
		otherBg.scrollFactor.set();
		otherBg.visible = false;
		add(otherBg);

		activeBg = new FlxSprite(0, 0).loadGraphic(getCachedKeyGraphic(w, h, 'active', 0x16A34A, 0x15803D, 0x86EFAC, 2.2));
		activeBg.antialiasing = ClientPrefs.data.antialiasing;
		activeBg.scrollFactor.set();
		activeBg.visible = false;
		add(activeBg);

		flashBg = new FlxSprite(0, 0).loadGraphic(getCachedKeyGraphic(w, h, 'flash', 0xFFFFFF, 0xE2E8F0, 0xFFFFFF, 2.0));
		flashBg.antialiasing = ClientPrefs.data.antialiasing;
		flashBg.scrollFactor.set();
		flashBg.alpha = 0;
		add(flashBg);

		var isMultiLine = (label.indexOf('\n') != -1);
		var fontSize:Int = isMultiLine ? 12 : (label.length == 1 ? 20 : (label.length <= 3 ? 16 : 15));
		if (w < 44 && fontSize > 14) fontSize = 14;

		labelTxt = new FlxText(2, 0, w - 4, label, fontSize);
		labelTxt.setFormat(Paths.font('vcr.ttf'), fontSize, 0xFFF1F5F9, CENTER);
		labelTxt.y = (h - labelTxt.height) * 0.5;
		labelTxt.scrollFactor.set();
		add(labelTxt);
	}

	private static function getCachedKeyGraphic(w:Int, h:Int, tag:String, topCol:Int, botCol:Int, borderCol:Int, borderW:Float):flixel.graphics.FlxGraphic
	{
		var key = 'extra_keycap_${tag}_${w}x${h}';
		var existing = FlxG.bitmap.get(key);
		if (existing != null) return existing;
		var bmp = drawKeyBitmap(w, h, topCol, botCol, borderCol, borderW);
		var g = FlxG.bitmap.add(bmp, false, key);
		g.persist = false;
		return g;
	}

	private static function drawKeyBitmap(w:Int, h:Int, topCol:Int, botCol:Int, borderCol:Int, borderW:Float):BitmapData
	{
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new Shape();
		var mat = new Matrix();
		mat.createGradientBox(w, h, Math.PI * 0.5, 0, 0);
		sh.graphics.beginGradientFill(GradientType.LINEAR, [topCol, botCol], [1.0, 1.0], [0, 255], mat);
		sh.graphics.drawRoundRect(1, 1, w - 2, h - 2, 10, 10);
		sh.graphics.endFill();
		sh.graphics.lineStyle(borderW, borderCol, 0.92);
		sh.graphics.drawRoundRect(1, 1, w - 2, h - 2, 10, 10);
		bmp.draw(sh);
		return bmp;
	}

	public function setKeyState(state:Int)
	{
		normalBg.visible = (state == 0);
		otherBg.visible = (state == 1);
		activeBg.visible = (state == 2);
		labelTxt.color = (state == 2) ? 0xFFFFFFFF : (state == 1 ? 0xFFE0F2FE : 0xFFE2E8F0);
	}

	public function flashTap()
	{
		flashTimer = 0.16;
		flashBg.alpha = 0.55;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (flashTimer > 0)
		{
			flashTimer -= elapsed;
			flashBg.alpha = Math.max(0, (flashTimer / 0.16) * 0.55);
		}
	}

	public inline function hitTest(px:Float, py:Float):Bool
		return px >= bx && px <= bx + bw && py >= by && py <= by + bh;
}

private class ActionPillBtn extends FlxSpriteGroup
{
	public var bx:Float;
	public var by:Float;
	public var bw:Int;
	public var bh:Int;

	public function new(x:Float, y:Float, w:Int, h:Int, text:String, fillCol:Int, borderCol:Int)
	{
		super(x, y);
		this.bx = x;
		this.by = y;
		this.bw = w;
		this.bh = h;
		scrollFactor.set();

		var key = 'extra_pill_${fillCol}_${borderCol}_${w}x${h}';
		var graphic = FlxG.bitmap.get(key);
		if (graphic == null)
		{
			var bmp = new BitmapData(w, h, true, 0x00000000);
			var sh = new Shape();
			sh.graphics.beginFill(fillCol & 0x00FFFFFF, 0.92);
			sh.graphics.drawRoundRect(1.5, 1.5, w - 3, h - 3, h - 3, h - 3);
			sh.graphics.endFill();
			sh.graphics.lineStyle(1.8, borderCol & 0x00FFFFFF, 0.95);
			sh.graphics.drawRoundRect(1.5, 1.5, w - 3, h - 3, h - 3, h - 3);
			bmp.draw(sh);
			graphic = FlxG.bitmap.add(bmp, false, key);
			graphic.persist = false;
		}

		var bg = new FlxSprite(0, 0).loadGraphic(graphic);
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set();
		add(bg);

		var txt = new FlxText(6, 0, w - 12, text, 15);
		txt.setFormat(Paths.font('vcr.ttf'), 15, 0xFFFFFFFF, CENTER);
		txt.y = (h - txt.height) * 0.5;
		txt.scrollFactor.set();
		add(txt);
	}

	public inline function hitTest(px:Float, py:Float):Bool
		return px >= bx && px <= bx + bw && py >= by && py <= by + bh;
}
