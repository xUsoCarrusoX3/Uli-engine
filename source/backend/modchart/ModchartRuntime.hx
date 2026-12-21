package backend.modchart;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.util.FlxColor;
import objects.Note;
import objects.StrumNote;
import objects.VSliceSustainTrail;
import backend.modchart.ModchartData.ModchartProject;
import backend.modchart.ModchartModifiers.ModchartEvalState;
import backend.modchart.ModchartModifiers.NoteSampleResult;
import backend.modchart.ModchartModifiers.StrumPoseResult;

typedef ModchartPlaytestMeta = {
	var song:String;
	var difficulty:String;
	var modDir:String;
	var stage:String;
	var bf:String;
	var dad:String;
	var gf:String;
	var savePath:String;
}

class ModchartRuntime
{
	// static playtest handoff between ModchartEditorState <-> PlayState
	public static var pendingPlaytestProject:ModchartProject = null;
	public static var pendingPlaytestStartMs:Float = 0.0;
	public static var pendingPlaytestReturnToEditor:Bool = false;
	public static var pendingPlaytestMeta:ModchartPlaytestMeta = null;

	public var project:ModchartProject = null;
	public var evalState:ModchartEvalState;
	public var enabled:Bool = true;
	public var isActive(get, never):Bool;

	inline function get_isActive():Bool
		return enabled && project != null && project.tracks != null && project.tracks.length > 0;

	public var playerPoses:Array<StrumPoseResult>;
	public var opponentPoses:Array<StrumPoseResult>;

	// captured baseline layout before modchart transforms
	public var baselinesCaptured:Bool = false;
	public var basePlayerX:Array<Float> = [];
	public var basePlayerY:Array<Float> = [];
	public var basePlayerScaleX:Array<Float> = [];
	public var basePlayerScaleY:Array<Float> = [];
	public var basePlayerAlpha:Array<Float> = [];
	public var baseOpponentX:Array<Float> = [];
	public var baseOpponentY:Array<Float> = [];
	public var baseOpponentScaleX:Array<Float> = [];
	public var baseOpponentScaleY:Array<Float> = [];
	public var baseOpponentAlpha:Array<Float> = [];
	public var baseDownScroll:Bool = false;
	public var baseMiddleScroll:Bool = false;
	public var baseHudCamX:Float = 0;
	public var baseHudCamY:Float = 0;
	public var useScrollForHudOffset:Bool = false;
	public var baseHudScrollX:Float = 0;
	public var baseHudScrollY:Float = 0;
	public var useAbsoluteZoom:Bool = false;
	public var baseHudZoom:Float = 1.0;
	public var baseGameZoom:Float = 0.9;
	public var hudZoomScale:Float = 1.0;
	public var gameZoomScale:Float = 1.0;
	public var laneSpacing:Float = 112.0;

	// visual overlays (optional, attached to target camera)
	public var dimOverlay:FlxSprite = null;
	public var flashOverlay:FlxSprite = null;
	public var topBar:FlxSprite = null;
	public var bottomBar:FlxSprite = null;
	public var shaderFX:ModchartShaderFX;

	var _wasActive:Bool = false;
	var _lastHudZoomDelta:Float = 0;
	var _lastGameZoomDelta:Float = 0;
	var _lastShakeActive:Bool = false;
	var _noteSample:NoteSampleResult;
	var _sustainSampleA:NoteSampleResult;
	var _sustainSampleB:NoteSampleResult;
	var _lastBeat:Float = 0;

	public function new(?proj:ModchartProject)
	{
		project = proj;
		evalState = new ModchartEvalState();
		playerPoses = [for (_ in 0...ModchartEvalState.MAX_COLS) new StrumPoseResult()];
		opponentPoses = [for (_ in 0...ModchartEvalState.MAX_COLS) new StrumPoseResult()];
		shaderFX = new ModchartShaderFX();
		_noteSample = new NoteSampleResult();
		_sustainSampleA = new NoteSampleResult();
		_sustainSampleB = new NoteSampleResult();
	}

	public function setProject(proj:ModchartProject)
	{
		project = proj;
	}

	public function createOverlays(dimCam:FlxCamera, hudCam:FlxCamera, addDimFn:FlxSprite->Void, addHudFn:FlxSprite->Void, w:Int = 1280, h:Int = 720)
	{
		var padW:Int = w + 600;
		var padH:Int = h + 400;

		dimOverlay = new FlxSprite(-300, -200).makeGraphic(1, 1, FlxColor.BLACK);
		dimOverlay.setGraphicSize(padW, padH);
		dimOverlay.updateHitbox();
		dimOverlay.scrollFactor.set();
		dimOverlay.alpha = 0;
		dimOverlay.visible = false;
		if (dimCam != null) dimOverlay.cameras = [dimCam];
		if (addDimFn != null) addDimFn(dimOverlay);

		topBar = new FlxSprite(-300, 0).makeGraphic(1, 1, FlxColor.BLACK);
		topBar.setGraphicSize(padW, 1);
		topBar.updateHitbox();
		topBar.scrollFactor.set();
		topBar.visible = false;
		if (hudCam != null) topBar.cameras = [hudCam];
		if (addHudFn != null) addHudFn(topBar);

		bottomBar = new FlxSprite(-300, h).makeGraphic(1, 1, FlxColor.BLACK);
		bottomBar.setGraphicSize(padW, 1);
		bottomBar.updateHitbox();
		bottomBar.scrollFactor.set();
		bottomBar.visible = false;
		if (hudCam != null) bottomBar.cameras = [hudCam];
		if (addHudFn != null) addHudFn(bottomBar);

		flashOverlay = new FlxSprite(-300, -200).makeGraphic(1, 1, FlxColor.WHITE);
		flashOverlay.setGraphicSize(padW, padH);
		flashOverlay.updateHitbox();
		flashOverlay.scrollFactor.set();
		flashOverlay.alpha = 0;
		flashOverlay.visible = false;
		if (hudCam != null) flashOverlay.cameras = [hudCam];
		if (addHudFn != null) addHudFn(flashOverlay);
	}

	public function captureBaselines(
		playerStrums:FlxTypedGroup<StrumNote>,
		opponentStrums:FlxTypedGroup<StrumNote>,
		downScroll:Bool,
		?camHUD:FlxCamera = null,
		?middleScroll:Bool = false
	)
	{
		basePlayerX = [];
		basePlayerY = [];
		basePlayerScaleX = [];
		basePlayerScaleY = [];
		basePlayerAlpha = [];
		baseOpponentX = [];
		baseOpponentY = [];
		baseOpponentScaleX = [];
		baseOpponentScaleY = [];
		baseOpponentAlpha = [];
		baseDownScroll = downScroll;
		baseMiddleScroll = middleScroll;

		if (playerStrums != null)
		{
			for (st in playerStrums.members)
			{
				if (st == null) continue;
				basePlayerX.push(st.x);
				basePlayerY.push(st.y);
				basePlayerScaleX.push(st.scale.x);
				basePlayerScaleY.push(st.scale.y);
				// always use canonical target alpha (1.0) so countdown fade-in can never lock strums invisible
				basePlayerAlpha.push(1.0);
			}
			if (basePlayerX.length >= 2)
				laneSpacing = Math.abs(basePlayerX[1] - basePlayerX[0]);
		}
		if (opponentStrums != null)
		{
			var oppVisible:Bool = backend.ClientPrefs.data.opponentStrums;
			var defOppAlpha:Float = !oppVisible ? 0.0 : (middleScroll ? 0.35 : 1.0);
			for (st in opponentStrums.members)
			{
				if (st == null) continue;
				baseOpponentX.push(st.x);
				baseOpponentY.push(st.y);
				baseOpponentScaleX.push(st.scale.x);
				baseOpponentScaleY.push(st.scale.y);
				baseOpponentAlpha.push(defOppAlpha);
			}
		}
		if (camHUD != null)
		{
			baseHudCamX = camHUD.x;
			baseHudCamY = camHUD.y;
		}
		baselinesCaptured = (basePlayerX.length > 0 || baseOpponentX.length > 0);
	}

	public function update(
		curBeat:Float,
		elapsed:Float,
		playerStrums:FlxTypedGroup<StrumNote>,
		opponentStrums:FlxTypedGroup<StrumNote>,
		camGame:FlxCamera,
		camHUD:FlxCamera,
		hudW:Float,
		hudH:Float,
		?applyCameras:Bool = true,
		?shaderCams:Array<FlxCamera> = null
	)
	{
		if (!isActive)
		{
			if (_wasActive)
			{
				_wasActive = false;
				resetVisuals(playerStrums, opponentStrums, camGame, camHUD);
			}
			return;
		}
		_wasActive = true;
		if (!baselinesCaptured)
			captureBaselines(playerStrums, opponentStrums, baseDownScroll, camHUD);

		_lastBeat = curBeat;
		var cols:Int = (playerStrums != null && playerStrums.length > 0) ? playerStrums.length : 4;
		ModchartModifiers.evaluateProject(project, curBeat, cols, evalState);

		if (playerStrums != null)
		{
			var pLen:Int = playerStrums.members.length;
			for (i in 0...pLen)
			{
				var st:StrumNote = playerStrums.members[i];
				if (st == null || i >= basePlayerX.length || i >= playerPoses.length) continue;
				var pose = playerPoses[i];
				ModchartModifiers.computeStrumPose(
					evalState, true, i, pLen,
					basePlayerX[i], basePlayerY[i], baseDownScroll, baseMiddleScroll,
					hudW, hudH, laneSpacing, curBeat, pose
				);
				st.x = pose.x;
				st.y = pose.y;
				st.angle = pose.angle;
				st.direction = pose.direction;
				st.downScroll = pose.effectiveDownScroll;
				st.alpha = basePlayerAlpha[i] * pose.alpha;
				st.scale.set(basePlayerScaleX[i] * pose.scaleX, basePlayerScaleY[i] * pose.scaleY);
			}
		}

		if (opponentStrums != null)
		{
			var oLen:Int = opponentStrums.members.length;
			for (i in 0...oLen)
			{
				var st:StrumNote = opponentStrums.members[i];
				if (st == null || i >= baseOpponentX.length || i >= opponentPoses.length) continue;
				var pose = opponentPoses[i];
				ModchartModifiers.computeStrumPose(
					evalState, false, i, oLen,
					baseOpponentX[i], baseOpponentY[i], baseDownScroll, baseMiddleScroll,
					hudW, hudH, laneSpacing, curBeat, pose
				);
				st.x = pose.x;
				st.y = pose.y;
				st.angle = pose.angle;
				st.direction = pose.direction;
				st.downScroll = pose.effectiveDownScroll;
				st.alpha = baseOpponentAlpha[i] * pose.alpha;
				st.scale.set(baseOpponentScaleX[i] * pose.scaleX, baseOpponentScaleY[i] * pose.scaleY);
			}
		}

		// cameras (additive zoom delta so PlayState's camZoomingLerp stays harmonious)
		if (applyCameras)
		{
			if (camHUD != null)
			{
				if (useScrollForHudOffset)
				{
					camHUD.scroll.x = baseHudScrollX - evalState.camHudX;
					camHUD.scroll.y = baseHudScrollY - evalState.camHudY;
				}
				else
				{
					camHUD.x = baseHudCamX + evalState.camHudX;
					camHUD.y = baseHudCamY + evalState.camHudY;
				}
				camHUD.angle = evalState.camHudAngle;
				camHUD.alpha = Math.max(0.0, Math.min(1.0, evalState.camHudAlpha));
				if (useAbsoluteZoom)
				{
					camHUD.zoom = Math.max(0.15, baseHudZoom + evalState.camHudZoom * hudZoomScale);
					_lastHudZoomDelta = evalState.camHudZoom;
				}
				else
				{
					var hudDelta:Float = (evalState.camHudZoom - _lastHudZoomDelta) * hudZoomScale;
					if (Math.abs(hudDelta) > 0.00001)
					{
						camHUD.zoom = Math.max(0.15, camHUD.zoom + hudDelta);
						_lastHudZoomDelta = evalState.camHudZoom;
					}
				}
			}
			if (camGame != null)
			{
				camGame.angle = evalState.camGameAngle;
				if (useAbsoluteZoom)
				{
					camGame.zoom = Math.max(0.15, baseGameZoom + evalState.camGameZoom * gameZoomScale);
					_lastGameZoomDelta = evalState.camGameZoom;
				}
				else
				{
					var gameDelta:Float = (evalState.camGameZoom - _lastGameZoomDelta) * gameZoomScale;
					if (Math.abs(gameDelta) > 0.00001)
					{
						camGame.zoom = Math.max(0.15, camGame.zoom + gameDelta);
						_lastGameZoomDelta = evalState.camGameZoom;
					}
				}
			}
			if (evalState.camShake > 0.0005)
			{
				if (camGame != null) camGame.shake(evalState.camShake, 0.08, null, true);
				if (camHUD != null) camHUD.shake(evalState.camShake * 0.75, 0.08, null, true);
				_lastShakeActive = true;
			}
			else if (_lastShakeActive)
			{
				if (camGame != null) camGame.shake(0, 0.001, null, true);
				if (camHUD != null) camHUD.shake(0, 0.001, null, true);
				_lastShakeActive = false;
			}
		}

		// visual overlays (Stage dim, cinematic bars, screen flash)
		if (dimOverlay != null)
		{
			dimOverlay.alpha = Math.max(0.0, Math.min(1.0, evalState.stageDim));
			dimOverlay.visible = (dimOverlay.alpha > 0.002);
		}
		if (flashOverlay != null)
		{
			flashOverlay.alpha = Math.max(0.0, Math.min(1.0, evalState.camFlash));
			flashOverlay.visible = (flashOverlay.alpha > 0.002);
		}
		if (topBar != null && bottomBar != null)
		{
			var barH = Math.max(0.0, Math.min(hudH * 0.45, evalState.cinematicBars));
			if (barH > 0.5)
			{
				topBar.visible = true;
				bottomBar.visible = true;
				topBar.y = 0;
				topBar.scale.y = barH;
				topBar.updateHitbox();
				bottomBar.scale.y = barH;
				bottomBar.updateHitbox();
				bottomBar.y = hudH - barH;
			}
			else
			{
				topBar.visible = false;
				bottomBar.visible = false;
			}
		}

		// gLES-Safe uber shader FX (0% cost when neutral)
		var camsForFx:Array<FlxCamera> = (shaderCams != null) ? shaderCams : [camGame, camHUD];
		shaderFX.apply(evalState, elapsed, camsForFx);
	}

	public function applyToNote(
		note:Note,
		strum:StrumNote,
		songPosMs:Float,
		songSpeed:Float,
		hudW:Float,
		hudH:Float
	)
	{
		if (!isActive || note == null || strum == null) return;
		var isPlayer:Bool = note.mustPress;
		var lane:Int = note.noteData;
		var poses = isPlayer ? playerPoses : opponentPoses;
		if (lane < 0 || lane >= poses.length) return;
		var pose = poses[lane];
		var cols:Int = isPlayer ? basePlayerX.length : baseOpponentX.length;
		if (cols <= 0) cols = 4;

		var rawDelta:Float = note.strumTime - songPosMs;
		var strumCX = strum.x + strum.width * 0.5;
		var strumCY = strum.y + strum.height * 0.5;

		ModchartModifiers.computeNoteSample(
			evalState, isPlayer, lane, cols,
			rawDelta, songSpeed * note.multSpeed,
			strumCX, strumCY, pose,
			hudW, hudH, _lastBeat, _noteSample
		);

		if (note.copyX)
			note.x = (_noteSample.x - strum.width * 0.5) + note.offsetX;
		if (note.copyY)
		{
			note.y = (_noteSample.y - strum.height * 0.5) + note.offsetY + note.correctionOffset;
			if (strum.downScroll && note.isSustainNote)
			{
				var sWidth:Float = (note.mania == 3) ? Note.swagWidth : (160 * note.trackedScale);
				note.y -= (note.frameHeight * note.scale.y) - (sWidth * 0.5);
			}
		}
		if (note.copyAngle && !note.isSustainNote)
			note.angle = _noteSample.angle + note.offsetAngle;
		if (note.copyAlpha)
			note.alpha = _noteSample.alpha * note.multAlpha;

		if (!note.isSustainNote)
		{
			var baseSc:Float = note.trackedScale * (states.PlayState.isPixelStage ? states.PlayState.daPixelZoom : 1.0);
			note.scale.set(baseSc * _noteSample.scaleX, baseSc * _noteSample.scaleY);
		}
	}

	public function applyToVSliceTrail(
		trail:VSliceSustainTrail,
		strum:StrumNote,
		songPosMs:Float,
		songSpeed:Float,
		hudW:Float,
		hudH:Float
	):Bool
	{
		if (!isActive || trail == null || strum == null || trail.graphic == null) return false;
		var isPlayer:Bool = trail.mustPress;
		var lane:Int = trail.noteDirection;
		var poses = isPlayer ? playerPoses : opponentPoses;
		if (lane < 0 || lane >= poses.length) return false;
		var pose = poses[lane];

		// only switch to curved ribbon when path/angle/3D/scale modifiers are active
		var needsCurve = evalState.hasNotePathMods
			|| Math.abs(pose.direction - 90.0) > 0.25
			|| Math.abs(pose.scaleX - 1.0) > 0.01
			|| Math.abs(pose.scrollSpeed - 1.0) > 0.01;
		if (!needsCurve)
		{
			// restore default indices if previously curved
			trail.restoreDefaultIndicesIfCurved();
			return false;
		}

		var cols:Int = isPlayer ? basePlayerX.length : baseOpponentX.length;
		if (cols <= 0) cols = 4;

		var startT:Float = (trail.hitNote && !trail.missedNote && songPosMs > trail.strumTime) ? songPosMs : trail.strumTime;
		var endT:Float = trail.strumTime + trail.fullSustainLength;
		var remMs:Float = endT - startT;
		if (remMs <= 2.0)
		{
			trail.visible = false;
			return true;
		}

		var strumCX = strum.x + strum.width * 0.5;
		var strumCY = strum.y + strum.height * 0.5;
		var effSpeed:Float = songSpeed * ((trail.parentNote != null) ? trail.parentNote.multSpeed : 1.0);

		var SEGMENTS = 8;
		var ptsX:Array<Float> = [];
		var ptsY:Array<Float> = [];
		var ptsW:Array<Float> = [];
		var alphaAccum = 0.0;

		for (s in 0...(SEGMENTS + 1))
		{
			var frac = s / SEGMENTS;
			var tMs:Float = startT + remMs * frac;
			ModchartModifiers.computeNoteSample(
				evalState, isPlayer, lane, cols,
				tMs - songPosMs, effSpeed,
				strumCX, strumCY, pose,
				hudW, hudH, _lastBeat, _sustainSampleA
			);
			ptsX.push(_sustainSampleA.x);
			ptsY.push(_sustainSampleA.y);
			ptsW.push(Math.max(4.0, trail.width * 0.5 * Math.abs(_sustainSampleA.scaleX)));
			alphaAccum += _sustainSampleA.alpha;
		}

		trail.applyCurvedRibbon(ptsX, ptsY, ptsW);
		trail.alpha = (trail.missedNote ? 0.35 : 1.0) * (alphaAccum / (SEGMENTS + 1));
		trail.visible = (trail.alpha > 0.01);
		return true;
	}

	public function resetVisuals(
		playerStrums:FlxTypedGroup<StrumNote>,
		opponentStrums:FlxTypedGroup<StrumNote>,
		camGame:FlxCamera,
		camHUD:FlxCamera
	)
	{
		if (baselinesCaptured)
		{
			if (playerStrums != null)
			{
				for (i in 0...playerStrums.members.length)
				{
					var st = playerStrums.members[i];
					if (st == null || i >= basePlayerX.length) continue;
					st.x = basePlayerX[i];
					st.y = basePlayerY[i];
					st.angle = 0;
					st.direction = 90;
					st.downScroll = baseDownScroll;
					st.alpha = basePlayerAlpha[i];
					st.scale.set(basePlayerScaleX[i], basePlayerScaleY[i]);
				}
			}
			if (opponentStrums != null)
			{
				for (i in 0...opponentStrums.members.length)
				{
					var st = opponentStrums.members[i];
					if (st == null || i >= baseOpponentX.length) continue;
					st.x = baseOpponentX[i];
					st.y = baseOpponentY[i];
					st.angle = 0;
					st.direction = 90;
					st.downScroll = baseDownScroll;
					st.alpha = baseOpponentAlpha[i];
					st.scale.set(baseOpponentScaleX[i], baseOpponentScaleY[i]);
				}
			}
		}
		if (camHUD != null)
		{
			if (useScrollForHudOffset)
				camHUD.scroll.set(baseHudScrollX, baseHudScrollY);
			else
			{
				camHUD.x = baseHudCamX;
				camHUD.y = baseHudCamY;
			}
			camHUD.angle = 0;
			camHUD.alpha = 1;
			if (useAbsoluteZoom)
			{
				camHUD.zoom = Math.max(0.15, baseHudZoom);
				_lastHudZoomDelta = 0;
			}
			else if (Math.abs(_lastHudZoomDelta) > 0.00001)
			{
				camHUD.zoom -= _lastHudZoomDelta * hudZoomScale;
				_lastHudZoomDelta = 0;
			}
			camHUD.shake(0, 0.001, null, true);
		}
		if (camGame != null)
		{
			camGame.angle = 0;
			if (useAbsoluteZoom)
			{
				camGame.zoom = Math.max(0.15, baseGameZoom);
				_lastGameZoomDelta = 0;
			}
			else if (Math.abs(_lastGameZoomDelta) > 0.00001)
			{
				camGame.zoom -= _lastGameZoomDelta * gameZoomScale;
				_lastGameZoomDelta = 0;
			}
			camGame.shake(0, 0.001, null, true);
		}
		if (dimOverlay != null) { dimOverlay.alpha = 0; dimOverlay.visible = false; }
		if (flashOverlay != null) { flashOverlay.alpha = 0; flashOverlay.visible = false; }
		if (topBar != null) topBar.visible = false;
		if (bottomBar != null) bottomBar.visible = false;
		if (shaderFX != null) shaderFX.detach();
	}

	public function destroy()
	{
		if (shaderFX != null) shaderFX.destroy();
		shaderFX = null;
		dimOverlay = null;
		flashOverlay = null;
		topBar = null;
		bottomBar = null;
	}
}
