package debug;

import flixel.FlxG;
import openfl.text.TextField;
import openfl.text.TextFormat;
import openfl.system.System;

#if cpp
@:cppFileCode('
#if defined(HX_WINDOWS)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef PSAPI_VERSION
#define PSAPI_VERSION 2
#endif
#include <windows.h>
#include <psapi.h>
#elif defined(__ANDROID__) || defined(__linux__) || defined(HX_LINUX)
#include <fcntl.h>
#include <unistd.h>
#include <stdlib.h>
#elif defined(__APPLE__)
#include <mach/mach.h>
#endif

static double _uli_get_process_rss_bytes() {
#if defined(HX_WINDOWS)
	PROCESS_MEMORY_COUNTERS_EX pmc;
	ZeroMemory(&pmc, sizeof(pmc));
	pmc.cb = sizeof(pmc);
	if (GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS*)&pmc, sizeof(pmc))) {
		SIZE_T bytes = pmc.WorkingSetSize > 0 ? pmc.WorkingSetSize : pmc.PrivateUsage;
		if (bytes > 0) return (double)bytes;
	}
#elif defined(__ANDROID__) || defined(__linux__) || defined(HX_LINUX)
	int fd = ::open("/proc/self/statm", O_RDONLY);
	if (fd >= 0) {
		char buf[128];
		ssize_t n = ::read(fd, buf, sizeof(buf) - 1);
		::close(fd);
		if (n > 0) {
			buf[n] = \'\\0\';
			char* p = buf;
			while (*p && *p != \' \' && *p != \'\\t\') ++p;
			while (*p == \' \' || *p == \'\\t\') ++p;
			unsigned long long rssPages = strtoull(p, NULL, 10);
			static long pageSize = 0;
			if (pageSize <= 0) pageSize = ::sysconf(_SC_PAGESIZE);
			if (pageSize <= 0) pageSize = 4096;
			if (rssPages > 0) return (double)rssPages * (double)pageSize;
		}
	}
#elif defined(__APPLE__)
	mach_task_basic_info info;
	mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
	if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) == KERN_SUCCESS) {
		if (info.resident_size > 0) return (double)info.resident_size;
	}
#endif
	return -1.0;
}
')
#end
class FPSCounter extends TextField
{
	/**
		The current frame rate, expressed using frames-per-second
	**/
	public var currentFPS(default, null):Int;

	public var memoryMegas(get, never):Float;

	public var memoryPeak(default, null):Float = 0.0;

	@:noCompletion private var times:Array<Float>;
	@:noCompletion private var _rawMemBytes:Float = 0.0;
	@:noCompletion private var _displayMemBytes:Float = 0.0;
	@:noCompletion private var _lastMemPollMs:Float = -1000.0;
	@:noCompletion private var _lastRenderedText:String = '';
	@:noCompletion private var _lastRenderedColor:Int = -1;
	#if mobile
	@:noCompletion private var _lastMobileFontSize:Int = -1;
	@:noCompletion private var _baseColor:Int = 0xFFFFFF;
	#end

	public function new(x:Float = 10, y:Float = 10, color:Int = 0x000000)
	{
		super();

		this.x = x;
		this.y = y;

		currentFPS = 0;
		selectable = false;
		mouseEnabled = false;
		#if mobile
		_baseColor = color;
		applyMobileLayout();
		var initSz:Int = computeMobileFontSize();
		_lastMobileFontSize = initSz;
		defaultTextFormat = new TextFormat("_sans", initSz, color, true);
		#else
		defaultTextFormat = new TextFormat("_sans", 14, color);
		#end
		autoSize = LEFT;
		multiline = true;
		text = "FPS: ";

		times = [];
	}

	#if mobile
	inline function applyMobileLayout()
	{
		var st = (stage != null) ? stage : openfl.Lib.current.stage;
		var sh:Float = (st != null && st.stageHeight > 0) ? st.stageHeight : 1080.0;
		var targetX:Float = Math.round(sh * 0.048);
		var targetY:Float = Math.round(sh * 0.020);
		if (x != targetX) x = targetX;
		if (y != targetY) y = targetY;
	}

	inline function computeMobileFontSize():Int
	{
		var st = (stage != null) ? stage : openfl.Lib.current.stage;
		var sh:Float = (st != null && st.stageHeight > 0) ? st.stageHeight : 1080.0;
		return Std.int(Math.max(17, Math.min(25, Math.round(sh * 0.020))));
	}
	#end

	@:noCompletion
	static inline function pollNativeProcessMemoryBytes():Float
	{
		#if cpp
		var nativeBytes:Float = untyped __cpp__('_uli_get_process_rss_bytes()');
		if (nativeBytes > 0)
			return nativeBytes;
		return cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_USAGE);
		#else
		return System.totalMemoryNumber;
		#end
	}

	public static function formatBytesLive(bytes:Float):String
	{
		if (bytes < 0) bytes = 0;
		inline function fmt2(val:Float):String
		{
			var scaled = Math.round(val * 100.0);
			var whole = Std.int(scaled / 100);
			var frac:Int = scaled - whole * 100;
			if (frac < 0) frac = -frac;
			return whole + '.' + (frac < 10 ? '0' + frac : '' + frac);
		}
		if (bytes >= 1073741824.0) // >= 1 GB
			return fmt2(bytes / 1073741824.0) + ' GB';
		if (bytes >= 1048576.0) // >= 1 MB
			return fmt2(bytes / 1048576.0) + ' MB';
		if (bytes >= 1024.0)
			return fmt2(bytes / 1024.0) + ' KB';
		return Std.int(bytes) + ' B';
	}

	// Event Handlers
	private override function __enterFrame(deltaTime:Float)
	{
		var now = haxe.Timer.stamp() * 1000.0;
		times.push(now);
		while (times.length > 0 && times[0] < now - 1000.0) times.shift();

		var unlockedFps:Bool = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.unlockFramerate);
		currentFPS = (unlockedFps || times.length < FlxG.updateFramerate) ? times.length : FlxG.updateFramerate;

		if (!visible) return;

		#if mobile
		applyMobileLayout();
		var wantSz:Int = computeMobileFontSize();
		if (wantSz != _lastMobileFontSize)
		{
			_lastMobileFontSize = wantSz;
			var fmt = new TextFormat("_sans", wantSz, _lastRenderedColor >= 0 ? _lastRenderedColor : _baseColor, true);
			defaultTextFormat = fmt;
			setTextFormat(fmt);
		}
		#end

		// Sample real OS process RAM at frame rate on desktop (~0.5us) and ~60Hz on mobile (~15us)
		var pollIntervalMs:Float = #if mobile 16.0 #else 0.0 #end;
		if (pollIntervalMs <= 0.0 || (now - _lastMemPollMs) >= pollIntervalMs || _rawMemBytes <= 0.0)
		{
			_rawMemBytes = pollNativeProcessMemoryBytes();
			_lastMemPollMs = now;
			if (_rawMemBytes > memoryPeak)
				memoryPeak = _rawMemBytes;
		}

		// smooth per-frame interpolation for real-time visual feedback at full display FPS
		if (_displayMemBytes <= 0.0)
		{
			_displayMemBytes = _rawMemBytes;
		}
		else
		{
			var dtSec = Math.max(0.001, Math.min(deltaTime / 1000.0, 0.1));
			var diff:Float = _rawMemBytes - _displayMemBytes;
			if (Math.abs(diff) < 4096.0)
				_displayMemBytes = _rawMemBytes;
			else
				_displayMemBytes += diff * Math.min(1.0, dtSec * 22.0);
		}

		updateText();
	}

	public dynamic function updateText() { // so people can override it in hscript
		var curBytes:Float = _displayMemBytes > 0 ? _displayMemBytes : memoryMegas;
		var nextText = 'FPS: ${currentFPS}'
			+ '\nMemory: ${formatBytesLive(curBytes)}';

		if (nextText != _lastRenderedText)
		{
			_lastRenderedText = nextText;
			text = nextText;
		}

		var lowFpsThresh:Float = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.unlockFramerate) ? 30.0 : (FlxG.drawFramerate * 0.5);
		var nextColor:Int = (currentFPS < lowFpsThresh) ? 0xFFFF0000 : 0xFFFFFFFF;
		if (nextColor != _lastRenderedColor)
		{
			_lastRenderedColor = nextColor;
			textColor = nextColor;
		}
	}

	inline function get_memoryMegas():Float
	{
		if (_rawMemBytes <= 0.0)
			_rawMemBytes = pollNativeProcessMemoryBytes();
		return _rawMemBytes;
	}
}
