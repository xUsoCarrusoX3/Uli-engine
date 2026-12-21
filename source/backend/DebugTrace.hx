package backend;

import haxe.Timer;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.io.FileOutput;
#end

// runtime trace logger (writes logs/debug_trace.log)
class DebugTrace
{
	public static var enabled:Bool = true;
	public static var echoConsole:Bool = false;

	static var _initialized:Bool = false;
	static var _startTime:Float = 0.0;
	static var _logPath:String = null;
	static var _firstPlayUpdateLogged:Bool = false;
	static var _firstPlayDrawLogged:Bool = false;
	#if sys
	static var _fileOut:FileOutput = null;
	#end

	public static function init(?forceConsole:Bool = false)
	{
		if (_initialized) return;
		_initialized = true;
		_startTime = Timer.stamp();

		var hasConsoleFlag:Bool = forceConsole;
		#if sys
		try
		{
			var args = Sys.args();
			if (args != null)
			{
				for (a in args)
				{
					if (a == '--console' || a == '-console' || a == '--debug-trace' || a == '--trace')
						hasConsoleFlag = true;
				}
			}
		}
		catch (_:Dynamic) {}
		#end

		#if (cpp && windows)
		echoConsole = Native.initRuntimeConsole(hasConsoleFlag);
		#elseif sys
		echoConsole = true;
		#end

		#if sys
		try
		{
			var dir = 'logs';
			if (!FileSystem.exists(dir))
				FileSystem.createDirectory(dir);
			_logPath = dir + '/debug_trace.log';
			_fileOut = File.write(_logPath, false);
			writeRaw('=== Uli Engine DebugTrace Session ===');
		}
		catch (_:Dynamic) { _logPath = null; _fileOut = null; }
		#end

		code('BOOT', 'console=' + echoConsole);
	}

	public static function resetPlayFrameFlags()
	{
		_firstPlayUpdateLogged = false;
		_firstPlayDrawLogged = false;
	}

	public static function markFirstPlayUpdate()
	{
		if (_firstPlayUpdateLogged) return;
		_firstPlayUpdateLogged = true;
		code('PS:FIRST_UP');
	}

	public static function markFirstPlayDraw()
	{
		if (_firstPlayDrawLogged) return;
		_firstPlayDrawLogged = true;
		code('PS:FIRST_DRW');
	}

	public static function code(tag:String, ?detail:String = null)
	{
		if (!enabled) return;
		if (!_initialized) init();

		var dtMs = Std.int(Math.max(0.0, (Timer.stamp() - _startTime) * 1000.0));
		var secStr = Std.string(dtMs / 1000.0);
		var line:String = '[T:' + tag + (detail != null && detail.length > 0 ? ' ' + detail : '') + '] +' + secStr + 's';
		writeRaw(line);
	}

	static function writeRaw(line:String)
	{
		#if sys
		if (echoConsole)
		{
			try
			{
				Sys.println(line);
				Sys.stdout().flush();
			}
			catch (_:Dynamic) {}
		}
		if (_fileOut != null)
		{
			try
			{
				_fileOut.writeString(line + '\n');
				_fileOut.flush();
			}
			catch (_:Dynamic) {}
		}
		#else
		trace(line);
		#end
	}

	public static function shutdown()
	{
		#if sys
		if (_fileOut != null)
		{
			try { _fileOut.flush(); _fileOut.close(); } catch (_:Dynamic) {}
			_fileOut = null;
		}
		#end
	}
}
