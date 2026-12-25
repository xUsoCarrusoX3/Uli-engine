package online.competitive;

/**
 * Psych Online FP v4 calculation (exact songDensity-based formula).
 */
class FunkinPoints
{
	public static function calcSongDensity(playerNonSustainTimesMs:Array<Float>, lengthMs:Float, playbackRate:Float):Float
	{
		if (playerNonSustainTimesMs == null || playerNonSustainTimesMs.length == 0 || lengthMs <= 0)
			return 0.0;
		var effRate = playbackRate > 0 ? playbackRate : 1.0;
		var lastTime:Float = -1000.0;
		var count:Int = 0;
		for (t in playerNonSustainTimesMs)
		{
			if (t <= lengthMs && (t - lastTime) > 10.0)
			{
				count++;
				lastTime = t;
			}
		}
		if (count == 0) return 0.0;
		return count / ((lengthMs / effRate) / 1000.0) / 2.0;
	}

	public static function fcalcFP(accuracy:Float, misses:Float, songDensity:Float, notesHit:Float, maxCombo:Float):Float
	{
		if (accuracy <= 0 || notesHit <= 0) return 0.0;
		var fp:Float = (1.0 + songDensity) * (notesHit / 200.0);
		fp *= 1.0 + maxCombo / 2000.0;
		fp *= Math.pow(accuracy, 3.0) / (1.0 + misses * 0.25);
		return fp;
	}

	public static function calcFP(accuracy:Float, misses:Float, songDensity:Float, notesHit:Float, maxCombo:Float):Float
	{
		return Math.ffloor(fcalcFP(accuracy, misses, songDensity, notesHit, maxCombo));
	}

	/** Checks whether gameplay modifiers allow Ranked/Competitive FP. */
	public static function areModifiersValidForFP(
		overchart:String,
		botplay:Bool,
		practice:Bool,
		instakill:Bool,
		healthGain:Float,
		healthLoss:Float
	):Bool
	{
		var oc = overchart != null ? StringTools.trim(overchart).toLowerCase() : 'off';
		if (oc != '' && oc != 'off' && oc != '0') return false;
		if (botplay || practice || instakill) return false;
		if (healthGain > 1.0001 || healthLoss < 0.9999) return false;
		return true;
	}
}
