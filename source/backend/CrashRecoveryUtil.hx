package backend;

import haxe.Json;
import openfl.system.System;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

typedef CrashRecoveryReport =
{
	var kind:String; // 'oom', 'mod_script', 'missing_asset', 'crash', 'unclean_exit'
	var causeCode:String;
	var summary:String;
	var fullTrace:String;
	var state:String;
	var song:String;
	var mod:String;
	var ramMb:Int;
	var timestamp:String;
}

// crash and unclean-exit tracking
class CrashRecoveryUtil
{
	static var _checkedThisBoot:Bool = false;
	static var _pendingReport:CrashRecoveryReport = null;
	static var _curState:String = 'Startup';
	static var _curSong:String = '';
	static var _curMod:String = '';

	static function getCrashDir():String
	{
		#if android
		try
		{
			var root = mobile.StorageUtil.getStorageDirectory();
			if (root != null && root.length > 0)
			{
				if (!root.endsWith('/')) root += '/';
				return root + 'crash/';
			}
		}
		catch (_:Dynamic) {}
		#end
		return './crash/';
	}

	static inline function getSessionMarkerPath():String
		return getCrashDir() + 'session_active.json';

	static inline function getLastCrashPath():String
		return getCrashDir() + 'last_crash.json';

	public static function getApproxRamMb():Int
	{
		try
		{
			var osMb:Int = Native.getProcessMemoryMb();
			if (osMb > 0) return osMb;
		}
		catch (_:Dynamic) {}
		try
		{
			var bytes:Float = cast System.totalMemory;
			if (!Math.isNaN(bytes) && bytes > 0)
				return Std.int(Math.round(bytes / (1024.0 * 1024.0)));
		}
		catch (_:Dynamic) {}
		return 0;
	}

	static function ensureDir()
	{
		#if sys
		try
		{
			var d = getCrashDir();
			if (!FileSystem.exists(d)) FileSystem.createDirectory(d);
		}
		catch (_:Dynamic) {}
		#end
	}

	static function pruneOldCrashLogs(dir:String, maxTxtKeep:Int = 3)
	{
		#if sys
		try
		{
			if (dir == null || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
			var txts:Array<{path:String, mtime:Float}> = [];
			for (entry in FileSystem.readDirectory(dir))
			{
				if (entry == null) continue;
				if (entry == '.pending_crash.txt' || entry.toLowerCase().endsWith('.tmp'))
				{
					try FileSystem.deleteFile(dir + entry) catch (_:Dynamic) {}
					continue;
				}
				if (entry.toLowerCase().endsWith('.txt'))
				{
					var fp:String = dir + entry;
					var mt:Float = 0;
					try mt = FileSystem.stat(fp).mtime.getTime() catch (_:Dynamic) {}
					txts.push({path: fp, mtime: mt});
				}
			}
			if (txts.length > maxTxtKeep)
			{
				txts.sort(function(a, b) return (a.mtime > b.mtime) ? -1 : ((a.mtime < b.mtime) ? 1 : 0));
				for (i in maxTxtKeep...txts.length)
					try FileSystem.deleteFile(txts[i].path) catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		#end
	}

	static function classifyCrash(errMsg:String, stackStr:String, modName:String):String
	{
		var low:String = ((errMsg != null ? errMsg : '') + ' ' + (stackStr != null ? stackStr : '')).toLowerCase();
		if (low.indexOf('out of memory') >= 0 || low.indexOf('bad_alloc') >= 0 || low.indexOf('memory allocation') >= 0 || ~/\boom(?:_kill)?\b/.match(low))
			return 'oom';
		if (low.indexOf('.hx:') >= 0 && (low.indexOf('hscript') >= 0 || low.indexOf('funkinlua') >= 0 || low.indexOf('codename') >= 0 || low.indexOf('.lua') >= 0 || low.indexOf('.hxc') >= 0))
			return 'mod_script';
		if (low.indexOf('could not open') >= 0 || low.indexOf('file not found') >= 0 || low.indexOf('missing') >= 0 || low.indexOf('no such file') >= 0)
			return 'missing_asset';
		if (modName != null && modName.trim().length > 0 && (low.indexOf('null object') >= 0 || low.indexOf('invalid field') >= 0))
			return 'mod_script';
		return 'crash';
	}

	public static function initSession()
	{
		#if sys
		if (_checkedThisBoot) return;
		_checkedThisBoot = true;
		ensureDir();
		pruneOldCrashLogs(getCrashDir());

		var crashPath = getLastCrashPath();
		var markerPath = getSessionMarkerPath();

		if (FileSystem.exists(crashPath))
		{
			try
			{
				var raw = File.getContent(crashPath);
				var obj:Dynamic = Json.parse(raw);
				if (obj != null)
				{
					_pendingReport = {
						kind: obj.kind != null ? Std.string(obj.kind) : 'crash',
						causeCode: obj.causeCode != null ? Std.string(obj.causeCode) : 'CRASH',
						summary: obj.summary != null ? Std.string(obj.summary) : 'Unexpected error',
						fullTrace: obj.fullTrace != null ? Std.string(obj.fullTrace) : '',
						state: obj.state != null ? Std.string(obj.state) : '',
						song: obj.song != null ? Std.string(obj.song) : '',
						mod: obj.mod != null ? Std.string(obj.mod) : '',
						ramMb: obj.ramMb != null ? Std.int(obj.ramMb) : 0,
						timestamp: obj.timestamp != null ? Std.string(obj.timestamp) : ''
					};
				}
			}
			catch (_:Dynamic) {}
			try { FileSystem.deleteFile(crashPath); } catch (_:Dynamic) {}
			try { if (FileSystem.exists(markerPath)) FileSystem.deleteFile(markerPath); } catch (_:Dynamic) {}
		}
		else if (FileSystem.exists(markerPath))
		{
			try
			{
				var raw = File.getContent(markerPath);
				var obj:Dynamic = Json.parse(raw);
				if (obj != null)
				{
					var prevRam:Int = obj.ramMb != null ? Std.int(obj.ramMb) : 0;
					var prevMod:String = obj.mod != null ? Std.string(obj.mod) : '';
					var prevSong:String = obj.song != null ? Std.string(obj.song) : '';
					var prevState:String = obj.state != null ? Std.string(obj.state) : 'Gameplay';
					#if android
					var likelyOom = (prevRam >= 420 || prevState == 'PlayState');
					// swiping the app away in menus leaves session_active.json, only report OOM or PlayState kills
					var shouldReport:Bool = likelyOom;
					#else
					var likelyOom = (prevRam >= 2400);
					// normal window closes leave session_active.json, real crashes go to last_crash.json
					var shouldReport:Bool = likelyOom;
					#end
					if (shouldReport)
					{
						_pendingReport = {
							kind: likelyOom ? 'oom' : 'unclean_exit',
							causeCode: likelyOom ? 'OOM_KILL' : 'UNCLEAN_EXIT',
							summary: likelyOom
								? 'Process terminated by OS memory manager (~${prevRam} MB RAM)'
								: 'Previous session ended unexpectedly in $prevState',
							fullTrace: 'Unclean exit detected on restart.\nLast state: $prevState\nSong: ${prevSong.length > 0 ? prevSong : "None"}\nMod: ${prevMod.length > 0 ? prevMod : "Base Game"}\nLast recorded RAM: ${prevRam} MB',
							state: prevState,
							song: prevSong,
							mod: prevMod,
							ramMb: prevRam,
							timestamp: obj.timestamp != null ? Std.string(obj.timestamp) : ''
						};
					}
				}
			}
			catch (_:Dynamic) {}
			try { FileSystem.deleteFile(markerPath); } catch (_:Dynamic) {}
		}

		if (_pendingReport != null)
		{
			try
			{
				var pr = _pendingReport;
				var det:String = 'Cause: ${pr.causeCode} | State: ${pr.state} | Song: ${pr.song} | Mod: ${pr.mod} | RAM: ~${pr.ramMb} MB\n'
					+ (pr.fullTrace != null ? pr.fullTrace : pr.summary);
				online.OnlineManager.recordDiag(pr.kind != null ? pr.kind : 'crash', pr.summary, det);
			}
			catch (_:Dynamic) {}
		}

		recordContext('Startup', '', '');
		#end
	}

	public static function recordContext(stateName:String, ?songName:String = '', ?modName:String = '')
	{
		_curState = (stateName != null && stateName.length > 0) ? stateName : _curState;
		if (songName != null) _curSong = songName;
		if (modName != null) _curMod = modName;
		NativeCrashGuard.setBreadcrumb('State=$_curState | Song=$_curSong | Mod=$_curMod');
		#if sys
		try
		{
			ensureDir();
			var payload = {
				state: _curState,
				song: _curSong,
				mod: _curMod,
				ramMb: getApproxRamMb(),
				timestamp: Date.now().toString()
			};
			File.saveContent(getSessionMarkerPath(), Json.stringify(payload));
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function recordCaughtCrash(errMsg:String, stackStr:String)
	{
		#if sys
		try
		{
			ensureDir();
			var curMod:String = _curMod;
			try
			{
				if ((curMod == null || curMod.length == 0) && Mods.currentModDirectory != null)
					curMod = Mods.currentModDirectory;
			}
			catch (_:Dynamic) {}

			var kind:String = classifyCrash(errMsg, stackStr, curMod);
			var firstLine = '';
			if (stackStr != null && stackStr.trim().length > 0)
			{
				var lines = stackStr.split('\n');
				for (l in lines)
				{
					var t = l.trim();
					if (t.length > 0) { firstLine = t; break; }
				}
			}
			var summary:String = (firstLine.length > 0 ? (firstLine + ' — ') : '') + (errMsg != null ? errMsg : 'Error');
			if (summary.length > 140) summary = summary.substr(0, 137) + '...';

			var payload:CrashRecoveryReport = {
				kind: kind,
				causeCode: kind.toUpperCase(),
				summary: summary,
				fullTrace: (errMsg != null ? errMsg : '') + '\n\n' + (stackStr != null ? stackStr : ''),
				state: _curState,
				song: _curSong,
				mod: curMod != null ? curMod : '',
				ramMb: getApproxRamMb(),
				timestamp: Date.now().toString()
			};
			File.saveContent(getLastCrashPath(), Json.stringify(payload));
			var mp = getSessionMarkerPath();
			if (FileSystem.exists(mp)) FileSystem.deleteFile(mp);
		}
		catch (_:Dynamic) {}
		#end
	}

	// uses previous session_active.json so native crashes keep the state/song/mod from before restart
	public static function recordPreviousNativeCrash(errMsg:String, stackStr:String)
	{
		#if sys
		try
		{
			ensureDir();
			var prevState = 'Unknown';
			var prevSong = '';
			var prevMod = '';
			var prevRam = 0;
			var mp = getSessionMarkerPath();
			if (FileSystem.exists(mp))
			{
				try
				{
					var obj:Dynamic = Json.parse(File.getContent(mp));
					if (obj != null)
					{
						if (obj.state != null && Std.string(obj.state).length > 0) prevState = Std.string(obj.state);
						if (obj.song != null) prevSong = Std.string(obj.song);
						if (obj.mod != null) prevMod = Std.string(obj.mod);
						if (obj.ramMb != null) prevRam = Std.int(obj.ramMb);
					}
				}
				catch (_:Dynamic) {}
				try { FileSystem.deleteFile(mp); } catch (_:Dynamic) {}
			}

			var kind:String = classifyCrash(errMsg, stackStr, prevMod);
			var firstLine = '';
			if (stackStr != null && stackStr.trim().length > 0)
			{
				for (l in stackStr.split('\n'))
				{
					var t = l.trim();
					if (t.length > 0) { firstLine = t; break; }
				}
			}
			var summary:String = (firstLine.length > 0 ? (firstLine + ' — ') : '') + (errMsg != null ? errMsg : 'Error');
			if (summary.length > 140) summary = summary.substr(0, 137) + '...';

			var payload:CrashRecoveryReport = {
				kind: kind,
				causeCode: kind.toUpperCase(),
				summary: summary,
				fullTrace: (errMsg != null ? errMsg : '') + '\n\n' + (stackStr != null ? stackStr : ''),
				state: prevState,
				song: prevSong,
				mod: prevMod,
				ramMb: prevRam,
				timestamp: Date.now().toString()
			};
			File.saveContent(getLastCrashPath(), Json.stringify(payload));
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function markCleanExit()
	{
		#if (cpp && android)
		try AndroidCrashHandler.markCleanExit() catch (_:Dynamic) {}
		#end
		#if sys
		try
		{
			var mp = getSessionMarkerPath();
			if (FileSystem.exists(mp)) FileSystem.deleteFile(mp);
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function hasPendingRecovery():Bool
		return _pendingReport != null;

	public static function consumePendingRecovery():CrashRecoveryReport
	{
		var r = _pendingReport;
		_pendingReport = null;
		return r;
	}
}
