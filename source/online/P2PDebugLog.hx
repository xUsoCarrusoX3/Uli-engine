package online;

#if sys
import sys.FileSystem;
import sys.io.File;
import sys.thread.Mutex;
#end

using StringTools;

class P2PDebugLog
{
	static inline final MAX_LOG_BYTES:Int = 4 * 1024 * 1024;
	static inline final KEEP_TAIL_BYTES:Int = 1024 * 1024;

	#if sys
	static var _mutex:Mutex = new Mutex();
	static var _initialized:Bool = false;
	static var _enabled:Bool = true;
	static var _logPath:String = '';
	static var _throttleMap:Map<String, Float> = new Map();

	static function ensureInitLocked()
	{
		if (_initialized) return;
		_initialized = true;
		try
		{
			var envVal:String = Sys.getEnv('ULI_P2P_LOG');
			if (envVal != null && envVal.trim() == '0')
			{
				_enabled = false;
				return;
			}
			#if android
			_logPath = mobile.StorageUtil.getModsCacheDirectory() + 'p2p_debug.log';
			#else
			var exeDir = '';
			try { exeDir = haxe.io.Path.directory(Sys.programPath()); } catch (_:Dynamic) {}
			var dir:String = (exeDir != null && exeDir.length > 0) ? (exeDir + '/logs') : 'logs';
			if (!FileSystem.exists(dir)) FileSystem.createDirectory(dir);
			_logPath = dir + '/p2p_debug.log';
			#end
			var parent:String = haxe.io.Path.directory(_logPath);
			if (parent != null && parent.length > 0 && !FileSystem.exists(parent))
				FileSystem.createDirectory(parent);
			var plat:String = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Other' #end;
			writeLineLocked('INFO', 'BOOT', 'platform=$plat path=$_logPath');
		}
		catch (_:Dynamic)
		{
			_enabled = false;
		}
	}

	static function formatStamp():String
	{
		var d = Date.now();
		inline function p2(n:Int):String return n < 10 ? ('0' + n) : Std.string(n);
		var ms = Std.int(Math.floor((Sys.time() % 1.0) * 1000.0));
		if (ms < 0) ms = 0;
		var msStr:String = ms < 10 ? ('00' + ms) : (ms < 100 ? ('0' + ms) : Std.string(ms));
		return '${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())} ${p2(d.getHours())}:${p2(d.getMinutes())}:${p2(d.getSeconds())}.$msStr';
	}

	static function writeLineLocked(level:String, tag:String, msg:String)
	{
		if (!_enabled || _logPath.length == 0) return;
		try
		{
			if (FileSystem.exists(_logPath))
			{
				var sz:Int = FileSystem.stat(_logPath).size;
				if (sz > MAX_LOG_BYTES)
				{
					var full = File.getBytes(_logPath);
					var start:Int = full.length > KEEP_TAIL_BYTES ? (full.length - KEEP_TAIL_BYTES) : 0;
					var nl = -1;
					for (i in start...full.length)
					{
						if (full.get(i) == 10) { nl = i + 1; break; }
					}
					if (nl > start && nl < full.length) start = nl;
					var tail = full.sub(start, full.length - start);
					File.saveBytes(_logPath, tail);
				}
			}
			var clean:String = (msg != null ? msg : '').replace('\r', ' ').replace('\n', ' | ');
			if (clean.length > 1200) clean = clean.substr(0, 1200) + '...';
			var f = File.append(_logPath, false);
			f.writeString('[${formatStamp()}][$level][$tag] $clean\n');
			f.close();
		}
		catch (_:Dynamic) {}
	}
	#end

	public static function info(tag:String, msg:String)
	{
		#if sys
		_mutex.acquire();
		ensureInitLocked();
		if (_enabled) writeLineLocked('INFO', tag, msg);
		_mutex.release();
		#end
	}

	public static function warn(tag:String, msg:String)
	{
		#if sys
		_mutex.acquire();
		ensureInitLocked();
		if (_enabled) writeLineLocked('WARN', tag, msg);
		_mutex.release();
		#end
	}

	public static function infoThrottled(key:String, minIntervalSec:Float, tag:String, msg:String)
	{
		#if sys
		_mutex.acquire();
		ensureInitLocked();
		if (_enabled)
		{
			var now = Sys.time();
			var last:Null<Float> = _throttleMap.get(key);
			if (last == null || (now - last) >= minIntervalSec)
			{
				_throttleMap.set(key, now);
				if (Lambda.count(_throttleMap) > 128)
					_throttleMap.clear();
				writeLineLocked('INFO', tag, msg);
			}
		}
		_mutex.release();
		#end
	}

	public static function getLogPath():String
	{
		#if sys
		_mutex.acquire();
		ensureInitLocked();
		var p = _logPath;
		_mutex.release();
		return p;
		#else
		return '';
		#end
	}
}
