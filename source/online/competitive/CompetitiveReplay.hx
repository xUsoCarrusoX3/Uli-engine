package online.competitive;

import backend.ClientPrefs;
import backend.Conductor;
import haxe.Json;
import online.competitive.CompetitiveClient.PendingRankPopup;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

using StringTools;

/**
 * Records, saves locally, plays back, and submits competitive replays compatible with online_server/competitive.js.
 */
class CompetitiveReplay
{
	public static var activeReplayData:Dynamic = null;
	public static var activeRecorder:CompetitiveRecorder = null;
	public static var activePlayer:CompetitiveReplayPlayer = null;
	public static var pendingPlayMode:Bool = false;

	public static function clearActive()
	{
		activeRecorder = null;
		activePlayer = null;
		if (!pendingPlayMode) activeReplayData = null;
	}

	public static function saveLocalReplay(songName:String, diffName:String, replayJson:String):String
	{
		#if sys
		try
		{
			if (!FileSystem.exists('replays'))
				FileSystem.createDirectory('replays');
			var safeSong = sanitizeName(songName);
			var safeDiff = sanitizeName(diffName).toUpperCase();
			var stamp = DateTools.format(Date.now(), "%Y-%m-%d_%H'%M'%S");
			var path = 'replays/MyReplay-${safeSong}-${safeDiff}-${stamp}.funkinreplay';
			File.saveContent(path, replayJson);
			return path;
		}
		catch (_:Dynamic) {}
		#end
		return '';
	}

	static function sanitizeName(raw:String):String
	{
		if (raw == null || raw.length == 0) return 'song';
		var sb = new StringBuf();
		for (i in 0...raw.length)
		{
			var c = raw.charCodeAt(i);
			var ok = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45 || c == 95;
			sb.addChar(ok ? c : 95);
		}
		return sb.toString();
	}
}

class CompetitiveRecorder
{
	public var inputs:Array<Array<Dynamic>> = [];
	public var chartHash:String = '';
	public var audioHash:String = '';
	public var canonicalJson:String = '';
	public var keys:Int = 4;
	public var portkeys:String = 'Off';
	public var overchart:String = 'Off';
	public var song:String = '';
	public var difficulty:String = 'Normal';
	public var modFolder:String = '';
	public var modUrl:String = '';
	public var opponentMode:Bool = false;
	public var isOnlineMatchPlay:Bool = false;
	public var botplayUsed:Bool = false;
	public var lengthMs:Int = 0;
	public var playerNoteTimes:Array<Float> = [];

	public function new(
		songObj:Dynamic,
		songName:String,
		diffName:String,
		modFolder:String,
		keyCount:Int,
		oppMode:Bool,
		audioPath:String,
		songLengthMs:Int,
		?prePortCanonicalJson:String = null,
		?prePortChartHash:String = null,
		isOnline:Bool = false,
		?onlineMirrorUrl:String = ''
	)
	{
		song = songName != null ? songName : 'Unknown';
		difficulty = diffName != null ? diffName : 'Normal';
		this.modFolder = modFolder != null ? modFolder : '';
		keys = keyCount > 0 ? keyCount : 4;
		opponentMode = oppMode;
		isOnlineMatchPlay = isOnline;
		lengthMs = songLengthMs;
		portkeys = isOnline
			? ((online.OnlineManager.matchPortKeys >= 1 && online.OnlineManager.matchPortKeys <= 9) ? '${online.OnlineManager.matchPortKeys}K' : 'Off')
			: Std.string(ClientPrefs.getGameplaySetting('portkeys'));
		overchart = isOnline
			? ((online.OnlineManager.matchOverchart > 0) ? '${online.OnlineManager.matchOverchart}'
				: ((online.OnlineManager.room != null && online.OnlineManager.room.overchart != null && online.OnlineManager.room.overchart > 0)
					? '${online.OnlineManager.room.overchart}' : 'Off'))
			: Std.string(ClientPrefs.getGameplaySetting('overchart'));

		if (prePortCanonicalJson != null && prePortCanonicalJson.length > 0 && prePortChartHash != null && prePortChartHash.length == 64)
		{
			canonicalJson = prePortCanonicalJson;
			chartHash = prePortChartHash;
		}
		else
		{
			var hashed = ChartHasher.hashChart(songObj, keys, lengthMs);
			chartHash = hashed.hash;
			canonicalJson = hashed.canonical;
		}
		#if sys
		if (modFolder != null && modFolder.length > 0)
			modUrl = online.mods.GameBananaClient.getLocalModUrl(modFolder);
		if ((modUrl == null || modUrl.length == 0) && onlineMirrorUrl != null && onlineMirrorUrl.length > 0)
			modUrl = online.mods.GameBananaClient.sanitizeMirrorUrl(onlineMirrorUrl);
		// Hash Inst.ogg off the main thread so PlayState.create() never stalls on large audio files
		if (audioPath != null && audioPath.length > 0)
		{
			var self = this;
			var pathCopy = audioPath;
			sys.thread.Thread.create(function() {
				var h = ChartHasher.computeAudioHash(pathCopy);
				if (h.length > 0)
					CompetitiveClient.queueMain(function() { self.audioHash = h; });
			});
		}
		#end

		// Extract non-sustain player note times for v4 songDensity & floor lengthMs to canonical chart end
		var parsed:Dynamic = try Json.parse(canonicalJson) catch (_:Dynamic) null;
		if (parsed != null)
		{
			if (parsed.lengthMs != null)
			{
				var cLen = Std.int(parsed.lengthMs);
				if (cLen > lengthMs) lengthMs = cLen;
			}
			if (Std.isOfType(parsed.notes, Array))
			{
				var targetSide = opponentMode ? 0 : 1;
				for (n in (cast parsed.notes : Array<Dynamic>))
				{
					if (n == null || !Std.isOfType(n, Array)) continue;
					var arr:Array<Dynamic> = cast n;
					if (arr.length < 5) continue;
					var side = Std.int(arr[4]);
					if (side != targetSide) continue;
					playerNoteTimes.push(Std.parseFloat(Std.string(arr[0])));
				}
			}
		}
	}

	public function recordLaneEvent(lane:Int, pressed:Bool, ?timeMs:Null<Float> = null)
	{
		if (inputs.length >= 120000) return;
		var t:Float = timeMs != null ? timeMs : Conductor.songPosition;
		var bind = keys == 4
			? (switch (lane) { case 0: 'note_left'; case 1: 'note_down'; case 2: 'note_up'; default: 'note_right'; })
			: '${keys}k_note_${lane + 1}';
		inputs.push([Math.round(t * 100) / 100, bind, pressed ? 0 : 1]);
	}

	public function finalizeAndSubmit(
		score:Int,
		accuracyRatio:Float,
		sicks:Int,
		goods:Int,
		bads:Int,
		shits:Int,
		misses:Int,
		maxCombo:Int,
		notesHitWeighted:Float,
		playbackRate:Float,
		queueGlobalPopup:Bool = true,
		botplayActive:Bool = false
	):PendingRankPopup
	{
		if (states.PlayState.chartingMode) return null;
		var accRatio = Math.isNaN(accuracyRatio) ? 0.0 : Math.max(0.0, Math.min(1.0, accuracyRatio));
		var accPct = Math.floor(accRatio * 10000) / 100;
		var canonicalObj:Dynamic = try Json.parse(canonicalJson) catch (_:Dynamic) null;
		var canonLen:Int = (canonicalObj != null && canonicalObj.lengthMs != null) ? Std.int(canonicalObj.lengthMs) : 0;
		if (canonLen > lengthMs) lengthMs = canonLen;
		var maxEvMs:Int = 0;
		for (ev in inputs)
		{
			if (ev != null && ev.length >= 1)
			{
				var et = Std.int(Math.ceil(Std.parseFloat(Std.string(ev[0]))));
				if (et > maxEvMs) maxEvMs = et;
			}
		}
		if (maxEvMs > lengthMs) lengthMs = maxEvMs;
		var density = FunkinPoints.calcSongDensity(playerNoteTimes, lengthMs, playbackRate);
		var estFP = FunkinPoints.calcFP(accRatio, misses, density, notesHitWeighted, maxCombo);

		var effBotplay:Bool = botplayUsed || botplayActive || (!isOnlineMatchPlay && ClientPrefs.getGameplaySetting('botplay') == true);
		var modsObj:Dynamic = {
			songspeed: isOnlineMatchPlay ? 1.0 : playbackRate,
			overchart: isOnlineMatchPlay ? ((overchart != null && overchart.length > 0) ? overchart : 'Off') : overchart,
			portkeys: portkeys,
			botplay: effBotplay,
			practice: isOnlineMatchPlay ? false : (ClientPrefs.getGameplaySetting('practice') == true),
			instakill: isOnlineMatchPlay ? false : (ClientPrefs.getGameplaySetting('instakill') == true),
			healthgain: isOnlineMatchPlay ? 1.0 : ClientPrefs.getGameplaySetting('healthgain'),
			healthloss: isOnlineMatchPlay ? 1.0 : ClientPrefs.getGameplaySetting('healthloss')
		};

		var baseChartKeys:Int = (canonicalObj != null && canonicalObj.keys != null) ? Std.int(canonicalObj.keys) : keys;
		var validMods = FunkinPoints.areModifiersValidForFP(
			overchart,
			modsObj.botplay,
			modsObj.practice,
			modsObj.instakill,
			Std.parseFloat(Std.string(modsObj.healthgain)),
			Std.parseFloat(Std.string(modsObj.healthloss)),
			portkeys,
			baseChartKeys
		);

		var isRankedLocal = false; // Server is authoritative for ranked status (prevents spoofed local Drive links)
		// In online play let the server accept charts already ranked/mirrored in its catalog even without a local link
		var hasValidSource = isOnlineMatchPlay || (modFolder.length == 0 || modUrl.length > 0);
		var hasToken = CompetitiveClient.getAuthToken().length > 0;
		var willSubmit = validMods && hasValidSource && accPct >= 5 && hasToken;
		var skipReason = '';
		if (!willSubmit)
		{
			if (!validMods) skipReason = 'Disallowed modifier';
			else if (!hasToken) skipReason = 'Not signed in';
			else if (!hasValidSource) skipReason = 'Missing mod link';
			else if (accPct < 5) skipReason = 'Accuracy below 5%';
			trace('[Competitive] Score not submitted: ' + skipReason);
		}

		var recSkin:String = online.OnlineManager.getSkin().trim();
		var recSkinModUrl:String = '';
		#if sys
		if (recSkin.length > 0)
		{
			var skSrc = online.OnlineCharPreviewUtil.findSkinSourceAnywhere(recSkin, modFolder);
			if (skSrc != null && skSrc.modFolder != null && skSrc.modFolder.length > 0)
				recSkinModUrl = online.mods.GameBananaClient.getLocalModUrl(skSrc.modFolder);
			if (recSkinModUrl.length == 0)
			{
				var sKey = online.OnlineCharPreviewUtil.sanitizeSkinKey(recSkin);
				if (sKey.length > 0)
				{
					var cachedUrlFile = mobile.StorageUtil.getModsCacheDirectory() + '_peer_skins/_online_skins/' + sKey + '/mod_url.txt';
					if (sys.FileSystem.exists(cachedUrlFile))
						recSkinModUrl = online.mods.GameBananaClient.sanitizeMirrorUrl(try sys.io.File.getContent(cachedUrlFile) catch (_:Dynamic) '');
				}
			}
		}
		#end

		var recBuildCommit:String = (backend.UpdateChecker.BUILD_GIT_HASH != null && backend.UpdateChecker.BUILD_GIT_HASH.length >= 7)
			? backend.UpdateChecker.BUILD_GIT_HASH.substr(0, 7).toLowerCase()
			: '';
		var recBuildHash:String = backend.UpdateChecker.ONLINE_INTEGRITY_HASH != null ? backend.UpdateChecker.ONLINE_INTEGRITY_HASH : '';
		var recBuildVer:String = states.MainMenuState.ulisegasVersion != null ? states.MainMenuState.ulisegasVersion : '';
		var recBuildPlat:String = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Desktop' #end;

		var payloadObj:Dynamic = {
			version: 4,
			player: ClientPrefs.data.onlineNickname != null && ClientPrefs.data.onlineNickname.length > 0
				? ClientPrefs.data.onlineNickname : 'Player',
			song: song,
			difficulty: difficulty,
			chart_hash: chartHash,
			audio_hash: audioHash,
			canonical_chart: canonicalObj,
			length_ms: lengthMs,
			keys: keys,
			portkeys: portkeys,
			opponent_mode: opponentMode,
			skin: recSkin,
			skin_mod_url: recSkinModUrl,
			build_version: recBuildVer,
			build_commit: recBuildCommit,
			build_hash: recBuildHash,
			build_platform: recBuildPlat,
			mod_url: modUrl,
			gameplay_modifiers: modsObj,
			ghost_tapping: ClientPrefs.data.ghostTapping,
			rating_offset: ClientPrefs.data.ratingOffset,
			safe_frames: ClientPrefs.data.safeFrames,
			note_offset: ClientPrefs.data.noteOffset,
			accuracy: accPct,
			score: score,
			sicks: sicks,
			goods: goods,
			bads: bads,
			shits: shits,
			misses: misses,
			max_combo: maxCombo,
			points: estFP,
			beat_time: Date.now().getTime(),
			inputs: inputs
		};

		if (accPct >= 5)
		{
			CompetitiveReplay.saveLocalReplay(song, difficulty, Json.stringify(payloadObj));
		}

		var popup:PendingRankPopup = {
			gainedPoints: 0,
			totalPoints: 0,
			climbedRanks: 0,
			ranked: isRankedLocal,
			pointsEarnedChart: estFP,
			verdict: willSubmit ? 'submitting' : (validMods ? 'local' : 'rejected_modifiers'),
			scoreId: '',
			chartHash: chartHash,
			song: song,
			difficulty: difficulty,
			accuracy: accPct,
			sicks: sicks,
			goods: goods,
			bads: bads,
			shits: shits,
			misses: misses,
			maxCombo: maxCombo,
			score: score,
			submitting: willSubmit,
			errorMsg: skipReason,
			updateRev: 0
		};

		if (willSubmit)
		{
			CompetitiveClient.submitReplayAsync(Json.stringify(payloadObj), function(res:Dynamic, err:String) {
				popup.submitting = false;
				if (res != null && res.ok == true)
				{
					popup.ranked = res.ranked == true;
					popup.gainedPoints = res.gainedPoints != null ? Std.parseFloat(Std.string(res.gainedPoints)) : 0;
					popup.totalPoints = res.totalPoints != null ? Std.parseFloat(Std.string(res.totalPoints)) : 0;
					popup.climbedRanks = res.climbedRanks != null ? Std.int(res.climbedRanks) : 0;
					popup.scoreId = res.scoreId != null ? Std.string(res.scoreId) : '';
					popup.verdict = res.verdict != null ? Std.string(res.verdict) : 'verified';
					popup.errorMsg = '';
					if (res.points != null)
						popup.pointsEarnedChart = Std.parseFloat(Std.string(res.points));
				}
				else
				{
					popup.verdict = 'error';
					popup.errorMsg = (err != null && err.length > 0) ? err : 'Submit failed';
					trace('[Competitive] Submit failed: ' + popup.errorMsg);
				}
				popup.updateRev++;
			});
		}

		if (queueGlobalPopup)
			CompetitiveClient.pendingPopup = popup;
		return popup;
	}
}

class CompetitiveReplayPlayer
{
	public var events:Array<Array<Dynamic>> = [];
	public var keys:Int = 4;
	public var noteOffsetDiff:Float = 0;

	public function new(replayData:Dynamic, localNoteOffset:Float)
	{
		if (replayData != null && Std.isOfType(replayData.inputs, Array))
		{
			for (ev in (cast replayData.inputs : Array<Dynamic>))
				if (ev != null && Std.isOfType(ev, Array)) events.push(cast ev);
		}
		keys = replayData != null && replayData.keys != null ? Std.int(replayData.keys) : 4;
		if (keys <= 0) keys = 4;
		var repOff:Float = replayData != null && replayData.note_offset != null ? Std.parseFloat(Std.string(replayData.note_offset)) : 0;
		if (!Math.isFinite(repOff)) repOff = 0;
		var locOff:Float = Math.isFinite(localNoteOffset) ? localNoteOffset : 0;
		noteOffsetDiff = locOff - repOff;
	}

	public function pollDueEvents(songPosMs:Float, onLane:(Int, Bool, Float)->Void)
	{
		var adj = songPosMs - noteOffsetDiff;
		while (events.length > 0)
		{
			var ev = events[0];
			var t = Std.parseFloat(Std.string(ev[0]));
			if (t > adj) break;
			events.shift();
			var lane = bindToLane(Std.string(ev[1]), keys);
			if (lane >= 0)
			{
				var pressed = Std.int(ev[2]) == 0;
				onLane(lane, pressed, t + noteOffsetDiff);
			}
		}
	}

	public static function bindToLane(bind:String, keyCount:Int):Int
	{
		var s = bind != null ? bind.toLowerCase() : '';
		if (s == 'note_left') return 0;
		if (s == 'note_down') return 1;
		if (s == 'note_up') return 2;
		if (s == 'note_right') return 3;
		var re = ~/^(?:\d+k_)?note_(\d+)$/;
		if (re.match(s))
		{
			var idx = Std.parseInt(re.matched(1)) - 1;
			if (idx >= 0 && idx < keyCount) return idx;
		}
		return -1;
	}
}
