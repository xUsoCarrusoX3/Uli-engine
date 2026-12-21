package states.editors.modchart;

import backend.modchart.ModchartData;
import backend.modchart.ModchartData.ModchartKeyframe;
import backend.modchart.ModchartData.ModchartProject;
import backend.modchart.ModchartData.ModchartTrack;
import backend.modchart.ModchartEasing;
import backend.ui.MiuixUI;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.geom.Matrix;

typedef TimelineButton = {
	var id:String;
	var bg:FlxSprite;
	var txt:FlxText;
}

typedef TrackRowUI = {
	var bg:FlxSprite;
	var colorBar:FlxSprite;
	var labelTxt:FlxText;
	var targetTxt:FlxText;
	var muteBtn:FlxSprite;
	var muteTxt:FlxText;
	var lockBtn:FlxSprite;
	var lockTxt:FlxText;
	var delBtn:FlxSprite;
	var delTxt:FlxText;
}

class ModchartTimeline extends FlxSpriteGroup
{
	public static final SNAP_STEPS:Array<Float> = [1.0, 0.5, 0.25, 0.125, 0.0625, 0.0];
	public static final SNAP_LABELS:Array<String> = ['1/1', '1/2', '1/4', '1/8', '1/16', 'Off'];

	public var panelX:Float = 0;
	public var panelY:Float = 0;
	public var panelW:Float = 1280;
	public var panelH:Float = 272;

	public var headerW:Float = #if mobile 230 #else 218 #end;
	public var toolbarH:Float = #if mobile 40 #else 34 #end;
	public var rulerH:Float = #if mobile 28 #else 24 #end;
	public var rowH:Float = #if mobile 36 #else 28 #end;
	public var visibleRows:Int = 6;
	var _scrollBarW:Int = #if mobile 20 #else 14 #end;

	public var project:ModchartProject = null;
	public var curBeat:Float = 0.0;
	public var totalBeats:Float = 256.0;
	public var bpm:Float = 120.0;
	public var isPlaying:Bool = false;

	public var viewStartBeat:Float = 0.0;
	public var pixelsPerBeat:Float = 46.0;
	public var snapIndex:Int = 2; // default 1/4 beat (16th note)
	public var trackScroll:Int = 0;

	public var loopEnabled:Bool = false;
	public var loopStartBeat:Float = 0.0;
	public var loopEndBeat:Float = 16.0;

	public var selectedTrackIdx:Int = -1;
	public var selectedKfIdx:Int = -1;
	var _clipboardKf:ModchartKeyframe = null;

	// callbacks into ModchartEditorState
	public var onTogglePlay:Void->Void = null;
	public var onSeekBeat:Float->Void = null;
	public var onSelectionChanged:Int->Int->Void = null;
	public var onBeforeMutate:Void->Void = null;
	public var onProjectMutated:Bool->Void = null; // bool = pushUndo
	public var onRequestAddTrack:Void->Void = null;

	inline function notifyMutated(pushUndo:Bool, beforeMutation:Bool)
	{
		if (beforeMutation)
		{
			if (pushUndo && onBeforeMutate != null) onBeforeMutate();
		}
		else if (onProjectMutated != null)
		{
			onProjectMutated(false);
		}
	}

	var _cam:FlxCamera;
	var _bg:FlxSprite;
	var _toolbarBg:FlxSprite;
	var _statusTxt:FlxText;
	var _tracksHdrTxt:FlxText;
	var _hdrUpBtn:FlxSprite;
	var _hdrDnBtn:FlxSprite;
	var _btns:Array<TimelineButton> = [];
	var _rowUIs:Array<TrackRowUI> = [];

	// hardware-backed canvas for the musical ruler + curves + keyframes + playhead + vertical scrollbar
	var _canvasX:Float = 0;
	var _canvasY:Float = 0;
	var _canvasW:Int = 1064;
	var _canvasH:Int = 238;
	var _canvasSpr:FlxSprite;
	var _canvasBmp:BitmapData;
	var _shape:Shape;
	var _canvasDirty:Bool = true;
	var _rulerLabels:Array<FlxText> = [];

	// drag state
	var _dragMode:String = ''; // 'scrub' | 'kfMove' | 'kfDur' | 'pan' | 'vscroll' | 'hdrSwipe'
	var _dragStartX:Float = 0;
	var _dragStartY:Float = 0;
	var _dragOrigVal:Float = 0;
	var _dragUndoPushed:Bool = false;
	var _lastEmptyClickTime:Float = 0;
	var _lastEmptyClickTrack:Int = -1;
	var _lastEmptyClickBeat:Float = -999;

	public inline function isDragging():Bool
		return _dragMode.length > 0;

	public function ensureTrackVisible(tIdx:Int)
	{
		if (project == null || project.tracks == null || tIdx < 0 || tIdx >= project.tracks.length) return;
		if (tIdx < trackScroll)
			trackScroll = tIdx;
		else if (tIdx >= trackScroll + visibleRows)
			trackScroll = tIdx - visibleRows + 1;
		var maxScroll = Std.int(Math.max(0, project.tracks.length - visibleRows));
		if (trackScroll > maxScroll) trackScroll = maxScroll;
		if (trackScroll < 0) trackScroll = 0;
		markDirty();
	}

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

		visibleRows = Std.int(Math.max(4, Math.floor((panelH - toolbarH - rulerH - 6) / rowH)));
		_canvasX = panelX + headerW;
		_canvasY = panelY + toolbarH;
		_canvasW = Std.int(Math.max(200, panelW - headerW));
		_canvasH = Std.int(Math.max(120, panelH - toolbarH));

		_bg = new FlxSprite(panelX, panelY).makeGraphic(Std.int(panelW), Std.int(panelH), 0xF7101318);
		add(_bg);

		_toolbarBg = new FlxSprite(panelX, panelY).makeGraphic(Std.int(panelW), Std.int(toolbarH), 0xFF161A22);
		add(_toolbarBg);

		buildToolbar();
		buildTrackRows();

		_shape = new Shape();
		_canvasBmp = new BitmapData(_canvasW, _canvasH, true, 0x00000000);
		_canvasSpr = new FlxSprite(_canvasX, _canvasY).loadGraphic(_canvasBmp);
		_canvasSpr.scrollFactor.set();
		add(_canvasSpr);

		for (_ in 0...22)
		{
			var rt = MiuixUI.makeText(_canvasX, _canvasY + 4, 48, '', 10, 0xFF8FA3C7, true, LEFT, cam);
			rt.visible = false;
			add(rt);
			_rulerLabels.push(rt);
		}
	}

	function buildToolbar()
	{
		var isMob:Bool = #if mobile true #else false #end;
		var bx:Float = panelX + 8;
		var btnH:Int = isMob ? 30 : 24;
		var by:Float = panelY + Math.floor((toolbarH - btnH) * 0.5);
		var fSize:Int = isMob ? 12 : 11;
		var specs:Array<{id:String, label:String, w:Int, col:Int, bdr:Int}> = [
			{id: 'play', label: 'Play', w: isMob ? 64 : 56, col: 0xFFFFFFFF, bdr: 0xFFDDDDDD},
			{id: 'stop', label: '|<', w: isMob ? 42 : 34, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'snap', label: 'Snap 1/4', w: isMob ? 80 : 72, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'loop', label: 'Loop', w: isMob ? 74 : 62, col: 0xFFFFFFFF, bdr: 0xFFDDDDDD},
			{id: 'setA', label: 'A', w: isMob ? 32 : 26, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'setB', label: 'B', w: isMob ? 32 : 26, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'zOut', label: 'Z-', w: isMob ? 34 : 28, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'zIn', label: 'Z+', w: isMob ? 34 : 28, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'addKf', label: '+Key', w: isMob ? 56 : 50, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'delKf', label: '-Key', w: isMob ? 56 : 50, col: 0xFF3A1F24, bdr: 0xFF5A2E35},
			{id: 'copyKf', label: 'Copy', w: isMob ? 52 : 46, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'pasteKf', label: 'Paste', w: isMob ? 54 : 48, col: 0xFF20252E, bdr: 0xFF2E3542},
			{id: 'addTrack', label: '+Mod', w: isMob ? 62 : 56, col: 0xFF262C36, bdr: 0xFF384152}
		];

		for (sp in specs)
		{
			var bg = MiuixUI.makeRoundedSprite(bx, by, sp.w, btnH, sp.col, 6, sp.bdr, 1, _cam);
			var tx = MiuixUI.makeText(bx, by + Math.floor((btnH - fSize - 4) * 0.5), sp.w, sp.label, fSize, 0xFFEAECEF, true, CENTER, _cam);
			add(bg);
			add(tx);
			_btns.push({id: sp.id, bg: bg, txt: tx});
			bx += sp.w + 4;
		}

		_statusTxt = MiuixUI.makeText(bx + 8, by + Math.floor((btnH - 14) * 0.5), Math.max(120, panelX + panelW - bx - 16), 'Beat 0.00 | 120 BPM', 11, 0xFF8B949E, true, RIGHT, _cam);
		add(_statusTxt);
	}

	function buildTrackRows()
	{
		var topY:Float = panelY + toolbarH + rulerH;
		var isMob:Bool = #if mobile true #else false #end;
		// header bar above tracks with live count + dedicated Up/Down scroll buttons
		var hdrBg = new FlxSprite(panelX, panelY + toolbarH).makeGraphic(Std.int(headerW), Std.int(rulerH), 0xFF13161D);
		add(hdrBg);
		_tracksHdrTxt = MiuixUI.makeText(panelX + 8, panelY + toolbarH + Math.floor((rulerH - 13) * 0.5), headerW - 64, 'Tracks (0)', 10, 0xFF8B949E, true, LEFT, _cam);
		add(_tracksHdrTxt);

		var hBtnW:Int = isMob ? 26 : 22;
		var hBtnH = Std.int(Math.max(18, rulerH - 4));
		var hBtnY:Float = panelY + toolbarH + 2;
		_hdrUpBtn = MiuixUI.makeRoundedSprite(panelX + headerW - hBtnW * 2 - 6, hBtnY, hBtnW, hBtnH, 0xFF20252E, 5, 0xFF2E3542, 1, _cam);
		add(_hdrUpBtn);
		add(MiuixUI.makeText(_hdrUpBtn.x, hBtnY + Math.floor((hBtnH - 13) * 0.5), hBtnW, '^', 11, 0xFFC9D1D9, true, CENTER, _cam));

		_hdrDnBtn = MiuixUI.makeRoundedSprite(panelX + headerW - hBtnW - 3, hBtnY, hBtnW, hBtnH, 0xFF20252E, 5, 0xFF2E3542, 1, _cam);
		add(_hdrDnBtn);
		add(MiuixUI.makeText(_hdrDnBtn.x, hBtnY + Math.floor((hBtnH - 13) * 0.5), hBtnW, 'v', 11, 0xFFC9D1D9, true, CENTER, _cam));

		var actSize:Int = isMob ? 24 : 20;
		var actGap = 3;
		for (i in 0...visibleRows)
		{
			var ry:Float = topY + i * rowH;
			var bg = new FlxSprite(panelX, ry).makeGraphic(Std.int(headerW), Std.int(rowH - 1), 0xFFFFFFFF);
			bg.color = 0xFF171B23;
			var bar = new FlxSprite(panelX, ry).makeGraphic(4, Std.int(rowH - 1), 0xFFFFFFFF);
			var lblW:Float = headerW - (actSize * 3 + actGap * 3 + 14);
			var lbl = MiuixUI.makeText(panelX + 9, ry + (isMob ? 4 : 2), lblW, '', isMob ? 12 : 11, 0xFFEAECEF, true, LEFT, _cam);
			var tgt = MiuixUI.makeText(panelX + 9, ry + (isMob ? 19 : 14), lblW, '', isMob ? 10 : 9, 0xFF8B949E, false, LEFT, _cam);

			var actY:Float = ry + Math.floor((rowH - actSize) * 0.5);
			var mBtn = MiuixUI.makeRoundedSprite(panelX + headerW - (actSize + actGap) * 3 - 2, actY, actSize, actSize, 0xFFFFFFFF, 5, 0, 0, _cam);
			mBtn.color = 0xFF20252E;
			var mTxt = MiuixUI.makeText(mBtn.x, mBtn.y + Math.floor((actSize - 13) * 0.5), actSize, 'M', 10, 0xFFC9D1D9, true, CENTER, _cam);

			var lBtn = MiuixUI.makeRoundedSprite(panelX + headerW - (actSize + actGap) * 2 - 2, actY, actSize, actSize, 0xFFFFFFFF, 5, 0, 0, _cam);
			lBtn.color = 0xFF20252E;
			var lTxt = MiuixUI.makeText(lBtn.x, lBtn.y + Math.floor((actSize - 13) * 0.5), actSize, 'L', 10, 0xFFC9D1D9, true, CENTER, _cam);

			var dBtn = MiuixUI.makeRoundedSprite(panelX + headerW - (actSize + actGap) - 2, actY, actSize, actSize, 0xFF3A1F24, 5, 0, 0, _cam);
			var dTxt = MiuixUI.makeText(dBtn.x, dBtn.y + Math.floor((actSize - 13) * 0.5), actSize, 'x', 10, 0xFFE5A1A7, true, CENTER, _cam);

			add(bg);
			add(bar);
			add(lbl);
			add(tgt);
			add(mBtn);
			add(mTxt);
			add(lBtn);
			add(lTxt);
			add(dBtn);
			add(dTxt);

			_rowUIs.push({
				bg: bg, colorBar: bar, labelTxt: lbl, targetTxt: tgt,
				muteBtn: mBtn, muteTxt: mTxt, lockBtn: lBtn, lockTxt: lTxt, delBtn: dBtn, delTxt: dTxt
			});
		}
	}

	public function setProject(proj:ModchartProject)
	{
		project = proj;
		if (project == null || project.tracks.length == 0)
		{
			selectedTrackIdx = -1;
			selectedKfIdx = -1;
			trackScroll = 0;
		}
		else
		{
			if (selectedTrackIdx >= project.tracks.length)
				selectedTrackIdx = project.tracks.length - 1;
			if (selectedTrackIdx >= 0)
			{
				var kLen:Int = project.tracks[selectedTrackIdx].keyframes.length;
				if (selectedKfIdx >= kLen) selectedKfIdx = kLen - 1;
			}
			else selectedKfIdx = -1;
		}
		markDirty();
	}

	public inline function getSnapBeat():Float
		return SNAP_STEPS[snapIndex];

	public function snapBeat(b:Float):Float
	{
		var s:Float = getSnapBeat();
		if (s <= 0.0001) return Math.max(0.0, Math.round(b * 100.0) / 100.0);
		return Math.max(0.0, Math.round(b / s) * s);
	}

	public function markDirty()
	{
		_canvasDirty = true;
	}

	public function syncState(beat:Float, playing:Bool, songBpm:Float, songTotalBeats:Float)
	{
		var prevBeat:Float = curBeat;
		curBeat = beat;
		isPlaying = playing;
		bpm = songBpm;
		totalBeats = Math.max(32.0, songTotalBeats);

		// auto-follow playhead while playing
		if (isPlaying)
		{
			var visibleBeats = _canvasW / pixelsPerBeat;
			if (curBeat > viewStartBeat + visibleBeats * 0.85)
				viewStartBeat = Math.max(0.0, curBeat - visibleBeats * 0.15);
			else if (curBeat < viewStartBeat)
				viewStartBeat = Math.max(0.0, curBeat - 1.0);
		}

		if (Math.abs(prevBeat - curBeat) > 0.002)
			_canvasDirty = true;

		updateToolbarLabels();
		if (_canvasDirty)
		{
			redrawCanvas();
			refreshTrackHeaders();
			_canvasDirty = false;
		}
	}

	function updateToolbarLabels()
	{
		for (b in _btns)
		{
			if (b.id == 'play')
			{
				b.txt.text = isPlaying ? 'Pause' : 'Play';
				b.bg.color = isPlaying ? 0xFF8F6520 : 0xFF1F6344;
			}
			else if (b.id == 'snap')
			{
				b.txt.text = 'Snap ' + SNAP_LABELS[snapIndex];
			}
			else if (b.id == 'loop')
			{
				b.txt.text = loopEnabled ? 'Loop: On' : 'Loop';
				b.bg.color = loopEnabled ? 0xFF2F6FE4 : 0xFF20252E;
			}
		}
		var sec:Float = (Conductor.bpmChangeMap != null && Conductor.bpmChangeMap.length > 0)
			? (Conductor.beatToSeconds(curBeat) / 1000.0)
			: ((bpm > 1) ? (curBeat * 60.0 / bpm) : 0.0);
		if (Math.isNaN(sec) || sec < 0) sec = 0.0;
		var mins = Math.floor(sec / 60.0);
		var remSec = sec - mins * 60.0;
		var secStr:String = (remSec < 10 ? '0' : '') + (Math.round(remSec * 10) / 10);
		_statusTxt.text = 'Beat ' + (Math.round(curBeat * 100) / 100) + '  |  ' + mins + ':' + secStr + '  |  ' + Math.round(bpm) + ' BPM';
	}

	function refreshTrackHeaders()
	{
		var tracks = (project != null) ? project.tracks : [];
		var maxScroll = Std.int(Math.max(0, tracks.length - visibleRows));
		if (trackScroll > maxScroll) trackScroll = maxScroll;
		if (trackScroll < 0) trackScroll = 0;

		if (_tracksHdrTxt != null)
		{
			if (tracks.length == 0)
				_tracksHdrTxt.text = 'Tracks (0)';
			else if (maxScroll > 0)
			{
				var firstV:Int = trackScroll + 1;
				var lastV = Std.int(Math.min(tracks.length, trackScroll + visibleRows));
				_tracksHdrTxt.text = 'Tracks ' + firstV + '-' + lastV + '/' + tracks.length;
			}
			else
				_tracksHdrTxt.text = 'Tracks (' + tracks.length + ')';
		}
		if (_hdrUpBtn != null) _hdrUpBtn.alpha = (trackScroll > 0) ? 1.0 : 0.35;
		if (_hdrDnBtn != null) _hdrDnBtn.alpha = (trackScroll < maxScroll) ? 1.0 : 0.35;

		for (i in 0...visibleRows)
		{
			var idx:Int = trackScroll + i;
			var ui = _rowUIs[i];
			if (idx < tracks.length)
			{
				var tr = tracks[idx];
				var def = ModchartData.getDef(tr.mod);
				var isSel = (idx == selectedTrackIdx);
				ui.bg.visible = true;
				ui.bg.color = isSel ? 0xFF222938 : 0xFF171B23;
				ui.colorBar.visible = true;
				ui.colorBar.color = tr.color;
				ui.labelTxt.visible = true;
				ui.labelTxt.text = (def != null ? def.name : tr.mod);
				ui.labelTxt.alpha = tr.muted ? 0.45 : 1.0;
				ui.targetTxt.visible = true;
				var liveV:Float = ModchartEasing.evaluateTrack(tr, curBeat, ModchartData.getDefaultValue(tr.mod));
				var roundedV = Math.round(liveV * 100.0) / 100.0;
				ui.targetTxt.text = ModchartData.targetLabel(tr.target) + '  |  ' + roundedV;
				ui.muteBtn.visible = true;
				ui.muteTxt.visible = true;
				ui.muteBtn.color = tr.muted ? 0xFF8C2D36 : 0xFF20252E;
				ui.lockBtn.visible = true;
				ui.lockTxt.visible = true;
				ui.lockBtn.color = tr.locked ? 0xFF8F6520 : 0xFF20252E;
				ui.delBtn.visible = true;
				ui.delTxt.visible = true;
			}
			else
			{
				ui.bg.visible = false;
				ui.colorBar.visible = false;
				ui.labelTxt.visible = false;
				ui.targetTxt.visible = false;
				ui.muteBtn.visible = false;
				ui.muteTxt.visible = false;
				ui.lockBtn.visible = false;
				ui.lockTxt.visible = false;
				ui.delBtn.visible = false;
				ui.delTxt.visible = false;
			}
		}
	}

	inline function beatToLocalX(b:Float):Float
		return (b - viewStartBeat) * pixelsPerBeat;

	inline function localXToBeat(lx:Float):Float
		return Math.max(0.0, viewStartBeat + (lx / pixelsPerBeat));

	function redrawCanvas()
	{
		if (_canvasBmp == null || _shape == null) return;
		var g = _shape.graphics;
		g.clear();

		// background
		g.beginFill(0x0E1015, 1.0);
		g.drawRect(0, 0, _canvasW, _canvasH);
		g.endFill();

		// ruler background
		g.beginFill(0x13161D, 1.0);
		g.drawRect(0, 0, _canvasW, rulerH);
		g.endFill();

		var visBeats = _canvasW / pixelsPerBeat;
		var endBeat = viewStartBeat + visBeats + 1.0;

		// loop region highlight
		if (loopEnabled && loopEndBeat > loopStartBeat)
		{
			var lx0 = Math.max(0, beatToLocalX(loopStartBeat));
			var lx1 = Math.min(_canvasW, beatToLocalX(loopEndBeat));
			if (lx1 > lx0)
			{
				g.beginFill(0x38BDF8, 0.14);
				g.drawRect(lx0, 0, lx1 - lx0, _canvasH);
				g.endFill();
				g.beginFill(0x38BDF8, 0.85);
				g.drawRect(lx0, 0, lx1 - lx0, 3);
				g.endFill();
			}
		}

		var tracks = (project != null) ? project.tracks : [];
		for (i in 0...visibleRows)
		{
			var ry:Float = rulerH + i * rowH;
			var tIdx:Int = trackScroll + i;
			var isSel = (tIdx == selectedTrackIdx && tIdx < tracks.length);
			g.beginFill(isSel ? 0x1D2330 : (i % 2 == 0 ? 0x12151C : 0x0F1218), 1.0);
			g.drawRect(0, ry, _canvasW, rowH - 1);
			g.endFill();
			g.lineStyle(1, 0x1E232D, 0.8);
			g.moveTo(0, ry + rowH - 1);
			g.lineTo(_canvasW, ry + rowH - 1);
		}

		// musical grid lines (bars, beats, snap subdivisions)
		var snapStep:Float = getSnapBeat();
		if (snapStep > 0 && pixelsPerBeat * snapStep >= 10)
		{
			var subStart:Float = Math.floor(viewStartBeat / snapStep) * snapStep;
			var sb:Float = subStart;
			while (sb <= endBeat)
			{
				var sx:Float = beatToLocalX(sb);
				if (sx >= 0 && sx <= _canvasW)
				{
					g.lineStyle(1, 0x1F293D, 0.35);
					g.moveTo(sx, rulerH);
					g.lineTo(sx, _canvasH);
				}
				sb += snapStep;
			}
		}

		var labelIdx = 0;
		for (rt in _rulerLabels) rt.visible = false;

		var bInt = Math.floor(viewStartBeat);
		var beatStep:Int = pixelsPerBeat < 16 ? 4 : (pixelsPerBeat < 28 ? 2 : 1);
		while (bInt <= Math.ceil(endBeat))
		{
			var bx:Float = beatToLocalX(bInt);
			if (bx >= 0 && bx <= _canvasW)
			{
				var isBar = (bInt % 4 == 0);
				g.lineStyle(isBar ? 1.5 : 1.0, isBar ? 0x475569 : 0x29354D, isBar ? 0.85 : 0.55);
				g.moveTo(bx, isBar ? 2 : rulerH * 0.45);
				g.lineTo(bx, _canvasH);

				if ((isBar || (beatStep == 1 && pixelsPerBeat >= 36)) && labelIdx < _rulerLabels.length)
				{
					var rt = _rulerLabels[labelIdx++];
					rt.x = _canvasX + bx + 3;
					rt.y = _canvasY + 4;
					rt.text = Std.string(bInt);
					rt.color = isBar ? 0xFFE2E8F0 : 0xFF64748B;
					rt.visible = true;
				}
			}
			bInt += beatStep;
		}

		// section markers
		if (project != null && project.markers != null)
		{
			for (mk in project.markers)
			{
				var mx:Float = beatToLocalX(mk.beat);
				if (mx < -10 || mx > _canvasW + 10) continue;
				g.lineStyle(1.5, mk.color & 0xFFFFFF, 0.7);
				g.moveTo(mx, 0);
				g.lineTo(mx, _canvasH);
				g.lineStyle();
				g.beginFill(mk.color & 0xFFFFFF, 1.0);
				g.moveTo(mx - 5, 0);
				g.lineTo(mx + 5, 0);
				g.lineTo(mx, 8);
				g.endFill();
			}
		}

		for (i in 0...visibleRows)
		{
			var tIdx:Int = trackScroll + i;
			if (tIdx >= tracks.length) break;
			var tr = tracks[tIdx];
			if (tr == null || tr.keyframes == null) continue;
			var ry:Float = rulerH + i * rowH;
			var cy = ry + rowH * 0.5;
			var rgb:Int = tr.color & 0xFFFFFF;
			var trAlpha:Float = tr.muted ? 0.3 : 1.0;

			for (k in 0...tr.keyframes.length)
			{
				var kf = tr.keyframes[k];
				var kx:Float = beatToLocalX(kf.beat);
				var prevB:Float = (k > 0) ? tr.keyframes[k - 1].beat : 0.0;
				var startBeat:Float = (kf.ease == 'instant' || kf.ease == 'step')
					? kf.beat
					: ((kf.duration > 0.001)
						? ((k > 0) ? Math.max(prevB, kf.beat - kf.duration) : Math.max(0.0, kf.beat - kf.duration))
						: ((k > 0) ? prevB : kf.beat));
				var startX:Float = beatToLocalX(startBeat);
				if (kx < -16 || startX > _canvasW + 16) continue;

				if (kf.beat - startBeat > 0.001)
				{
					var barW = Math.max(2.0, kx - startX);
					g.lineStyle();
					g.beginFill(rgb, 0.22 * trAlpha);
					g.drawRoundRect(startX, ry + 5, barW, rowH - 10, 4, 4);
					g.endFill();

					var steps = Std.int(Math.max(4, Math.min(20, Math.floor(barW / 5))));
					g.lineStyle(1.5, rgb, 0.85 * trAlpha);
					for (s in 0...(steps + 1))
					{
						var frac = s / steps;
						var ev:Float = ModchartEasing.evaluate(kf.ease, frac);
						var cxP:Float = startX + barW * frac;
						var cyP:Float = (ry + rowH - 6) - ev * (rowH - 12);
						if (s == 0) g.moveTo(cxP, cyP);
						else g.lineTo(cxP, cyP);
					}
					if (kf.duration > 0.001)
					{
						g.lineStyle(2, 0xFFFFFF, 0.55 * trAlpha);
						g.moveTo(startX, ry + 6);
						g.lineTo(startX, ry + rowH - 6);
					}
				}

				// diamond keyframe node
				var isSelKf = (tIdx == selectedTrackIdx && k == selectedKfIdx);
				var rad:Float = isSelKf ? 7.5 : 5.5;
				g.lineStyle(isSelKf ? 2.0 : 1.2, isSelKf ? 0xFFFFFF : 0x0B0F1A, trAlpha);
				g.beginFill(isSelKf ? 0xFFFACC15 : rgb, trAlpha);
				g.moveTo(kx, cy - rad);
				g.lineTo(kx + rad, cy);
				g.lineTo(kx, cy + rad);
				g.lineTo(kx - rad, cy);
				g.lineTo(kx, cy - rad);
				g.endFill();
			}
		}

		// playhead needle
		var px:Float = beatToLocalX(curBeat);
		if (px >= -2 && px <= _canvasW - _scrollBarW + 2)
		{
			g.lineStyle(2.0, 0xFF4757, 1.0);
			g.moveTo(px, 0);
			g.lineTo(px, _canvasH);
			g.lineStyle();
			g.beginFill(0xFF4757, 1.0);
			g.moveTo(px - 6, 0);
			g.lineTo(px + 6, 0);
			g.lineTo(px, 10);
			g.endFill();
		}

		if (tracks.length > visibleRows)
		{
			var sbX:Float = _canvasW - _scrollBarW;
			var sbY:Float = rulerH;
			var sbH = Math.max(20.0, _canvasH - rulerH);
			g.lineStyle();
			g.beginFill(0x0B0F1A, 0.92);
			g.drawRect(sbX, sbY, _scrollBarW, sbH);
			g.endFill();

			var maxScroll:Int = tracks.length - visibleRows;
			var thumbFrac = Math.max(0.15, Math.min(1.0, visibleRows / tracks.length));
			var thumbH = Math.max(24.0, (sbH - 6.0) * thumbFrac);
			var scrollFrac:Float = (maxScroll > 0) ? (trackScroll / maxScroll) : 0.0;
			var thumbY = sbY + 3.0 + (sbH - 6.0 - thumbH) * scrollFrac;
			g.beginFill(_dragMode == 'vscroll' ? 0x38BDF8 : 0x475569, 0.95);
			g.drawRoundRect(sbX + 2, thumbY, _scrollBarW - 4, thumbH, 6, 6);
			g.endFill();
		}

		_canvasBmp.fillRect(_canvasBmp.rect, 0x00000000);
		_canvasBmp.draw(_shape);
		_canvasSpr.dirty = true;
	}

	public function isPointerOver(px:Float, py:Float):Bool
	{
		return visible && px >= panelX && px <= panelX + panelW && py >= panelY && py <= panelY + panelH;
	}

	public function handleInput():Bool
	{
		if (!visible) return false;
		var pt = MiuixUI.getPointerPos(_cam);
		var over:Bool = isPointerOver(pt.x, pt.y);

		// natural mouse wheel over timeline
		var wheel:Int = MiuixUI.getPointerWheel();
		if (over && wheel != 0)
		{
			var trackCount:Int = (project != null && project.tracks != null) ? project.tracks.length : 0;
			var maxScroll = Std.int(Math.max(0, trackCount - visibleRows));
			var onRuler = (pt.x >= _canvasX && pt.y >= _canvasY && pt.y < _canvasY + rulerH);

			if (pt.x < _canvasX || (maxScroll > 0 && !onRuler && !FlxG.keys.pressed.CONTROL && !FlxG.keys.pressed.SHIFT))
			{
				trackScroll = Std.int(Math.max(0, Math.min(maxScroll, trackScroll + (wheel > 0 ? -1 : 1))));
				markDirty();
			}
			else if (FlxG.keys.pressed.CONTROL || onRuler)
			{
				var anchorBeat:Float = localXToBeat(pt.x - _canvasX);
				var factor:Float = wheel > 0 ? 1.18 : (1.0 / 1.18);
				pixelsPerBeat = Math.max(10.0, Math.min(220.0, pixelsPerBeat * factor));
				viewStartBeat = Math.max(0.0, anchorBeat - (pt.x - _canvasX) / pixelsPerBeat);
				markDirty();
			}
			else
			{
				viewStartBeat = Math.max(0.0, viewStartBeat - wheel * (180.0 / pixelsPerBeat));
				markDirty();
			}
			return true;
		}

		// active dragging
		if (_dragMode.length > 0)
		{
			var stillDown:Bool = (_dragMode == 'pan')
				? (FlxG.mouse.pressedMiddle || FlxG.mouse.pressedRight || MiuixUI.isPointerPressed())
				: MiuixUI.isPointerPressed();

			if (!stillDown)
			{
				_dragMode = '';
				_dragUndoPushed = false;
				return true;
			}

			var lx:Float = pt.x - _canvasX;
			if (_dragMode == 'vscroll')
			{
				var tCount:Int = (project != null && project.tracks != null) ? project.tracks.length : 0;
				var maxScroll = Std.int(Math.max(0, tCount - visibleRows));
				var sbY:Float = _canvasY + rulerH;
				var sbH = Math.max(20.0, _canvasH - rulerH);
				var frac = Math.max(0.0, Math.min(1.0, (pt.y - sbY) / sbH));
				var nextScroll = Std.int(Math.round(frac * maxScroll));
				if (nextScroll != trackScroll)
				{
					trackScroll = nextScroll;
					markDirty();
				}
			}
			else if (_dragMode == 'hdrSwipe')
			{
				var tCount:Int = (project != null && project.tracks != null) ? project.tracks.length : 0;
				var maxScroll = Std.int(Math.max(0, tCount - visibleRows));
				var dy:Float = pt.y - _dragStartY;
				var rowDelta = Std.int(Math.round(-dy / Math.max(16.0, rowH)));
				var nextScroll = Std.int(Math.max(0, Math.min(maxScroll, _dragOrigVal + rowDelta)));
				if (nextScroll != trackScroll)
				{
					trackScroll = nextScroll;
					markDirty();
				}
			}
			else if (_dragMode == 'scrub')
			{
				var b:Float = FlxG.keys.pressed.SHIFT ? localXToBeat(lx) : snapBeat(localXToBeat(lx));
				if (onSeekBeat != null) onSeekBeat(Math.max(0.0, Math.min(totalBeats, b)));
				markDirty();
			}
			else if (_dragMode == 'pan')
			{
				var dx:Float = pt.x - _dragStartX;
				viewStartBeat = Math.max(0.0, _dragOrigVal - dx / pixelsPerBeat);
				markDirty();
			}
			else if (_dragMode == 'kfMove' && project != null && selectedTrackIdx >= 0 && selectedTrackIdx < project.tracks.length)
			{
				var tr = project.tracks[selectedTrackIdx];
				if (!tr.locked && selectedKfIdx >= 0 && selectedKfIdx < tr.keyframes.length)
				{
					if (!_dragUndoPushed)
					{
						if (onProjectMutated != null) onProjectMutated(true);
						_dragUndoPushed = true;
					}
					var kf = tr.keyframes[selectedKfIdx];
					var targetBeat:Float = snapBeat(localXToBeat(lx));
					if (Math.abs(kf.beat - targetBeat) > 0.001)
					{
						kf.beat = targetBeat;
						ModchartData.sortKeyframes(tr);
						selectedKfIdx = tr.keyframes.indexOf(kf);
						if (!isPlaying && onSeekBeat != null) onSeekBeat(kf.beat);
						if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
						markDirty();
					}
				}
			}
			else if (_dragMode == 'kfDur' && project != null && selectedTrackIdx >= 0 && selectedTrackIdx < project.tracks.length)
			{
				var tr = project.tracks[selectedTrackIdx];
				if (!tr.locked && selectedKfIdx >= 0 && selectedKfIdx < tr.keyframes.length)
				{
					if (!_dragUndoPushed)
					{
						if (onProjectMutated != null) onProjectMutated(true);
						_dragUndoPushed = true;
					}
					var kf = tr.keyframes[selectedKfIdx];
					var startB:Float = snapBeat(localXToBeat(lx));
					kf.duration = Math.max(0.0, kf.beat - startB);
					if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
					markDirty();
				}
			}
			return true;
		}

		// middle-click / right-click pan on canvas
		if (over && (FlxG.mouse.justPressedMiddle || FlxG.mouse.justPressedRight) && pt.x >= _canvasX)
		{
			_dragMode = 'pan';
			_dragStartX = pt.x;
			_dragOrigVal = viewStartBeat;
			return true;
		}

		if (!MiuixUI.isPointerJustPressed() || !over) return false;

		for (b in _btns)
		{
			if (hitRect(b.bg, pt.x, pt.y))
			{
				handleToolbarClick(b.id);
				return true;
			}
		}

		// 1b. dedicated track header Up/Down buttons
		if (hitRect(_hdrUpBtn, pt.x, pt.y))
		{
			trackScroll = Std.int(Math.max(0, trackScroll - 2));
			markDirty();
			return true;
		}
		if (hitRect(_hdrDnBtn, pt.x, pt.y))
		{
			var maxS:Int = (project != null) ? Std.int(Math.max(0, project.tracks.length - visibleRows)) : 0;
			trackScroll = Std.int(Math.min(maxS, trackScroll + 2));
			markDirty();
			return true;
		}

		// 1c. draggable vertical scrollbar on right edge
		if (project != null && project.tracks.length > visibleRows && pt.x >= _canvasX + _canvasW - _scrollBarW - 4 && pt.y >= _canvasY + rulerH)
		{
			_dragMode = 'vscroll';
			var maxS:Int = project.tracks.length - visibleRows;
			var frac = Math.max(0.0, Math.min(1.0, (pt.y - (_canvasY + rulerH)) / Math.max(20.0, _canvasH - rulerH)));
			trackScroll = Std.int(Math.round(frac * maxS));
			markDirty();
			return true;
		}

		if (pt.x < _canvasX && pt.y >= panelY + toolbarH + rulerH && project != null)
		{
			var rowIdx = Math.floor((pt.y - (panelY + toolbarH + rulerH)) / rowH);
			var tIdx:Int = trackScroll + rowIdx;
			if (rowIdx >= 0 && rowIdx < visibleRows && tIdx < project.tracks.length)
			{
				var ui = _rowUIs[rowIdx];
				var tr = project.tracks[tIdx];
				if (hitRect(ui.muteBtn, pt.x, pt.y))
				{
					notifyMutated(true, true);
					tr.muted = !tr.muted;
					notifyMutated(false, false);
					markDirty();
					return true;
				}
				if (hitRect(ui.lockBtn, pt.x, pt.y))
				{
					notifyMutated(true, true);
					tr.locked = !tr.locked;
					notifyMutated(false, false);
					markDirty();
					return true;
				}
				if (hitRect(ui.delBtn, pt.x, pt.y))
				{
					notifyMutated(true, true);
					project.tracks.splice(tIdx, 1);
					if (selectedTrackIdx >= project.tracks.length) selectedTrackIdx = project.tracks.length - 1;
					selectedKfIdx = -1;
					if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
					notifyMutated(false, false);
					markDirty();
					return true;
				}
				selectedTrackIdx = tIdx;
				selectedKfIdx = (tr.keyframes.length > 0) ? 0 : -1;
				if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
				if (project.tracks.length > visibleRows)
				{
					_dragMode = 'hdrSwipe';
					_dragStartY = pt.y;
					_dragOrigVal = trackScroll;
				}
				markDirty();
				return true;
			}
		}

		if (pt.x >= _canvasX && pt.y >= _canvasY && pt.y < _canvasY + rulerH)
		{
			_dragMode = 'scrub';
			var b:Float = snapBeat(localXToBeat(pt.x - _canvasX));
			if (onSeekBeat != null) onSeekBeat(Math.max(0.0, Math.min(totalBeats, b)));
			markDirty();
			return true;
		}

		if (pt.x >= _canvasX && pt.y >= _canvasY + rulerH && project != null)
		{
			var rowIdx = Math.floor((pt.y - (_canvasY + rulerH)) / rowH);
			var tIdx:Int = trackScroll + rowIdx;
			if (rowIdx >= 0 && rowIdx < visibleRows && tIdx < project.tracks.length)
			{
				var tr = project.tracks[tIdx];
				var lx:Float = pt.x - _canvasX;
				selectedTrackIdx = tIdx;

				var hitRad:Float = #if mobile 22.0 #else 13.0 #end;
				var durRad:Float = #if mobile 18.0 #else 11.0 #end;
				// hit test diamonds & duration handles
				for (k in 0...tr.keyframes.length)
				{
					var kf = tr.keyframes[k];
					var kx:Float = beatToLocalX(kf.beat);
					if (Math.abs(lx - kx) <= hitRad)
					{
						selectedKfIdx = k;
						_dragMode = 'kfMove';
						_dragUndoPushed = false;
						if (!isPlaying && onSeekBeat != null) onSeekBeat(kf.beat);
						if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
						markDirty();
						return true;
					}
					if (kf.duration > 0.001)
					{
						var startX:Float = beatToLocalX(Math.max(0.0, kf.beat - kf.duration));
						if (Math.abs(lx - startX) <= durRad)
						{
							selectedKfIdx = k;
							_dragMode = 'kfDur';
							_dragUndoPushed = false;
							if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
							markDirty();
							return true;
						}
					}
				}

				// double-click/double-tap OR Ctrl/Alt+Click empty cell -> insert keyframe right there
				var clickBeat:Float = snapBeat(localXToBeat(lx));
				var nowSec:Float = haxe.Timer.stamp();
				var isDoubleTap = (tIdx == _lastEmptyClickTrack && Math.abs(clickBeat - _lastEmptyClickBeat) <= 0.5 && (nowSec - _lastEmptyClickTime) < 0.36);
				_lastEmptyClickTime = nowSec;
				_lastEmptyClickTrack = tIdx;
				_lastEmptyClickBeat = clickBeat;

				if (isDoubleTap || FlxG.keys.pressed.CONTROL || FlxG.keys.pressed.ALT)
				{
					_lastEmptyClickTime = 0;
					if (!tr.locked)
					{
						notifyMutated(true, true);
						var curVal:Float = ModchartEasing.evaluateTrack(tr, clickBeat, ModchartData.getDefaultValue(tr.mod));
						var inserted = ModchartData.upsertKeyframe(tr, clickBeat, curVal, 0.5, 'quadOut');
						selectedKfIdx = tr.keyframes.indexOf(inserted);
						if (!isPlaying && onSeekBeat != null) onSeekBeat(clickBeat);
						if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
						notifyMutated(false, false);
						markDirty();
					}
				}
				else
				{
					_dragMode = 'scrub';
					if (onSeekBeat != null) onSeekBeat(clickBeat);
					if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
					markDirty();
				}
				return true;
			}
		}

		return true;
	}

	function handleToolbarClick(id:String)
	{
		switch (id)
		{
			case 'play':
				if (onTogglePlay != null) onTogglePlay();
			case 'stop':
				if (onSeekBeat != null) onSeekBeat(0.0);
				viewStartBeat = 0.0;
				markDirty();
			case 'snap':
				snapIndex = (snapIndex + 1) % SNAP_STEPS.length;
				markDirty();
			case 'loop':
				loopEnabled = !loopEnabled;
				markDirty();
			case 'setA':
				loopStartBeat = snapBeat(curBeat);
				if (loopEndBeat <= loopStartBeat) loopEndBeat = loopStartBeat + 8.0;
				loopEnabled = true;
				markDirty();
			case 'setB':
				loopEndBeat = Math.max(loopStartBeat + 0.5, snapBeat(curBeat));
				loopEnabled = true;
				markDirty();
			case 'zOut':
				pixelsPerBeat = Math.max(10.0, pixelsPerBeat / 1.35);
				markDirty();
			case 'zIn':
				pixelsPerBeat = Math.min(220.0, pixelsPerBeat * 1.35);
				markDirty();
			case 'addKf':
				addKeyframeAtPlayhead();
			case 'delKf':
				deleteSelectedKeyframe();
			case 'copyKf':
				copySelectedKeyframe();
			case 'pasteKf':
				pasteKeyframeAtPlayhead();
			case 'addTrack':
				if (onRequestAddTrack != null) onRequestAddTrack();
			case 'scrollUp':
				trackScroll = Std.int(Math.max(0, trackScroll - 2));
				markDirty();
			case 'scrollDn':
				trackScroll += 2;
				markDirty();
		}
	}

	public function addKeyframeAtPlayhead()
	{
		if (project == null || selectedTrackIdx < 0 || selectedTrackIdx >= project.tracks.length) return;
		var tr = project.tracks[selectedTrackIdx];
		if (tr.locked) return;
		notifyMutated(true, true);
		var b:Float = snapBeat(curBeat);
		var val:Float = ModchartEasing.evaluateTrack(tr, b, ModchartData.getDefaultValue(tr.mod));
		var kf = ModchartData.upsertKeyframe(tr, b, val, 0.0, 'quadOut');
		selectedKfIdx = tr.keyframes.indexOf(kf);
		if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
		notifyMutated(false, false);
		markDirty();
	}

	public function deleteSelectedKeyframe()
	{
		if (project == null || selectedTrackIdx < 0 || selectedTrackIdx >= project.tracks.length) return;
		var tr = project.tracks[selectedTrackIdx];
		if (tr.locked || selectedKfIdx < 0 || selectedKfIdx >= tr.keyframes.length) return;
		notifyMutated(true, true);
		tr.keyframes.splice(selectedKfIdx, 1);
		if (selectedKfIdx >= tr.keyframes.length) selectedKfIdx = tr.keyframes.length - 1;
		if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
		notifyMutated(false, false);
		markDirty();
	}

	public function copySelectedKeyframe()
	{
		if (project == null || selectedTrackIdx < 0 || selectedTrackIdx >= project.tracks.length) return;
		var tr = project.tracks[selectedTrackIdx];
		if (selectedKfIdx < 0 || selectedKfIdx >= tr.keyframes.length) return;
		var src = tr.keyframes[selectedKfIdx];
		_clipboardKf = {beat: src.beat, value: src.value, duration: src.duration, ease: src.ease};
	}

	public function pasteKeyframeAtPlayhead()
	{
		if (_clipboardKf == null || project == null || selectedTrackIdx < 0 || selectedTrackIdx >= project.tracks.length) return;
		var tr = project.tracks[selectedTrackIdx];
		if (tr.locked) return;
		notifyMutated(true, true);
		var b:Float = snapBeat(curBeat);
		var kf = ModchartData.upsertKeyframe(tr, b, _clipboardKf.value, _clipboardKf.duration, _clipboardKf.ease);
		selectedKfIdx = tr.keyframes.indexOf(kf);
		if (onSelectionChanged != null) onSelectionChanged(selectedTrackIdx, selectedKfIdx);
		notifyMutated(false, false);
		markDirty();
	}

	static inline function hitRect(spr:FlxSprite, px:Float, py:Float):Bool
	{
		return spr != null && spr.visible && px >= spr.x && px <= spr.x + spr.width && py >= spr.y && py <= spr.y + spr.height;
	}

	override public function destroy()
	{
		if (_canvasBmp != null)
		{
			_canvasBmp.dispose();
			_canvasBmp = null;
		}
		_shape = null;
		super.destroy();
	}
}
