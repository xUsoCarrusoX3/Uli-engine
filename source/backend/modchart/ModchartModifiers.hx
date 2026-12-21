package backend.modchart;

import backend.modchart.ModchartData.ModchartProject;

class LaneModState
{
	public var strumX:Float = 0;
	public var strumY:Float = 0;
	public var strumZ:Float = 0;
	public var strumAngle:Float = 0;
	public var strumScaleX:Float = 1;
	public var strumScaleY:Float = 1;
	public var strumAlpha:Float = 1;
	public var noteAlpha:Float = 1;
	public var flip:Float = 0;
	public var invert:Float = 0;

	public var drunk:Float = 0;
	public var tipsy:Float = 0;
	public var bumpy:Float = 0;
	public var tornado:Float = 0;
	public var beat:Float = 0;
	public var zigzag:Float = 0;
	public var confusion:Float = 0;
	public var dizzy:Float = 0;
	public var orbit:Float = 0;
	public var hidden:Float = 0;
	public var sudden:Float = 0;
	public var blink:Float = 0;

	public var reverse:Float = 0;
	public var centered:Float = 0;
	public var direction:Float = 0;
	public var scrollSpeed:Float = 1;
	public var boost:Float = 0;
	public var brake:Float = 0;
	public var wave:Float = 0;
	public var boomerang:Float = 0;

	public function new() {}

	public inline function reset()
	{
		strumX = 0;
		strumY = 0;
		strumZ = 0;
		strumAngle = 0;
		strumScaleX = 1;
		strumScaleY = 1;
		strumAlpha = 1;
		noteAlpha = 1;
		flip = 0;
		invert = 0;

		drunk = 0;
		tipsy = 0;
		bumpy = 0;
		tornado = 0;
		beat = 0;
		zigzag = 0;
		confusion = 0;
		dizzy = 0;
		orbit = 0;
		hidden = 0;
		sudden = 0;
		blink = 0;

		reverse = 0;
		centered = 0;
		direction = 0;
		scrollSpeed = 1;
		boost = 0;
		brake = 0;
		wave = 0;
		boomerang = 0;
	}
}

class StrumPoseResult
{
	public var x:Float = 0;
	public var y:Float = 0;
	public var z:Float = 0;
	public var perspectiveScale:Float = 1;
	public var angle:Float = 0;
	public var scaleX:Float = 1;
	public var scaleY:Float = 1;
	public var alpha:Float = 1;
	public var direction:Float = 90;
	public var effectiveDownScroll:Bool = false;
	public var reverseRatio:Float = 0;
	public var scrollSpeed:Float = 1;

	public function new() {}
}

class NoteSampleResult
{
	public var x:Float = 0;
	public var y:Float = 0;
	public var scaleX:Float = 1;
	public var scaleY:Float = 1;
	public var angle:Float = 0;
	public var alpha:Float = 1;

	public function new() {}
}

class ModchartEvalState
{
	public static inline final MAX_COLS:Int = 9;

	public var playerLanes:Array<LaneModState>;
	public var opponentLanes:Array<LaneModState>;

	// global modifiers
	public var swapSides:Float = 0;
	public var drunkSpeed:Float = 1;
	public var tipsySpeed:Float = 1;
	public var rotateX:Float = 0;
	public var rotateY:Float = 0;
	public var rotateZ:Float = 0;

	// camera & stage
	public var camHudX:Float = 0;
	public var camHudY:Float = 0;
	public var camHudAngle:Float = 0;
	public var camHudZoom:Float = 0;
	public var camHudAlpha:Float = 1;
	public var camGameAngle:Float = 0;
	public var camGameZoom:Float = 0;
	public var camShake:Float = 0;
	public var camFlash:Float = 0;
	public var cinematicBars:Float = 0;
	public var stageDim:Float = 0;

	// shader FX
	public var fxChromatic:Float = 0;
	public var fxGlitch:Float = 0;
	public var fxBarrel:Float = 0;
	public var fxWave:Float = 0;
	public var fxPixelate:Float = 0;
	public var fxVignette:Float = 0;
	public var fxHue:Float = 0;
	public var fxSaturation:Float = 1;
	public var fxInvert:Float = 0;

	// fast dirty flags so Note / sustain loops skip heavy math when inactive
	public var hasNotePathMods:Bool = false;
	public var hasAnyShaderFX:Bool = false;

	public function new()
	{
		playerLanes = [for (_ in 0...MAX_COLS) new LaneModState()];
		opponentLanes = [for (_ in 0...MAX_COLS) new LaneModState()];
	}

	public function reset()
	{
		for (i in 0...MAX_COLS)
		{
			playerLanes[i].reset();
			opponentLanes[i].reset();
		}
		swapSides = 0;
		drunkSpeed = 1;
		tipsySpeed = 1;
		rotateX = 0;
		rotateY = 0;
		rotateZ = 0;

		camHudX = 0;
		camHudY = 0;
		camHudAngle = 0;
		camHudZoom = 0;
		camHudAlpha = 1;
		camGameAngle = 0;
		camGameZoom = 0;
		camShake = 0;
		camFlash = 0;
		cinematicBars = 0;
		stageDim = 0;

		fxChromatic = 0;
		fxGlitch = 0;
		fxBarrel = 0;
		fxWave = 0;
		fxPixelate = 0;
		fxVignette = 0;
		fxHue = 0;
		fxSaturation = 1;
		fxInvert = 0;

		hasNotePathMods = false;
		hasAnyShaderFX = false;
	}

	public inline function getLane(isPlayer:Bool, lane:Int):LaneModState
	{
		var idx:Int = lane < 0 ? 0 : (lane >= MAX_COLS ? MAX_COLS - 1 : lane);
		return isPlayer ? playerLanes[idx] : opponentLanes[idx];
	}
}

class ModchartModifiers
{
	static inline final DEG2RAD:Float = 0.017453292519943295;
	static inline final FOV_DIST:Float = 900.0;

	public static function evaluateProject(proj:ModchartProject, curBeat:Float, cols:Int, out:ModchartEvalState)
	{
		out.reset();
		if (proj == null || proj.tracks == null || proj.tracks.length == 0)
			return;

		var numCols:Int = cols < 1 ? 4 : (cols > ModchartEvalState.MAX_COLS ? ModchartEvalState.MAX_COLS : cols);

		for (tr in proj.tracks)
		{
			if (tr == null || tr.muted || tr.keyframes == null || tr.keyframes.length == 0)
				continue;

			var defVal:Float = ModchartData.getDefaultValue(tr.mod);
			var v:Float = ModchartEasing.evaluateTrack(tr, curBeat, defVal);
			var delta:Float = v - defVal;

			switch (tr.mod)
			{
				// global parameters
				case 'swapSides': out.swapSides += v;
				case 'drunkSpeed': out.drunkSpeed *= v;
				case 'tipsySpeed': out.tipsySpeed *= v;
				case 'rotateX': out.rotateX += v;
				case 'rotateY': out.rotateY += v;
				case 'rotateZ': out.rotateZ += v;

				// camera & stage
				case 'camHudX': out.camHudX += v;
				case 'camHudY': out.camHudY += v;
				case 'camHudAngle': out.camHudAngle += v;
				case 'camHudZoom': out.camHudZoom += v;
				case 'camHudAlpha': out.camHudAlpha *= v;
				case 'camGameAngle': out.camGameAngle += v;
				case 'camGameZoom': out.camGameZoom += v;
				case 'camShake': out.camShake = Math.max(out.camShake, v);
				case 'camFlash': out.camFlash = Math.max(out.camFlash, v);
				case 'cinematicBars': out.cinematicBars = Math.max(out.cinematicBars, v);
				case 'stageDim': out.stageDim = Math.max(out.stageDim, v);

				// shaders FX
				case 'fxChromatic': out.fxChromatic += v;
				case 'fxGlitch': out.fxGlitch = Math.max(out.fxGlitch, v);
				case 'fxBarrel': out.fxBarrel += v;
				case 'fxWave': out.fxWave = Math.max(out.fxWave, v);
				case 'fxPixelate': out.fxPixelate = Math.max(out.fxPixelate, v);
				case 'fxVignette': out.fxVignette = Math.max(out.fxVignette, v);
				case 'fxHue': out.fxHue += v;
				case 'fxSaturation': out.fxSaturation *= v;
				case 'fxInvert': out.fxInvert = Math.max(out.fxInvert, v);

				default:
					// per-lane modifiers
					for (side in 0...2)
					{
						var isP = (side == 1);
						var arr = isP ? out.playerLanes : out.opponentLanes;
						for (lane in 0...numCols)
						{
							if (!ModchartData.targetMatchesLane(tr.target, isP, lane)) continue;
							var lm = arr[lane];
							switch (tr.mod)
							{
								case 'strumX': lm.strumX += v;
								case 'strumY': lm.strumY += v;
								case 'strumZ': lm.strumZ += v;
								case 'strumAngle': lm.strumAngle += v;
								case 'strumScaleX': lm.strumScaleX *= v;
								case 'strumScaleY': lm.strumScaleY *= v;
								case 'strumAlpha': lm.strumAlpha *= v;
								case 'noteAlpha': lm.noteAlpha *= v;
								case 'flip': lm.flip += v;
								case 'invert': lm.invert += v;
								case 'drunk': lm.drunk += v;
								case 'tipsy': lm.tipsy += v;
								case 'bumpy': lm.bumpy += v;
								case 'tornado': lm.tornado += v;
								case 'beat': lm.beat += v;
								case 'zigzag': lm.zigzag += v;
								case 'confusion': lm.confusion += v;
								case 'dizzy': lm.dizzy += v;
								case 'orbit': lm.orbit += v;
								case 'hidden': lm.hidden = Math.max(lm.hidden, v);
								case 'sudden': lm.sudden = Math.max(lm.sudden, v);
								case 'blink': lm.blink = Math.max(lm.blink, v);
								case 'reverse': lm.reverse += v;
								case 'centered': lm.centered += v;
								case 'direction': lm.direction += v;
								case 'scrollSpeed': lm.scrollSpeed *= v;
								case 'boost': lm.boost += v;
								case 'brake': lm.brake += v;
								case 'wave': lm.wave += v;
								case 'boomerang': lm.boomerang += v;
							}
						}
					}
					if (Math.abs(delta) > 0.0001)
					{
						switch (tr.mod)
						{
							case 'drunk', 'bumpy', 'tornado', 'beat', 'zigzag', 'dizzy', 'orbit',
								'hidden', 'sudden', 'blink', 'boost', 'brake', 'wave', 'boomerang',
								'noteAlpha', 'strumZ', 'strumScaleX', 'strumScaleY':
								out.hasNotePathMods = true;
						}
					}
			}
		}

		if (Math.abs(out.rotateX) > 0.001 || Math.abs(out.rotateY) > 0.001 || Math.abs(out.rotateZ) > 0.001)
			out.hasNotePathMods = true;

		out.hasAnyShaderFX = (Math.abs(out.fxChromatic) > 0.0002
			|| out.fxGlitch > 0.001
			|| Math.abs(out.fxBarrel) > 0.001
			|| out.fxWave > 0.0002
			|| out.fxPixelate > 0.001
			|| out.fxVignette > 0.001
			|| Math.abs(out.fxHue) > 0.1
			|| Math.abs(out.fxSaturation - 1.0) > 0.005
			|| out.fxInvert > 0.001);
	}

	static inline function project3D(
		px:Float, py:Float, pz:Float,
		cx:Float, cy:Float,
		rxDeg:Float, ryDeg:Float, rzDeg:Float,
		outArr:Array<Float>
	)
	{
		var x:Float = px - cx;
		var y:Float = py - cy;
		var z:Float = pz;

		if (Math.abs(rzDeg) > 0.001)
		{
			var r:Float = rzDeg * DEG2RAD;
			var cs = Math.cos(r);
			var sn = Math.sin(r);
			var nx:Float = x * cs - y * sn;
			var ny:Float = x * sn + y * cs;
			x = nx;
			y = ny;
		}
		if (Math.abs(rxDeg) > 0.001)
		{
			var r:Float = rxDeg * DEG2RAD;
			var cs = Math.cos(r);
			var sn = Math.sin(r);
			var ny:Float = y * cs - z * sn;
			var nz:Float = y * sn + z * cs;
			y = ny;
			z = nz;
		}
		if (Math.abs(ryDeg) > 0.001)
		{
			var r:Float = ryDeg * DEG2RAD;
			var cs = Math.cos(r);
			var sn = Math.sin(r);
			var nx:Float = x * cs + z * sn;
			var nz:Float = -x * sn + z * cs;
			x = nx;
			z = nz;
		}

		var denom:Float = FOV_DIST + z;
		if (denom < 120.0) denom = 120.0;
		var persp = FOV_DIST / denom;
		outArr[0] = cx + x * persp;
		outArr[1] = cy + y * persp;
		outArr[2] = persp;
	}

	static var _projBuf:Array<Float> = [0.0, 0.0, 1.0];

	static inline function beatImpulse(curBeat:Float):Float
	{
		var f:Float = curBeat - Math.floor(curBeat);
		var sign:Float = (Math.floor(curBeat) % 2 == 0) ? 1.0 : -1.0;
		// sharp punch at start of beat that decays over first 40% of beat
		var env:Float = (f < 0.4) ? Math.sin((1.0 - f / 0.4) * Math.PI * 0.5) : 0.0;
		return sign * env * env;
	}

	public static function computeStrumPose(
		state:ModchartEvalState,
		isPlayer:Bool,
		lane:Int,
		totalCols:Int,
		baseX:Float,
		baseY:Float,
		baseDownScroll:Bool,
		isMiddleScroll:Bool,
		hudW:Float,
		hudH:Float,
		laneSpacing:Float,
		curBeat:Float,
		out:StrumPoseResult
	)
	{
		var lm = state.getLane(isPlayer, lane);
		var cx = hudW * 0.5;
		var cy = hudH * 0.5;

		// base X + flip + invert + SwapSides (auto-safe in middlescroll)
		var x:Float = baseX + lm.strumX;
		var halfSpan = (totalCols - 1) * 0.5;
		if (Math.abs(lm.flip) > 0.0001)
		{
			var distFromCenter = (halfSpan - lane) * 2.0 * laneSpacing;
			x += distFromCenter * lm.flip;
		}
		if (Math.abs(lm.invert) > 0.0001)
		{
			var pairSign:Float = (lane % 2 == 0) ? 1.0 : -1.0;
			if (lane == totalCols - 1 && totalCols % 2 == 1) pairSign = 0;
			x += pairSign * laneSpacing * lm.invert;
		}
		if (!isMiddleScroll && Math.abs(state.swapSides) > 0.0001)
		{
			var sideShift:Float = (hudW * 0.5) * (isPlayer ? -1.0 : 1.0);
			x += sideShift * state.swapSides;
		}

		// base Y + reverse (auto-adapts to upscroll & downscroll) + centered
		var upY = 50.0;
		var downY = hudH - 150.0;
		var baseRev:Float = baseDownScroll ? 1.0 : 0.0;
		var rev:Float = baseRev + (1.0 - 2.0 * baseRev) * lm.reverse;
		// mirror vertical offset direction automatically when downscroll is active so inward/outward motion stays on-screen
		var ySign:Float = baseDownScroll ? -1.0 : 1.0;
		var y:Float = upY + (downY - upY) * rev + (lm.strumY * ySign);

		// preserve custom baseY offsets relative to standard upY/downY
		var stdBaseY:Float = baseDownScroll ? downY : upY;
		y += (baseY - stdBaseY);

		if (Math.abs(lm.centered) > 0.0001)
		{
			var midY = hudH * 0.5 - 56.0;
			y = y + (midY - y) * lm.centered;
		}

		var z:Float = lm.strumZ;

		// receptor-level continuous waves (Tipsy, drunk at d=0, beat, orbit)
		if (Math.abs(lm.tipsy) > 0.0001)
		{
			y += Math.cos(curBeat * 1.8 * state.tipsySpeed + lane * 1.4) * 32.0 * lm.tipsy;
		}
		if (Math.abs(lm.drunk) > 0.0001)
		{
			x += Math.cos(curBeat * 1.6 * state.drunkSpeed + lane * 0.75) * 44.0 * lm.drunk;
		}
		if (Math.abs(lm.beat) > 0.0001)
		{
			x += beatImpulse(curBeat) * 60.0 * lm.beat;
		}
		if (Math.abs(lm.orbit) > 0.0001)
		{
			var orbAng = curBeat * 1.5 + lane * (Math.PI * 2.0 / Math.max(1, totalCols));
			var orbRad = 46.0 * lm.orbit;
			x += Math.cos(orbAng) * orbRad;
			y += Math.sin(orbAng) * orbRad;
		}

		// 4. 3D perspective projection
		var persp = 1.0;
		if (Math.abs(z) > 0.01 || Math.abs(state.rotateX) > 0.001 || Math.abs(state.rotateY) > 0.001 || Math.abs(state.rotateZ) > 0.001)
		{
			project3D(x + 56.0, y + 56.0, z, cx, cy, state.rotateX, state.rotateY, state.rotateZ, _projBuf);
			x = _projBuf[0] - 56.0;
			y = _projBuf[1] - 56.0;
			persp = _projBuf[2];
		}

		// angle & direction
		var ang:Float = lm.strumAngle + state.rotateZ;
		if (Math.abs(lm.confusion) > 0.0001)
			ang += curBeat * 90.0 * lm.confusion;

		out.x = x;
		out.y = y;
		out.z = z;
		out.perspectiveScale = persp;
		out.angle = ang;
		out.scaleX = lm.strumScaleX * persp;
		out.scaleY = lm.strumScaleY * persp;
		out.alpha = Math.max(0.0, Math.min(1.0, lm.strumAlpha));
		out.direction = 90.0 + lm.direction;
		out.reverseRatio = rev;
		out.effectiveDownScroll = (rev >= 0.5);
		out.scrollSpeed = lm.scrollSpeed;
	}

	public static function computeNoteSample(
		state:ModchartEvalState,
		isPlayer:Bool,
		lane:Int,
		totalCols:Int,
		rawTimeDeltaMs:Float, // strumTime - songPosition (>0 = approaching)
		baseSongSpeed:Float,
		strumCenterX:Float,
		strumCenterY:Float,
		strumPose:StrumPoseResult,
		hudW:Float,
		hudH:Float,
		curBeat:Float,
		out:NoteSampleResult
	)
	{
		var lm = state.getLane(isPlayer, lane);
		var speed:Float = baseSongSpeed * lm.scrollSpeed;
		var dist = 0.45 * rawTimeDeltaMs * speed; // >0 = ahead of receptor

		// non-linear scroll speed modifiers (Boost, brake, wave, boomerang)
		if (Math.abs(lm.boost) > 0.0001 && dist > 0)
		{
			var dNorm = dist / 450.0;
			dist += (dNorm * dNorm) * 180.0 * lm.boost;
		}
		if (Math.abs(lm.brake) > 0.0001 && dist > 0)
		{
			var dNorm = Math.min(2.5, dist / 450.0);
			dist -= (dNorm * dNorm * 0.5) * 180.0 * lm.brake;
		}
		if (Math.abs(lm.wave) > 0.0001)
		{
			dist += Math.sin(dist * 0.012 + curBeat * 2.0) * 55.0 * lm.wave;
		}
		if (Math.abs(lm.boomerang) > 0.0001 && dist > 0)
		{
			var bNorm = dist / 420.0;
			dist = dist + Math.sin(bNorm * Math.PI) * 180.0 * lm.boomerang * (bNorm < 1.0 ? -1.0 : 0.35);
		}

		// signed travel direction: upscroll travels downward from +Y (dir=90 => +sin), downscroll from -Y
		var signedDist:Float = strumPose.effectiveDownScroll ? -dist : dist;
		var radDir:Float = strumPose.direction * DEG2RAD;
		var dx:Float = Math.cos(radDir) * signedDist;
		var dy:Float = Math.sin(radDir) * signedDist;
		var dz = 0.0;

		// spatial waves along distance (zero at dist==0 so note hits receptor center)
		var dFade = Math.min(1.0, Math.abs(dist) / 80.0);

		if (Math.abs(lm.drunk) > 0.0001)
		{
			var w0 = Math.cos(curBeat * 1.6 * state.drunkSpeed + lane * 0.75);
			var wd = Math.cos(curBeat * 1.6 * state.drunkSpeed + lane * 0.75 + dist * 0.0075);
			dx += (wd - w0) * 58.0 * lm.drunk;
		}
		if (Math.abs(lm.tornado) > 0.0001)
		{
			var phase = (lane / Math.max(1, totalCols)) * Math.PI * 2.0;
			var t0 = Math.sin(phase);
			var td = Math.sin(phase + dist * 0.0085);
			dx += (td - t0) * 75.0 * lm.tornado;
		}
		if (Math.abs(lm.zigzag) > 0.0001)
		{
			var p:Float = (dist * 0.0045) % 2.0;
			if (p < 0) p += 2.0;
			var tri:Float = (p < 1.0) ? (p * 2.0 - 1.0) : (3.0 - p * 2.0);
			dx += tri * 64.0 * lm.zigzag * dFade;
		}
		if (Math.abs(lm.bumpy) > 0.0001)
		{
			dz += Math.sin(dist * 0.011 + curBeat * 2.2) * 140.0 * lm.bumpy * dFade;
		}
		if (Math.abs(lm.beat) > 0.0001)
		{
			dx += beatImpulse(curBeat) * Math.sin(dist * 0.009) * 55.0 * lm.beat * dFade;
		}
		if (Math.abs(lm.orbit) > 0.0001)
		{
			var ang0 = curBeat * 1.5 + lane * (Math.PI * 2.0 / Math.max(1, totalCols));
			var angD = ang0 + dist * 0.0055;
			var rad = 48.0 * lm.orbit;
			dx += (Math.cos(angD) - Math.cos(ang0)) * rad;
			dy += (Math.sin(angD) - Math.sin(ang0)) * rad;
		}

		var px:Float = strumCenterX + dx;
		var py:Float = strumCenterY + dy;
		var persp = 1.0;

		if (Math.abs(dz) > 0.01 || Math.abs(state.rotateX) > 0.001 || Math.abs(state.rotateY) > 0.001 || Math.abs(state.rotateZ) > 0.001)
		{
			// project relative to strum's already-projected center using local 3D delta
			project3D(strumCenterX + dx, strumCenterY + dy, strumPose.z + dz, hudW * 0.5, hudH * 0.5, state.rotateX, state.rotateY, state.rotateZ, _projBuf);
			// blend with strum center at dist=0 so hit alignment stays exact
			var origX:Float = strumCenterX;
			var origY:Float = strumCenterY;
			project3D(origX, origY, strumPose.z, hudW * 0.5, hudH * 0.5, state.rotateX, state.rotateY, state.rotateZ, _projBuf2);
			px = strumCenterX + (_projBuf[0] - _projBuf2[0]);
			py = strumCenterY + (_projBuf[1] - _projBuf2[1]);
			persp = (_projBuf2[2] > 0.01) ? (_projBuf[2] / _projBuf2[2]) : 1.0;
		}

		// alpha modifiers (NoteAlpha, hidden, sudden, blink)
		var a:Float = strumPose.alpha * lm.noteAlpha;
		if (lm.hidden > 0.001 && dist > 0)
		{
			var hZone = 120.0 + 260.0 * lm.hidden;
			if (dist < hZone)
			{
				var fade = Math.max(0.0, (dist - 50.0) / Math.max(1.0, hZone - 50.0));
				a *= (1.0 - lm.hidden) + lm.hidden * fade;
			}
		}
		if (lm.sudden > 0.001 && dist > 0)
		{
			var sZone = 460.0 - 260.0 * lm.sudden;
			if (dist > sZone)
			{
				var fade = Math.max(0.0, 1.0 - (dist - sZone) / 140.0);
				a *= (1.0 - lm.sudden) + lm.sudden * fade;
			}
		}
		if (lm.blink > 0.001)
		{
			var bWave = 0.5 + 0.5 * Math.sin(curBeat * Math.PI * 2.0 * lm.blink);
			a *= bWave;
		}

		var ang:Float = (strumPose.direction - 90.0) + strumPose.angle;
		if (Math.abs(lm.dizzy) > 0.0001)
			ang += dist * 0.35 * lm.dizzy;

		out.x = px;
		out.y = py;
		out.scaleX = strumPose.scaleX * persp;
		out.scaleY = strumPose.scaleY * persp;
		out.angle = ang;
		out.alpha = Math.max(0.0, Math.min(1.0, a));
	}

	static var _projBuf2:Array<Float> = [0.0, 0.0, 1.0];
}
