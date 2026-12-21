package states.editors.modchart;

import backend.modchart.ModchartData;
import backend.modchart.ModchartData.ModchartKeyframe;
import backend.modchart.ModchartData.ModchartProject;
import backend.modchart.ModchartData.ModchartTrack;
import backend.modchart.ModchartData.ModModifierDef;
import backend.modchart.ModchartEasing;
import backend.ui.MiuixUI;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import openfl.display.BitmapData;
import openfl.display.Shape;

typedef InspectorBtn = {
	var id:String;
	var arg:String;
	var bg:FlxSprite;
	var txt:FlxText;
	var tab:Int; // 1 = always, 0 = keyframe, 1 = add mod, 2 = presets
}

class ModchartInspector extends FlxSpriteGroup
{
	public var panelX:Float = 0;
	public var panelY:Float = 0;
	public var panelW:Float = 290;
	public var panelH:Float = 410;

	public var activeTab:Int = 0; // 0=Keyframe, 1=AddMod, 2=Presets
	public var project:ModchartProject = null;
	public var selectedTrackIdx:Int = -1;
	public var selectedKfIdx:Int = -1;
	public var curBeat:Float = 0.0;
	public var snapStep:Float = 0.25;
	public var mania:Int = 3;

	public var onProjectMutated:Bool->Void = null;
	public var onTrackAdded:Int->Int->Void = null;
	public var onPresetApplied:String->Void = null;
	public var onSnapPlayheadToBeat:Float->Void = null;

	var _cam:FlxCamera;
	var _bg:FlxSprite;
	var _btns:Array<InspectorBtn> = [];

	// tab 0 (Keyframe inspector)
	var _kfTitleTxt:FlxText;
	var _kfDescTxt:FlxText;
	var _kfTargetTxt:FlxText;
	var _kfValTxt:FlxText;
	var _kfBeatTxt:FlxText;
	var _kfDurTxt:FlxText;
	var _kfEaseTxt:FlxText;
	var _sliderTrack:FlxSprite;
	var _sliderFill:FlxSprite;
	var _sliderKnob:FlxSprite;
	var _sliderDragging:Bool = false;
	var _sliderUndoPushed:Bool = false;
	var _curveBmp:BitmapData;
	var _curveSpr:FlxSprite;
	var _curveShape:Shape;
	var _lastCurveEase:String = '';

	// tab 1 (Add mod)
	var _modCategoryIdx:Int = 0;
	var _modPageOffset:Int = 0;
	var _addTargetIdx:Int = 0; // 0=all, 1=player, 2=opponent, 3+=lanes
	var _modTargetTxt:FlxText;
	var _modCatLabel:FlxText;
	var _modItemBtns:Array<InspectorBtn> = [];

	// tab 2 (Presets)
	var _presetLenBeats:Float = 16.0;
	var _presetIntensity:Float = 1.0;
	var _presetTargetIdx:Int = 0;
	var _presetMetaTxt:FlxText;

	public function new(cam:FlxCamera, x:Float, y:Float, w:Float, h:Float)
	{
		super();
		_cam = cam;
		panelX = x;
		panelY = y;
		panelW = w;
		panelH = h;
		scrollFactor.set();
		cameras = [cam];

		_bg = new FlxSprite(panelX, panelY).makeGraphic(Std.int(panelW), Std.int(panelH), 0xF713161C);
		add(_bg);

		// top tabs (white base tinted via.color in setTab)
		var tabW = Std.int((panelW - 16) / 3);
		addBtn('tab', '0', panelX + 6, panelY + 6, tabW - 2, 26, 'Keyframe', 0xFFFFFFFF, -1, 0xFFDDDDDD);
		addBtn('tab', '1', panelX + 6 + tabW, panelY + 6, tabW - 2, 26, '+ Mod', 0xFFFFFFFF, -1, 0xFFDDDDDD);
		addBtn('tab', '2', panelX + 6 + tabW * 2, panelY + 6, tabW - 2, 26, 'Presets', 0xFFFFFFFF, -1, 0xFFDDDDDD);

		buildKeyframeTab();
		buildAddModTab();
		buildPresetsTab();

		setTab(0);
	}

	function addBtn(id:String, arg:String, x:Float, y:Float, w:Int, h:Int, label:String, col:Int, tab:Int, borderCol:Int = 0xFF2E3542):InspectorBtn
	{
		var bg = MiuixUI.makeRoundedSprite(x, y, w, h, col, 6, borderCol, 1, _cam);
		var tx = MiuixUI.makeText(x + 2, y + Math.max(2, (h - 15) * 0.5), w - 4, label, 11, 0xFFEAECEF, true, CENTER, _cam);
		add(bg);
		add(tx);
		var b:InspectorBtn = {id: id, arg: arg, bg: bg, txt: tx, tab: tab};
		_btns.push(b);
		return b;
	}

	function buildKeyframeTab()
	{
		var x0:Float = panelX + 10;
		var w0:Float = panelW - 20;
		var y:Float = panelY + 40;

		_kfTitleTxt = MiuixUI.makeText(x0, y, w0, 'No Track Selected', 14, 0xFFF8FAFC, true, LEFT, _cam);
		add(_kfTitleTxt);
		y += 20;

		_kfDescTxt = MiuixUI.makeText(x0, y, w0, 'Add a modifier in + Mod or load a preset.', 10, 0xFF8B949E, false, LEFT, _cam);
		add(_kfDescTxt);
		y += 28;

		// target switcher
		_kfTargetTxt = MiuixUI.makeText(x0, y + 4, 120, 'Target: All', 11, 0xFFC9D1D9, true, LEFT, _cam);
		add(_kfTargetTxt);
		addBtn('kfTargetPrev', '', x0 + w0 - 74, y, 34, 22, '<', 0xFF20252E, 0);
		addBtn('kfTargetNext', '', x0 + w0 - 36, y, 34, 22, '>', 0xFF20252E, 0);
		y += 28;

		// value section + slider
		_kfValTxt = MiuixUI.makeText(x0, y, w0, 'Value: 0', 12, 0xFF60A5FA, true, LEFT, _cam);
		add(_kfValTxt);
		y += 18;

		_sliderTrack = MiuixUI.makeRoundedSprite(x0, y + 4, Std.int(w0), 10, 0xFF1C2128, 5, 0xFF30363D, 1, _cam);
		_sliderFill = new FlxSprite(x0, y + 4).makeGraphic(1, 10, 0xFF3B82F6);
		_sliderKnob = MiuixUI.makeRoundedSprite(x0, y, 14, 18, 0xFFF0F6FC, 6, 0xFF3B82F6, 1.5, _cam);
		add(_sliderTrack);
		add(_sliderFill);
		add(_sliderKnob);
		y += 24;

		var bw = Std.int((w0 - 20) / 6);
		addBtn('valDelta', '-5', x0, y, bw, 22, '--', 0xFF20252E, 0);
		addBtn('valDelta', '-1', x0 + (bw + 4), y, bw, 22, '-', 0xFF20252E, 0);
		addBtn('valReset', '0', x0 + (bw + 4) * 2, y, bw, 22, 'Def', 0xFF262C36, 0);
		addBtn('valInvert', '', x0 + (bw + 4) * 3, y, bw, 22, '+/-', 0xFF262C36, 0);
		addBtn('valDelta', '1', x0 + (bw + 4) * 4, y, bw, 22, '+', 0xFF20252E, 0);
		addBtn('valDelta', '5', x0 + (bw + 4) * 5, y, bw, 22, '++', 0xFF20252E, 0);
		y += 30;

		// beat & duration steppers
		_kfBeatTxt = MiuixUI.makeText(x0, y + 4, 130, 'Beat: 0.00', 11, 0xFFE2E8F0, true, LEFT, _cam);
		add(_kfBeatTxt);
		addBtn('beatDelta', '-1', x0 + w0 - 74, y, 34, 22, '-S', 0xFF20252E, 0);
		addBtn('beatDelta', '1', x0 + w0 - 36, y, 34, 22, '+S', 0xFF20252E, 0);
		y += 28;

		_kfDurTxt = MiuixUI.makeText(x0, y + 4, 130, 'Duration: 1.00b', 11, 0xFFE2E8F0, true, LEFT, _cam);
		add(_kfDurTxt);
		addBtn('durDelta', '-1', x0 + w0 - 112, y, 34, 22, '-', 0xFF20252E, 0);
		addBtn('durZero', '0', x0 + w0 - 74, y, 34, 22, '0', 0xFF262C36, 0);
		addBtn('durDelta', '1', x0 + w0 - 36, y, 34, 22, '+', 0xFF20252E, 0);
		y += 30;

		// easing selector + visual curve preview
		_kfEaseTxt = MiuixUI.makeText(x0, y + 4, 175, 'Ease: quadOut', 11, 0xFFE5C07B, true, LEFT, _cam);
		add(_kfEaseTxt);
		addBtn('easeStep', '-1', x0 + w0 - 74, y, 34, 22, '<', 0xFF20252E, 0);
		addBtn('easeStep', '1', x0 + w0 - 36, y, 34, 22, '>', 0xFF20252E, 0);
		y += 26;

		var curveW = Std.int(w0);
		var curveH = 64;
		_curveShape = new Shape();
		_curveBmp = new BitmapData(curveW, curveH, true, 0xFF0D1016);
		_curveSpr = new FlxSprite(x0, y).loadGraphic(_curveBmp);
		add(_curveSpr);
		y += curveH + 8;

		// quick easing buttons
		var quickEases:Array<String> = ['linear', 'instant', 'quadOut', 'expoOut', 'sineInOut', 'backOut', 'elasticOut', 'bounceOut'];
		var qW = Std.int((w0 - 12) / 4);
		for (i in 0...quickEases.length)
		{
			var col:Int = i % 4;
			var row = Math.floor(i / 4);
			var shortLbl:String = quickEases[i].length > 7 ? quickEases[i].substr(0, 7) : quickEases[i];
			addBtn('easePick', quickEases[i], x0 + col * (qW + 4), y + row * 24, qW, 20, shortLbl, 0xFF1C2028, 0);
		}
	}

	function buildAddModTab()
	{
		var x0:Float = panelX + 10;
		var w0:Float = panelW - 20;
		var y:Float = panelY + 40;

		// category bar
		addBtn('catStep', '-1', x0, y, 30, 24, '<', 0xFF20252E, 1);
		_modCatLabel = MiuixUI.makeText(x0 + 34, y + 4, w0 - 68, 'Strums', 12, 0xFFEAECEF, true, CENTER, _cam);
		add(_modCatLabel);
		addBtn('catStep', '1', x0 + w0 - 30, y, 30, 24, '>', 0xFF20252E, 1);
		y += 30;

		// target selector for new tracks
		_modTargetTxt = MiuixUI.makeText(x0, y + 4, w0 - 78, 'Target: All', 11, 0xFFC9D1D9, true, LEFT, _cam);
		add(_modTargetTxt);
		addBtn('addTgt', '-1', x0 + w0 - 74, y, 34, 22, '<', 0xFF20252E, 1);
		addBtn('addTgt', '1', x0 + w0 - 36, y, 34, 22, '>', 0xFF20252E, 1);
		y += 28;

		// dynamically fit clickable modifier slots + page up/down inside panelH so mobile never spills onto timeline
		var slotH:Int = #if mobile 28 #else 26 #end;
		var slotGap = 4;
		var pageBtnH:Int = #if mobile 28 #else 24 #end;
		var availH:Float = (panelY + panelH - pageBtnH - 10) - y;
		var slotCount = Std.int(Math.max(4, Math.min(9, Math.floor(availH / (slotH + slotGap)))));
		for (i in 0...slotCount)
		{
			var b = addBtn('addModSlot', Std.string(i), x0, y + i * (slotH + slotGap), Std.int(w0), slotH, '', 0xFF1A1E26, 1);
			b.txt.alignment = LEFT;
			b.txt.x += 8;
			b.txt.fieldWidth -= 12;
			_modItemBtns.push(b);
		}
		var pageY:Float = y + slotCount * (slotH + slotGap) + 2;
		addBtn('modPage', '-1', x0, pageY, Std.int(w0 * 0.5 - 3), pageBtnH, 'Prev', 0xFF20252E, 1);
		addBtn('modPage', '1', x0 + w0 * 0.5 + 3, pageY, Std.int(w0 * 0.5 - 3), pageBtnH, 'Next', 0xFF20252E, 1);
	}

	function buildPresetsTab()
	{
		var x0:Float = panelX + 10;
		var w0:Float = panelW - 20;
		var y:Float = panelY + 40;

		_presetMetaTxt = MiuixUI.makeText(x0, y, w0, 'Target: All | 16b | 1.0x', 11, 0xFF8B949E, true, LEFT, _cam);
		add(_presetMetaTxt);
		y += 20;

		var cw = Std.int((w0 - 8) / 3);
		addBtn('presetTgt', '', x0, y, cw, 24, 'Target', 0xFF20252E, 2);
		addBtn('presetLen', '', x0 + cw + 4, y, cw, 24, 'Len: 16b', 0xFF20252E, 2);
		addBtn('presetInt', '', x0 + (cw + 4) * 2, y, cw, 24, 'Int: 1.0x', 0xFF20252E, 2);
		y += 32;

		var presets:Array<{id:String, label:String, col:Int, bdr:Int}> = [
			{id: 'beatBounce', label: 'Beat Hit', col: 0xFF1C212A, bdr: 0xFF2E3542},
			{id: 'drunkWave', label: 'Sway', col: 0xFF1C212A, bdr: 0xFF2E3542},
			{id: 'chaosDrop', label: 'Drop', col: 0xFF1C212A, bdr: 0xFF2E3542},
			{id: 'strumSwap', label: 'Side Swap', col: 0xFF1C212A, bdr: 0xFF2E3542},
			{id: 'reverseWave', label: 'Upside Down', col: 0xFF1C212A, bdr: 0xFF2E3542},
			{id: 'orbit3D', label: 'Orbit', col: 0xFF1C212A, bdr: 0xFF2E3542},
			{id: 'spin360', label: 'Spin', col: 0xFF1C212A, bdr: 0xFF2E3542},
			{id: 'tornadoChaos', label: 'Weave', col: 0xFF1C212A, bdr: 0xFF2E3542},
			{id: 'clearAll', label: 'Clear All', col: 0xFF431C21, bdr: 0xFF6B2D35}
		];

		for (p in presets)
		{
			addBtn('applyPreset', p.id, x0, y, Std.int(w0), 28, p.label, p.col, 2, p.bdr);
			y += 32;
		}
	}

	public function setTab(t:Int)
	{
		activeTab = t;
		for (b in _btns)
		{
			if (b.tab == -1)
			{
				var isActive = (Std.parseInt(b.arg) == activeTab);
				b.bg.color = isActive ? 0xFF2F6FE4 : 0xFF20252E;
				b.bg.alpha = 1.0;
				b.txt.color = isActive ? 0xFFFFFFFF : 0xFFB0B8C5;
			}
			else
			{
				var show = (b.tab == activeTab);
				b.bg.visible = show;
				b.txt.visible = show;
			}
		}

		// tab 0 elements
		var s0 = (activeTab == 0);
		_kfTitleTxt.visible = s0;
		_kfDescTxt.visible = s0;
		_kfTargetTxt.visible = s0;
		_kfValTxt.visible = s0;
		_kfBeatTxt.visible = s0;
		_kfDurTxt.visible = s0;
		_kfEaseTxt.visible = s0;
		_sliderTrack.visible = s0;
		_sliderFill.visible = s0;
		_sliderKnob.visible = s0;
		_curveSpr.visible = s0;

		// tab 1 elements
		var s1 = (activeTab == 1);
		_modCatLabel.visible = s1;
		_modTargetTxt.visible = s1;

		// tab 2 elements
		_presetMetaTxt.visible = (activeTab == 2);

		refreshUI();
	}

	function getAvailableTargets():Array<String>
	{
		var out:Array<String> = ['all', 'player', 'opponent'];
		var cols:Int = mania + 1;
		for (i in 0...cols) out.push('p:' + i);
		for (i in 0...cols) out.push('o:' + i);
		return out;
	}

	public function refreshUI()
	{
		if (activeTab == 0)
			refreshKeyframeTab();
		else if (activeTab == 1)
			refreshAddModTab();
		else if (activeTab == 2)
			refreshPresetsTab();
	}

	function getSelectedTrack():ModchartTrack
	{
		if (project == null || selectedTrackIdx < 0 || selectedTrackIdx >= project.tracks.length) return null;
		return project.tracks[selectedTrackIdx];
	}

	function getSelectedKf():ModchartKeyframe
	{
		var tr = getSelectedTrack();
		if (tr == null || selectedKfIdx < 0 || selectedKfIdx >= tr.keyframes.length) return null;
		return tr.keyframes[selectedKfIdx];
	}

	function refreshKeyframeTab()
	{
		var tr = getSelectedTrack();
		if (tr == null)
		{
			_kfTitleTxt.text = 'No Track Selected';
			_kfDescTxt.text = 'Select a modifier in + Mod or pick a preset.';
			_kfTargetTxt.text = 'Target: -';
			_kfValTxt.text = 'Value: -';
			_kfBeatTxt.text = 'Beat: -';
			_kfDurTxt.text = 'Duration: -';
			_kfEaseTxt.text = 'Ease: -';
			drawEaseCurve('quadOut');
			return;
		}

		var def = ModchartData.getDef(tr.mod);
		_kfTitleTxt.text = (def != null ? def.name : tr.mod);
		_kfDescTxt.text = (def != null ? def.description : '');
		_kfTargetTxt.text = 'Target: ' + ModchartData.targetLabel(tr.target);

		var kf = getSelectedKf();
		if (kf == null)
		{
			var liveVal:Float = ModchartEasing.evaluateTrack(tr, curBeat, ModchartData.getDefaultValue(tr.mod));
			_kfValTxt.text = 'Live: ' + (Math.round(liveVal * 1000) / 1000) + (def != null ? (' ' + def.unit) : '') + ' (Press K/+Key)';
			_kfBeatTxt.text = 'Beat: ' + (Math.round(curBeat * 100) / 100);
			_kfDurTxt.text = 'Duration: -';
			_kfEaseTxt.text = 'Ease: quadOut';
			updateSliderVisual(liveVal, def);
			drawEaseCurve('quadOut');
		}
		else
		{
			_kfValTxt.text = 'Value: ' + (Math.round(kf.value * 1000) / 1000) + (def != null ? (' ' + def.unit) : '');
			_kfBeatTxt.text = 'Beat: ' + (Math.round(kf.beat * 1000) / 1000);
			_kfDurTxt.text = 'Duration: ' + (Math.round(kf.duration * 1000) / 1000) + 'b';
			_kfEaseTxt.text = 'Ease: ' + kf.ease;
			updateSliderVisual(kf.value, def);
			drawEaseCurve(kf.ease);
		}
	}

	function updateSliderVisual(val:Float, def:ModModifierDef)
	{
		var minV:Float = def != null ? def.minValue : -100;
		var maxV:Float = def != null ? def.maxValue : 100;
		var t:Float = (maxV > minV) ? Math.max(0.0, Math.min(1.0, (val - minV) / (maxV - minV))) : 0.5;
		var w:Float = _sliderTrack.width;
		_sliderFill.setGraphicSize(Std.int(Math.max(1, w * t)), 10);
		_sliderFill.updateHitbox();
		_sliderKnob.x = _sliderTrack.x + w * t - _sliderKnob.width * 0.5;
	}

	function drawEaseCurve(easeName:String)
	{
		if (easeName == _lastCurveEase) return;
		_lastCurveEase = easeName;
		var w:Int = _curveBmp.width;
		var h:Int = _curveBmp.height;
		var g = _curveShape.graphics;
		g.clear();

		g.beginFill(0x0D1016, 1.0);
		g.drawRoundRect(0, 0, w, h, 6, 6);
		g.endFill();

		// reference grid
		g.lineStyle(1, 0x222732, 1.0);
		g.moveTo(8, h - 12);
		g.lineTo(w - 8, h - 12);
		g.moveTo(8, 12);
		g.lineTo(w - 8, 12);
		g.moveTo(8, h - 12);
		g.lineTo(w - 8, 12);

		// curve stroke
		g.lineStyle(2.0, 0x4F90FF, 1.0);
		var steps = 48;
		for (i in 0...(steps + 1))
		{
			var t = i / steps;
			var ev:Float = ModchartEasing.evaluate(easeName, t);
			var cx:Float = 8 + (w - 16) * t;
			var cy:Float = (h - 12) - ev * (h - 24);
			cy = Math.max(3, Math.min(h - 3, cy));
			if (i == 0) g.moveTo(cx, cy);
			else g.lineTo(cx, cy);
		}

		_curveBmp.fillRect(_curveBmp.rect, 0x00000000);
		_curveBmp.draw(_curveShape);
		_curveSpr.dirty = true;
	}

	function refreshAddModTab()
	{
		var cat:String = ModchartData.CATEGORIES[_modCategoryIdx];
		_modCatLabel.text = cat;
		var targets = getAvailableTargets();
		if (_addTargetIdx >= targets.length) _addTargetIdx = 0;
		_modTargetTxt.text = 'Target: ' + ModchartData.targetLabel(targets[_addTargetIdx]);

		var items = ModchartData.getByCategory(cat);
		var maxOff = Std.int(Math.max(0, items.length - _modItemBtns.length));
		if (_modPageOffset > maxOff) _modPageOffset = maxOff;
		if (_modPageOffset < 0) _modPageOffset = 0;

		for (i in 0..._modItemBtns.length)
		{
			var b = _modItemBtns[i];
			var idx:Int = _modPageOffset + i;
			if (idx < items.length)
			{
				var def = items[idx];
				b.bg.visible = true;
				b.txt.visible = true;
				b.arg = def.id;
				b.txt.text = '+ ' + def.name;
			}
			else
			{
				b.bg.visible = false;
				b.txt.visible = false;
				b.arg = '';
			}
		}
	}

	function refreshPresetsTab()
	{
		var tgts:Array<String> = ['all', 'player', 'opponent'];
		var tStr:String = tgts[_presetTargetIdx % tgts.length];
		_presetMetaTxt.text = 'At Beat ' + (Math.round(curBeat * 10) / 10) + '  |  ' + ModchartData.targetLabel(tStr) + '  |  ' + Std.int(_presetLenBeats) + 'b  |  ' + _presetIntensity + 'x';
		for (b in _btns)
		{
			if (b.id == 'presetTgt') b.txt.text = ModchartData.targetLabel(tStr);
			else if (b.id == 'presetLen') b.txt.text = 'Len: ' + Std.int(_presetLenBeats) + 'b';
			else if (b.id == 'presetInt') b.txt.text = 'Int: ' + _presetIntensity + 'x';
		}
	}

	public function isPointerOver(px:Float, py:Float):Bool
	{
		return visible && px >= panelX && px <= panelX + panelW && py >= panelY && py <= panelY + panelH;
	}

	public function handleInput():Bool
	{
		if (!visible) return false;
		var pt = MiuixUI.getPointerPos(_cam);

		// slider dragging on keyframe tab
		if (_sliderDragging)
		{
			if (!MiuixUI.isPointerPressed())
			{
				_sliderDragging = false;
				_sliderUndoPushed = false;
				return true;
			}
			var tr = getSelectedTrack();
			if (tr != null && !tr.locked)
			{
				var def = ModchartData.getDef(tr.mod);
				var minV:Float = def != null ? def.minValue : -100;
				var maxV:Float = def != null ? def.maxValue : 100;
				var stepV:Float = (def != null && def.step > 0) ? def.step : 0.05;
				var frac = Math.max(0.0, Math.min(1.0, (pt.x - _sliderTrack.x) / Math.max(1.0, _sliderTrack.width)));
				var rawVal:Float = minV + (maxV - minV) * frac;
				var snappedVal:Float = Math.round(rawVal / stepV) * stepV;
				applyValueToSelectedOrInsert(snappedVal);
			}
			return true;
		}

		if (!isPointerOver(pt.x, pt.y)) return false;

		// mouse wheel scrolling on +Mod tab
		var wheel:Int = MiuixUI.getPointerWheel();
		if (wheel != 0 && activeTab == 1)
		{
			_modPageOffset += (wheel > 0 ? -2 : 2);
			refreshAddModTab();
			return true;
		}

		if (!MiuixUI.isPointerJustPressed()) return false;

		var padY:Float = #if mobile 18.0 #else 12.0 #end;
		if (activeTab == 0 && pt.x >= _sliderTrack.x - 12 && pt.x <= _sliderTrack.x + _sliderTrack.width + 12
			&& pt.y >= _sliderTrack.y - padY && pt.y <= _sliderTrack.y + _sliderTrack.height + padY)
		{
			_sliderDragging = true;
			_sliderUndoPushed = false;
			return true;
		}

		for (b in _btns)
		{
			if (!b.bg.visible) continue;
			if (hitRect(b.bg, pt.x, pt.y))
			{
				handleButton(b.id, b.arg);
				return true;
			}
		}

		return true;
	}

	function applyValueToSelectedOrInsert(newVal:Float)
	{
		var tr = getSelectedTrack();
		if (tr == null || tr.locked) return;
		if (!_sliderUndoPushed)
		{
			if (onProjectMutated != null) onProjectMutated(true);
			_sliderUndoPushed = true;
		}
		var snappedBeat:Float = (snapStep > 0.0001) ? Math.max(0.0, Math.round(curBeat / snapStep) * snapStep) : Math.max(0.0, Math.round(curBeat * 100.0) / 100.0);
		var kf = getSelectedKf();
		if (kf == null || Math.abs(kf.beat - snappedBeat) > 0.02)
		{
			kf = ModchartData.upsertKeyframe(tr, snappedBeat, newVal, 0.0, 'quadOut');
			selectedKfIdx = tr.keyframes.indexOf(kf);
			if (onSnapPlayheadToBeat != null) onSnapPlayheadToBeat(kf.beat);
		}
		else
		{
			kf.value = Math.round(newVal * 10000.0) / 10000.0;
			if (onSnapPlayheadToBeat != null) onSnapPlayheadToBeat(kf.beat);
		}
		if (onProjectMutated != null) onProjectMutated(false);
		refreshUI();
	}

	function handleButton(id:String, arg:String)
	{
		switch (id)
		{
			case 'tab':
				setTab(Std.parseInt(arg));

			case 'kfTargetPrev', 'kfTargetNext':
				var tr = getSelectedTrack();
				if (tr != null && !tr.locked)
				{
					var def = ModchartData.getDef(tr.mod);
					if (def != null && !def.perLane) return;
					var tgts = getAvailableTargets();
					var idx:Int = tgts.indexOf(tr.target);
					if (idx < 0) idx = 0;
					idx = (idx + (id == 'kfTargetNext' ? 1 : tgts.length - 1)) % tgts.length;
					if (onProjectMutated != null) onProjectMutated(true);
					tr.target = tgts[idx];
					if (onProjectMutated != null) onProjectMutated(false);
					refreshUI();
				}

			case 'valDelta':
				var tr = getSelectedTrack();
				if (tr != null && !tr.locked)
				{
					var def = ModchartData.getDef(tr.mod);
					var mult:Float = Std.parseFloat(arg);
					var step:Float = (def != null ? def.step : 1.0) * mult;
					var kf = getSelectedKf();
					var baseV:Float = kf != null ? kf.value : ModchartEasing.evaluateTrack(tr, curBeat, ModchartData.getDefaultValue(tr.mod));
					_sliderUndoPushed = false;
					applyValueToSelectedOrInsert(baseV + step);
				}

			case 'valReset':
				var tr = getSelectedTrack();
				if (tr != null && !tr.locked)
				{
					_sliderUndoPushed = false;
					applyValueToSelectedOrInsert(ModchartData.getDefaultValue(tr.mod));
				}

			case 'valInvert':
				var tr = getSelectedTrack();
				if (tr != null && !tr.locked)
				{
					var kf = getSelectedKf();
					if (kf != null)
					{
						_sliderUndoPushed = false;
						applyValueToSelectedOrInsert(-kf.value);
					}
				}

			case 'beatDelta':
				var tr = getSelectedTrack();
				var kf = getSelectedKf();
				if (tr != null && !tr.locked && kf != null)
				{
					var step:Float = snapStep > 0 ? snapStep : 0.25;
					if (onProjectMutated != null) onProjectMutated(true);
					kf.beat = Math.max(0.0, kf.beat + Std.parseFloat(arg) * step);
					ModchartData.sortKeyframes(tr);
					selectedKfIdx = tr.keyframes.indexOf(kf);
					if (onProjectMutated != null) onProjectMutated(false);
					refreshUI();
				}

			case 'durDelta':
				var tr = getSelectedTrack();
				var kf = getSelectedKf();
				if (tr != null && !tr.locked && kf != null)
				{
					var step:Float = snapStep > 0 ? snapStep : 0.25;
					if (onProjectMutated != null) onProjectMutated(true);
					kf.duration = Math.max(0.0, kf.duration + Std.parseFloat(arg) * step);
					if (onProjectMutated != null) onProjectMutated(false);
					refreshUI();
				}

			case 'durZero':
				var tr = getSelectedTrack();
				var kf = getSelectedKf();
				if (tr != null && !tr.locked && kf != null)
				{
					if (onProjectMutated != null) onProjectMutated(true);
					kf.duration = 0.0;
					if (onProjectMutated != null) onProjectMutated(false);
					refreshUI();
				}

			case 'easeStep':
				var tr = getSelectedTrack();
				var kf = getSelectedKf();
				if (tr != null && !tr.locked && kf != null)
				{
					var list = ModchartEasing.EASE_LIST;
					var idx:Int = list.indexOf(kf.ease);
					if (idx < 0) idx = 0;
					idx = (idx + Std.parseInt(arg) + list.length) % list.length;
					if (onProjectMutated != null) onProjectMutated(true);
					kf.ease = list[idx];
					if (onProjectMutated != null) onProjectMutated(false);
					refreshUI();
				}

			case 'easePick':
				var tr = getSelectedTrack();
				var kf = getSelectedKf();
				if (tr != null && !tr.locked && kf != null)
				{
					if (onProjectMutated != null) onProjectMutated(true);
					kf.ease = arg;
					if (onProjectMutated != null) onProjectMutated(false);
					refreshUI();
				}

			case 'catStep':
				var n:Int = ModchartData.CATEGORIES.length;
				_modCategoryIdx = (_modCategoryIdx + Std.parseInt(arg) + n) % n;
				_modPageOffset = 0;
				refreshAddModTab();

			case 'addTgt':
				var tgts = getAvailableTargets();
				_addTargetIdx = (_addTargetIdx + Std.parseInt(arg) + tgts.length) % tgts.length;
				refreshAddModTab();

			case 'modPage':
				_modPageOffset += Std.parseInt(arg) * 4;
				refreshAddModTab();

			case 'addModSlot':
				if (project != null && arg != null && arg.length > 0)
				{
					if (onProjectMutated != null) onProjectMutated(true);
					var tgts = getAvailableTargets();
					var tgt:String = tgts[_addTargetIdx % tgts.length];
					var tr = ModchartData.findOrCreateTrack(project, arg, tgt);
					var tIdx:Int = project.tracks.indexOf(tr);
					var defVal:Float = ModchartData.getDefaultValue(arg);
					var sBeat:Float = (snapStep > 0.0001) ? Math.max(0.0, Math.round(curBeat / snapStep) * snapStep) : Math.max(0.0, Math.round(curBeat * 100.0) / 100.0);
					var kf = ModchartData.upsertKeyframe(tr, sBeat, defVal, 0.0, 'quadOut');
					var kIdx:Int = tr.keyframes.indexOf(kf);
					selectedTrackIdx = tIdx;
					selectedKfIdx = kIdx;
					if (onTrackAdded != null) onTrackAdded(tIdx, kIdx);
					setTab(0);
				}

			case 'presetTgt':
				_presetTargetIdx = (_presetTargetIdx + 1) % 3;
				refreshPresetsTab();

			case 'presetLen':
				var lens:Array<Float> = [4.0, 8.0, 16.0, 32.0];
				var idx:Int = lens.indexOf(_presetLenBeats);
				_presetLenBeats = lens[(idx + 1) % lens.length];
				refreshPresetsTab();

			case 'presetInt':
				var ints:Array<Float> = [0.5, 1.0, 1.5, 2.0];
				var idx:Int = ints.indexOf(_presetIntensity);
				_presetIntensity = ints[(idx + 1) % ints.length];
				refreshPresetsTab();

			case 'applyPreset':
				if (project != null)
				{
					if (onProjectMutated != null) onProjectMutated(true);
					if (arg == 'clearAll')
					{
						project.tracks = [];
						selectedTrackIdx = -1;
						selectedKfIdx = -1;
						if (onPresetApplied != null) onPresetApplied('Cleared all tracks');
						refreshUI();
						return;
					}
					var tgts:Array<String> = ['all', 'player', 'opponent'];
					var tgt:String = tgts[_presetTargetIdx % tgts.length];
					var sBeat:Float = (snapStep > 0.0001) ? Math.max(0.0, Math.round(curBeat / snapStep) * snapStep) : Math.max(0.0, Math.round(curBeat * 100.0) / 100.0);
					ModchartData.applyPresetMacro(project, arg, sBeat, _presetLenBeats, _presetIntensity, tgt);
					if (onPresetApplied != null) onPresetApplied(arg);
					refreshUI();
				}
		}
	}

	static inline function hitRect(spr:FlxSprite, px:Float, py:Float):Bool
	{
		return spr != null && spr.visible && px >= spr.x && px <= spr.x + spr.width && py >= spr.y && py <= spr.y + spr.height;
	}

	override public function destroy()
	{
		if (_curveBmp != null)
		{
			_curveBmp.dispose();
			_curveBmp = null;
		}
		_curveShape = null;
		super.destroy();
	}
}
