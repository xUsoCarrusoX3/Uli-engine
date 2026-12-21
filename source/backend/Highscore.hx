package backend;

class Highscore
{
	public static var weekScores:Map<String, Int> = new Map();
	public static var songScores:Map<String, Int> = new Map<String, Int>();
	public static var songRating:Map<String, Float> = new Map<String, Float>();
	public static var songRanks:Map<String, String> = new Map<String, String>();

	// Pending Freeplay badge reveal animation when returning from a song that earned a new/higher rank
	public static var pendingRankRevealKey:String = null;
	public static var pendingRankRevealRank:String = null;

	public static function rankPriority(rank:Null<String>):Int
	{
		if (rank == null) return -1;
		return switch (rank)
		{
			case 'PERFECT_GOLD': 5;
			case 'PERFECT': 4;
			case 'EXCELLENT': 3;
			case 'GREAT': 2;
			case 'GOOD': 1;
			case 'SHIT': 0;
			default: -1;
		};
	}

	public static function getRankColor(rank:Null<String>):Int
	{
		return switch (rank)
		{
			case 'PERFECT_GOLD': 0xFFFFB619;
			case 'PERFECT': 0xFFFF58B4;
			case 'EXCELLENT': 0xFFFDCB42;
			case 'GREAT': 0xFFEAF6FF;
			case 'GOOD': 0xFFEF8764;
			case 'SHIT': 0xFF6044FF;
			default: 0xFF86EFAC;
		};
	}

	public static function getRankAnimName(rank:Null<String>):Null<String>
	{
		return switch (rank)
		{
			case 'PERFECT_GOLD': 'PERFECTSICK';
			case 'PERFECT': 'PERFECT';
			case 'EXCELLENT': 'EXCELLENT';
			case 'GREAT': 'GREAT';
			case 'GOOD': 'GOOD';
			case 'SHIT': 'LOSS';
			default: null;
		};
	}

	public static function getRankSoundName(rank:Null<String>):String
	{
		return switch (rank)
		{
			case 'PERFECT_GOLD' | 'PERFECT': 'ranks/rankinperfect';
			case 'EXCELLENT' | 'GREAT' | 'GOOD': 'ranks/rankinnormal';
			default: 'ranks/rankinbad';
		};
	}

	public static function resetSong(song:String, diff:Int = 0)
	{
		var daSong:String = getScoreKey(song, diff);
		songScores.set(daSong, 0);
		songRating.set(daSong, 0);
		songRanks.remove(daSong);
		FlxG.save.data.songScores = songScores;
		FlxG.save.data.songRating = songRating;
		FlxG.save.data.songRanks = songRanks;
		FlxG.save.flush();
	}

	public static function resetWeek(week:String, diff:Int = 0)
	{
		var daWeek:String = formatSong(week, diff);
		setWeekScore(daWeek, 0);
	}

	public static function saveScore(song:String, score:Int = 0, ?diff:Int = 0, ?rating:Float = -1)
	{
		if(song == null) return;
		var daSong:String = getScoreKey(song, diff);

		var shouldSave = !songScores.exists(daSong) || songScores.get(daSong) < score;
		if (shouldSave)
		{
			songScores.set(daSong, score);
			FlxG.save.data.songScores = songScores;
			if (rating >= 0)
			{
				songRating.set(daSong, rating);
				FlxG.save.data.songRating = songRating;
			}
			FlxG.save.flush();
		}
	}

	public static function saveRank(song:String, rank:Null<String>, ?diff:Int = 0):Bool
	{
		if (song == null || rankPriority(rank) < 0) return false;
		return saveRankByKey(getScoreKey(song, diff), rank);
	}

	public static function saveRankByKey(daSong:String, rank:Null<String>):Bool
	{
		if (daSong == null || daSong.length == 0) return false;
		var nextPrio:Int = rankPriority(rank);
		if (nextPrio < 0) return false;

		var curPrio:Int = songRanks.exists(daSong) ? rankPriority(songRanks.get(daSong)) : -1;
		if (nextPrio > curPrio)
		{
			songRanks.set(daSong, rank);
			FlxG.save.data.songRanks = songRanks;
			FlxG.save.flush();
			pendingRankRevealKey = daSong;
			pendingRankRevealRank = rank;
			return true;
		}
		return false;
	}

	public static function saveScoreByDiffName(song:String, diffName:String, score:Int = 0, ?rating:Float = -1, ?rank:Null<String> = null):Bool
	{
		if (song == null) return false;
		var daSong:String = getScoreKeyByDiffName(song, diffName);
		var changed = false;

		if (!songScores.exists(daSong) || songScores.get(daSong) < score)
		{
			songScores.set(daSong, score);
			FlxG.save.data.songScores = songScores;
			if (rating >= 0)
			{
				songRating.set(daSong, rating);
				FlxG.save.data.songRating = songRating;
			}
			FlxG.save.flush();
			changed = true;
		}
		if (rank != null && saveRankByKey(daSong, rank))
			changed = true;
		return changed;
	}

	public static function saveWeekScore(week:String, score:Int = 0, ?diff:Int = 0)
	{
		var daWeek:String = formatSong(week, diff);

		if (weekScores.exists(daWeek))
		{
			if (weekScores.get(daWeek) < score)
				setWeekScore(daWeek, score);
		}
		else setWeekScore(daWeek, score);
	}

	/**
	 * YOU SHOULD FORMAT SONG WITH formatSong() BEFORE TOSSING IN SONG VARIABLE
	 */
	static function setScore(song:String, score:Int)
	{
		// Reminder that I don't need to format this song, it should come formatted!
		songScores.set(song, score);
		FlxG.save.data.songScores = songScores;
		FlxG.save.flush();
	}
	static function setWeekScore(week:String, score:Int)
	{
		// Reminder that I don't need to format this song, it should come formatted!
		weekScores.set(week, score);
		FlxG.save.data.weekScores = weekScores;
		FlxG.save.flush();
	}

	static function setRating(song:String, rating:Float)
	{
		// Reminder that I don't need to format this song, it should come formatted!
		songRating.set(song, rating);
		FlxG.save.data.songRating = songRating;
		FlxG.save.flush();
	}

	public static function formatSong(song:String, diff:Int):String
	{
		return Paths.formatToSongPath(song) + Difficulty.getFilePath(diff);
	}

	public static function formatSongByDiffName(song:String, diffName:String):String
	{
		var postfix = '';
		if (diffName != null && diffName.length > 0 && Paths.formatToSongPath(diffName) != Paths.formatToSongPath(Difficulty.getDefault()))
			postfix = Paths.formatToSongPath('-' + diffName);
		return Paths.formatToSongPath(song) + postfix;
	}

	public static function getScoreKey(song:String, diff:Int):String
	{
		var base:String = formatSong(song, diff);
		var vt:String = (VSliceModCompat.activeVoiceTrack != null) ? VSliceModCompat.activeVoiceTrack.trim().toLowerCase() : '';
		if (vt.length > 0 && vt != 'default')
			return base + '::' + vt;
		return base;
	}

	public static function getScoreKeyByDiffName(song:String, diffName:String, ?voiceTrack:String = null):String
	{
		var base:String = formatSongByDiffName(song, diffName);
		var vtRaw:String = (voiceTrack != null) ? voiceTrack : VSliceModCompat.activeVoiceTrack;
		var vt:String = (vtRaw != null) ? vtRaw.trim().toLowerCase() : '';
		if (vt.length > 0 && vt != 'default')
			return base + '::' + vt;
		return base;
	}

	public static function getScore(song:String, diff:Int):Int
	{
		var daSong:String = getScoreKey(song, diff);
		return songScores.exists(daSong) ? songScores.get(daSong) : 0;
	}

	public static function getRating(song:String, diff:Int):Float
	{
		var daSong:String = getScoreKey(song, diff);
		return songRating.exists(daSong) ? songRating.get(daSong) : 0;
	}

	public static function getRank(song:String, diff:Int):Null<String>
	{
		var daSong:String = getScoreKey(song, diff);
		return songRanks.exists(daSong) ? songRanks.get(daSong) : null;
	}

	public static function getRankByDiffName(song:String, diffName:String, ?voiceTrack:String = ''):Null<String>
	{
		if (song == null) return null;
		var daSong:String = getScoreKeyByDiffName(song, diffName, voiceTrack);
		return songRanks.exists(daSong) ? songRanks.get(daSong) : null;
	}

	public static function getWeekScore(week:String, diff:Int):Int
	{
		var daWeek:String = formatSong(week, diff);
		return weekScores.exists(daWeek) ? weekScores.get(daWeek) : 0;
	}

	public static function load()
	{
		if (FlxG.save == null || FlxG.save.data == null) return;
		try
		{
			if (FlxG.save.data.weekScores != null && Std.isOfType(FlxG.save.data.weekScores, haxe.ds.StringMap))
				weekScores = FlxG.save.data.weekScores;
		}
		catch (_:Dynamic) {}

		try
		{
			if (FlxG.save.data.songScores != null && Std.isOfType(FlxG.save.data.songScores, haxe.ds.StringMap))
				songScores = FlxG.save.data.songScores;
		}
		catch (_:Dynamic) {}

		try
		{
			if (FlxG.save.data.songRating != null && Std.isOfType(FlxG.save.data.songRating, haxe.ds.StringMap))
				songRating = FlxG.save.data.songRating;
		}
		catch (_:Dynamic) {}

		try
		{
			if (FlxG.save.data.songRanks != null && Std.isOfType(FlxG.save.data.songRanks, haxe.ds.StringMap))
				songRanks = FlxG.save.data.songRanks;
		}
		catch (_:Dynamic) {}
	}
}