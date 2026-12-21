package backend.modchart;

import flixel.tweens.FlxEase;
import backend.modchart.ModchartData.ModchartTrack;

class ModchartEasing
{
	public static final EASE_LIST:Array<String> = [
		'linear',
		'instant',
		'quadOut', 'quadIn', 'quadInOut',
		'cubeOut', 'cubeIn', 'cubeInOut',
		'quartOut', 'quartIn', 'quartInOut',
		'quintOut', 'quintIn', 'quintInOut',
		'sineOut', 'sineIn', 'sineInOut',
		'expoOut', 'expoIn', 'expoInOut',
		'circOut', 'circIn', 'circInOut',
		'backOut', 'backIn', 'backInOut',
		'elasticOut', 'elasticIn', 'elasticInOut',
		'bounceOut', 'bounceIn', 'bounceInOut',
		'smoothStepInOut', 'smootherStepInOut'
	];

	public static function evaluate(name:String, t:Float):Float
	{
		if (t <= 0.0) return 0.0;
		if (t >= 1.0) return 1.0;
		if (name == null) return t;
		return switch (name)
		{
			case 'instant', 'step': 1.0;
			case 'linear': t;
			case 'quadIn': FlxEase.quadIn(t);
			case 'quadOut': FlxEase.quadOut(t);
			case 'quadInOut': FlxEase.quadInOut(t);
			case 'cubeIn': FlxEase.cubeIn(t);
			case 'cubeOut': FlxEase.cubeOut(t);
			case 'cubeInOut': FlxEase.cubeInOut(t);
			case 'quartIn': FlxEase.quartIn(t);
			case 'quartOut': FlxEase.quartOut(t);
			case 'quartInOut': FlxEase.quartInOut(t);
			case 'quintIn': FlxEase.quintIn(t);
			case 'quintOut': FlxEase.quintOut(t);
			case 'quintInOut': FlxEase.quintInOut(t);
			case 'sineIn': FlxEase.sineIn(t);
			case 'sineOut': FlxEase.sineOut(t);
			case 'sineInOut': FlxEase.sineInOut(t);
			case 'expoIn': FlxEase.expoIn(t);
			case 'expoOut': FlxEase.expoOut(t);
			case 'expoInOut': FlxEase.expoInOut(t);
			case 'circIn': FlxEase.circIn(t);
			case 'circOut': FlxEase.circOut(t);
			case 'circInOut': FlxEase.circInOut(t);
			case 'backIn': FlxEase.backIn(t);
			case 'backOut': FlxEase.backOut(t);
			case 'backInOut': FlxEase.backInOut(t);
			case 'elasticIn': FlxEase.elasticIn(t);
			case 'elasticOut': FlxEase.elasticOut(t);
			case 'elasticInOut': FlxEase.elasticInOut(t);
			case 'bounceIn': FlxEase.bounceIn(t);
			case 'bounceOut': FlxEase.bounceOut(t);
			case 'bounceInOut': FlxEase.bounceInOut(t);
			case 'smoothStepInOut': FlxEase.smoothStepInOut(t);
			case 'smootherStepInOut': FlxEase.smootherStepInOut(t);
			default: FlxEase.quadOut(t);
		};
	}

	public static function evaluateTrack(track:ModchartTrack, curBeat:Float, defaultVal:Float):Float
	{
		if (track == null || track.muted || track.keyframes == null || track.keyframes.length == 0)
			return defaultVal;

		var kfs = track.keyframes;
		var n:Int = kfs.length;

		// after or at the last keyframe -> hold last keyframe's exact value
		if (curBeat >= kfs[n - 1].beat)
			return kfs[n - 1].value;

		// find the first keyframe after curBeat
		var nextIdx = 0;
		while (nextIdx < n && kfs[nextIdx].beat <= curBeat)
			nextIdx++;

		var nextKf = kfs[nextIdx];
		var prevVal:Float = (nextIdx > 0) ? kfs[nextIdx - 1].value : defaultVal;
		var prevBeat:Float = (nextIdx > 0) ? kfs[nextIdx - 1].beat : 0.0;

		if (nextKf.ease == 'instant' || nextKf.ease == 'step')
			return prevVal;

		var spanStart:Float;
		if (nextKf.duration > 0.0001)
		{
			var rawStart:Float = nextKf.beat - nextKf.duration;
			spanStart = (nextIdx > 0) ? Math.max(prevBeat, rawStart) : Math.max(0.0, rawStart);
		}
		else
		{
			// duration == 0: interpolate full span between keyframes, or snap if first keyframe
			if (nextIdx == 0)
				return defaultVal;
			spanStart = prevBeat;
		}

		if (curBeat <= spanStart)
			return prevVal;

		var dur:Float = nextKf.beat - spanStart;
		if (dur <= 0.0001)
			return nextKf.value;

		var t = (curBeat - spanStart) / dur;
		var e:Float = evaluate(nextKf.ease, t);
		return prevVal + (nextKf.value - prevVal) * e;
	}
}
