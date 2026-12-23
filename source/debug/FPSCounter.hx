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

	public static final BUILD_GIT_HASH:String = backend.BuildInfoMacro.getBuildGitHash();
	public static final BUILD_GIT_COMMIT_COUNT:Int = backend.BuildInfoMacro.getBuildGitCommitCount();

	@:noCompletion private static inline var FRAME_RING_SIZE:Int = 240;

	@:noCompletion private var times:Array<Float>;
	@:noCompletion private var _frameDeltasMs:haxe.ds.Vector<Float>;
	@:noCompletion private var _frameRingIdx:Int = 0;
	@:noCompletion private var _frameRingCount:Int = 0;
	@:noCompletion private var _lastFrameStampMs:Float = -1.0;
	@:noCompletion private var _onePercentLowFPS:Int = 0;
	@:noCompletion private var _lastDetailedRefreshMs:Float = -1000.0;
	@:noCompletion private var _lastDetailedMode:Bool = false;
	@:noCompletion private var _rawMemBytes:Float = 0.0;
	@:noCompletion private var _displayMemBytes:Float = 0.0;
	@:noCompletion private var _lastMemPollMs:Float = -1000.0;
	@:noCompletion private var _lastRenderedText:String = '';
	@:noCompletion private var _lastRenderedColor:Int = -1;
	@:noCompletion private var _baseColor:Int = 0xFFFFFF;
	@:noCompletion private var _detailedBg:openfl.display.Shape = null;
	@:noCompletion private var _bgLastW:Float = -1.0;
	@:noCompletion private var _bgLastH:Float = -1.0;
	@:noCompletion private var _bgLastX:Float = -9999.0;
	@:noCompletion private var _bgLastY:Float = -9999.0;
	#if mobile
	@:noCompletion private var _lastMobileFontSize:Int = -1;
	#end

	public function new(x:Float = 10, y:Float = 10, color:Int = 0x000000)
	{
		super();

		this.x = x;
		this.y = y;

		currentFPS = 0;
		selectable = false;
		mouseEnabled = false;
		_baseColor = color;
		#if mobile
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
		_frameDeltasMs = new haxe.ds.Vector<Float>(FRAME_RING_SIZE);
		_lastDetailedMode = isDetailedEnabled();
	}

	inline function isDetailedEnabled():Bool
	{
		return backend.ClientPrefs.data != null && backend.ClientPrefs.data.detailedFPS;
	}

	public function refreshMode():Void
	{
		var wantDetailed:Bool = isDetailedEnabled();
		_lastDetailedMode = wantDetailed;
		_lastRenderedText = '';
		_lastRenderedColor = -1;
		_lastDetailedRefreshMs = -1000.0;
		filters = null;
		#if mobile
		var sz:Int = computeMobileFontSize();
		_lastMobileFontSize = sz;
		var fmt = new TextFormat("_sans", sz, _baseColor, true);
		#else
		var fmt = new TextFormat("_sans", 14, _baseColor);
		#end
		defaultTextFormat = fmt;
		setTextFormat(fmt);
		if (!wantDetailed && _detailedBg != null)
			_detailedBg.visible = false;
		if (visible)
			updateText();
		else if (_detailedBg != null)
			_detailedBg.visible = false;
	}

	@:noCompletion
	function syncDetailedBackdrop(show:Bool):Void
	{
		if (!show || !visible || parent == null)
		{
			if (_detailedBg != null) _detailedBg.visible = false;
			return;
		}
		if (_detailedBg == null)
		{
			_detailedBg = new openfl.display.Shape();
		}
		if (_detailedBg.parent != parent)
		{
			var idx:Int = parent.getChildIndex(this);
			parent.addChildAt(_detailedBg, idx);
		}
		else
		{
			var myIdx:Int = parent.getChildIndex(this);
			var bgIdx:Int = parent.getChildIndex(_detailedBg);
			if (bgIdx != myIdx - 1)
				parent.setChildIndex(_detailedBg, myIdx > 0 ? myIdx - 1 : 0);
		}

		var padX:Float = 6.0;
		var padY:Float = 3.0;
		var tw:Float = (textWidth > 0) ? textWidth : width;
		var th:Float = (textHeight > 0) ? textHeight : height;
		var bw:Float = Math.ceil(tw + padX * 2.0 + 4.0);
		var bh:Float = Math.ceil(th + padY * 2.0 + 2.0);
		var bx:Float = Math.max(0.0, Math.round(x - padX));
		var by:Float = Math.max(0.0, Math.round(y - padY));

		if (Math.abs(bw - _bgLastW) > 1.0 || Math.abs(bh - _bgLastH) > 1.0)
		{
			_bgLastW = bw;
			_bgLastH = bh;
			var g = _detailedBg.graphics;
			g.clear();
			g.beginFill(0x000000, 0.56);
			g.lineStyle(1.0, 0xFFFFFF, 0.14);
			g.drawRoundRect(0, 0, bw, bh, 10, 10);
			g.endFill();
		}
		if (bx != _bgLastX || by != _bgLastY)
		{
			_bgLastX = bx;
			_bgLastY = by;
			_detailedBg.x = bx;
			_detailedBg.y = by;
		}
		_detailedBg.visible = true;
	}

	@:noCompletion
	function computeOnePercentLow():Int
	{
		var count:Int = _frameRingCount;
		if (count <= 0)
			return currentFPS;

		// Average of the slowest 1% of frames (top 1..3 largest deltas for <=240 frames), zero allocations
		var worstCount:Int = Math.ceil(count * 0.01);
		if (worstCount < 1) worstCount = 1;
		if (worstCount > 3) worstCount = 3;

		var w0:Float = 0.0;
		var w1:Float = 0.0;
		var w2:Float = 0.0;
		var deltas = _frameDeltasMs;
		for (i in 0...count)
		{
			var d:Float = deltas[i];
			if (d >= w0)
			{
				w2 = w1;
				w1 = w0;
				w0 = d;
			}
			else if (d >= w1)
			{
				w2 = w1;
				w1 = d;
			}
			else if (d >= w2)
			{
				w2 = d;
			}
		}

		var avgWorstMs:Float = (worstCount == 1) ? w0 : (worstCount == 2 ? (w0 + w1) * 0.5 : (w0 + w1 + w2) / 3.0);
		if (avgWorstMs <= 0.01)
			return currentFPS;

		var low:Int = Math.round(1000.0 / avgWorstMs);
		if (low < 0) low = 0;
		if (low > currentFPS && currentFPS > 0) low = currentFPS;
		return low;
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

		if (_lastFrameStampMs > 0.0)
		{
			var frameDtMs:Float = now - _lastFrameStampMs;
			if (frameDtMs > 2000.0)
			{
				// Reset ring after long pause/backgrounding so 1% low doesn't stay stuck
				_frameRingIdx = 0;
				_frameRingCount = 0;
			}
			else if (frameDtMs > 0.05)
			{
				_frameDeltasMs[_frameRingIdx] = frameDtMs;
				_frameRingIdx = (_frameRingIdx + 1) % FRAME_RING_SIZE;
				if (_frameRingCount < FRAME_RING_SIZE)
					_frameRingCount++;
			}
		}
		_lastFrameStampMs = now;

		if (!visible)
		{
			if (_detailedBg != null) _detailedBg.visible = false;
			return;
		}

		var wantDetailed:Bool = isDetailedEnabled();
		if (wantDetailed != _lastDetailedMode)
			refreshMode();

		#if mobile
		applyMobileLayout();
		var wantSz:Int = computeMobileFontSize();
		if (wantSz != _lastMobileFontSize)
		{
			_lastMobileFontSize = wantSz;
			var fmt = new TextFormat("_sans", wantSz, _lastRenderedColor >= 0 ? _lastRenderedColor : _baseColor, true);
			defaultTextFormat = fmt;
			if (!wantDetailed)
				setTextFormat(fmt);
			_lastRenderedText = '';
			_lastDetailedRefreshMs = -1000.0;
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

		if (wantDetailed)
		{
			if ((now - _lastDetailedRefreshMs) >= 100.0 || _lastRenderedText == '')
			{
				_onePercentLowFPS = computeOnePercentLow();
				_lastDetailedRefreshMs = now;
				updateText();
			}
		}
		else
		{
			updateText();
		}
	}

	public dynamic function updateText() { // so people can override it in hscript
		var curBytes:Float = _displayMemBytes > 0 ? _displayMemBytes : memoryMegas;
		var lowFpsThresh:Float = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.unlockFramerate) ? 30.0 : (FlxG.drawFramerate * 0.5);
		var isLowFps:Bool = (currentFPS < lowFpsThresh);

		if (isDetailedEnabled())
		{
			var peakBytes:Float = (memoryPeak > curBytes) ? memoryPeak : curBytes;
			var nextText:String = '${currentFPS} FPS  |  1% Low: ${_onePercentLowFPS}'
				+ '\n${formatBytesLive(curBytes)}  |  Peak: ${formatBytesLive(peakBytes)}'
				+ '\nUli Engine ' + states.MainMenuState.ulisegasVersion;

			if (nextText != _lastRenderedText)
			{
				_lastRenderedText = nextText;
				text = nextText;
			}

			var nextColor:Int = isLowFps ? 0xFFFF453A : 0xFFFFFFFF;
			if (nextColor != _lastRenderedColor)
			{
				_lastRenderedColor = nextColor;
				textColor = nextColor;
			}
			syncDetailedBackdrop(true);
			return;
		}

		syncDetailedBackdrop(false);

		var nextText = 'FPS: ${currentFPS}'
			+ '\nMemory: ${formatBytesLive(curBytes)}';

		if (nextText != _lastRenderedText)
		{
			_lastRenderedText = nextText;
			text = nextText;
		}

		var nextColor:Int = isLowFps ? 0xFFFF0000 : 0xFFFFFFFF;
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
