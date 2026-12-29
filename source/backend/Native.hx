package backend;

import lime.app.Application;
import lime.system.Display;
import lime.system.System;

import flixel.util.FlxColor;

#if (cpp && windows)
@:buildXml('
<target id="haxe">
	<lib name="dwmapi.lib" if="windows"/>
	<lib name="gdi32.lib" if="windows"/>
	<lib name="psapi.lib" if="windows"/>
	<flag value="-OPT:REF,ICF" unless="debug"/>
</target>
')
@:cppFileCode('
#include <windows.h>
#include <dwmapi.h>
#include <winuser.h>
#include <wingdi.h>
#include <psapi.h>
#include <malloc.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <exception>

#define attributeDarkMode 20
#define attributeDarkModeFallback 19

#define attributeCaptionColor 34
#define attributeTextColor 35
#define attributeBorderColor 36

struct HandleData {
	DWORD pid = 0;
	HWND handle = 0;
};

BOOL CALLBACK findByPID(HWND handle, LPARAM lParam) {
	DWORD targetPID = ((HandleData*)lParam)->pid;
	DWORD curPID = 0;

	GetWindowThreadProcessId(handle, &curPID);
	if (targetPID != curPID || GetWindow(handle, GW_OWNER) != (HWND)0 || !IsWindowVisible(handle)) {
		return TRUE;
	}

	((HandleData*)lParam)->handle = handle;
	return FALSE;
}

HWND curHandle = 0;
void getHandle() {
	if (curHandle == (HWND)0) {
		HandleData data;
		data.pid = GetCurrentProcessId();
		EnumWindows(findByPID, (LPARAM)&data);
		curHandle = data.handle;
	}
}

bool applyDarkWindowTheme() {
	getHandle();
	if (curHandle == (HWND)0) return false;

	BOOL darkMode = TRUE;
	DwmSetWindowAttribute(curHandle, attributeDarkMode, &darkMode, sizeof(darkMode));
	DwmSetWindowAttribute(curHandle, attributeDarkModeFallback, &darkMode, sizeof(darkMode));

	COLORREF blackColor = RGB(0, 0, 0);
	COLORREF textColor = RGB(255, 255, 255);
	DwmSetWindowAttribute(curHandle, attributeCaptionColor, &blackColor, sizeof(blackColor));
	DwmSetWindowAttribute(curHandle, attributeTextColor, &textColor, sizeof(textColor));
	DwmSetWindowAttribute(curHandle, attributeBorderColor, &blackColor, sizeof(blackColor));
	return true;
}

static HICON sCustomSmallIcon = NULL;
static HICON sCustomBigIcon = NULL;

static HICON createIconFromRGBA(const unsigned char* rgba, int w, int h) {
	if (!rgba || w <= 0 || h <= 0) return NULL;
	BITMAPV5HEADER bi;
	ZeroMemory(&bi, sizeof(bi));
	bi.bV5Size = sizeof(BITMAPV5HEADER);
	bi.bV5Width = w;
	bi.bV5Height = -h; // top-down DIB
	bi.bV5Planes = 1;
	bi.bV5BitCount = 32;
	bi.bV5Compression = BI_BITFIELDS;
	bi.bV5RedMask = 0x00FF0000;
	bi.bV5GreenMask = 0x0000FF00;
	bi.bV5BlueMask = 0x000000FF;
	bi.bV5AlphaMask = 0xFF000000;

	void* bits = NULL;
	HDC hdc = GetDC(NULL);
	HBITMAP hColor = CreateDIBSection(hdc, (BITMAPINFO*)&bi, DIB_RGB_COLORS, &bits, NULL, 0);
	ReleaseDC(NULL, hdc);
	if (!hColor || !bits) {
		if (hColor) DeleteObject(hColor);
		return NULL;
	}

	unsigned char* dst = (unsigned char*)bits;
	int total = w * h;
	for (int i = 0; i < total; i++) {
		int idx = i * 4;
		dst[idx + 0] = rgba[idx + 2]; // B
		dst[idx + 1] = rgba[idx + 1]; // G
		dst[idx + 2] = rgba[idx + 0]; // R
		dst[idx + 3] = rgba[idx + 3]; // A
	}

	HBITMAP hMask = CreateBitmap(w, h, 1, 1, NULL);
	ICONINFO ii;
	ZeroMemory(&ii, sizeof(ii));
	ii.fIcon = TRUE;
	ii.hbmColor = hColor;
	ii.hbmMask = hMask;

	HICON hIcon = CreateIconIndirect(&ii);
	DeleteObject(hColor);
	if (hMask) DeleteObject(hMask);
	return hIcon;
}

static bool applyNativeWindowIconRGBA(const unsigned char* smallRgba, int sw, int sh, const unsigned char* bigRgba, int bw, int bh) {
	getHandle();
	if (curHandle == (HWND)0) return false;

	HICON hSmall = createIconFromRGBA(smallRgba, sw, sh);
	HICON hBig = createIconFromRGBA(bigRgba, bw, bh);
	if (!hSmall && !hBig) return false;

	if (hSmall) {
		SendMessageW(curHandle, WM_SETICON, ICON_SMALL, (LPARAM)hSmall);
		if (sCustomSmallIcon) DestroyIcon(sCustomSmallIcon);
		sCustomSmallIcon = hSmall;
	}
	if (hBig) {
		SendMessageW(curHandle, WM_SETICON, ICON_BIG, (LPARAM)hBig);
		if (sCustomBigIcon) DestroyIcon(sCustomBigIcon);
		sCustomBigIcon = hBig;
	}
	return true;
}

static volatile LONG sWinCrashHandled = 0;

static const char* winExceptionLabel(DWORD code) {
	switch (code) {
		case EXCEPTION_ACCESS_VIOLATION:         return "EXCEPTION_ACCESS_VIOLATION";
		case EXCEPTION_ARRAY_BOUNDS_EXCEEDED:    return "EXCEPTION_ARRAY_BOUNDS_EXCEEDED";
		case EXCEPTION_DATATYPE_MISALIGNMENT:    return "EXCEPTION_DATATYPE_MISALIGNMENT";
		case EXCEPTION_FLT_DIVIDE_BY_ZERO:       return "EXCEPTION_FLT_DIVIDE_BY_ZERO";
		case EXCEPTION_ILLEGAL_INSTRUCTION:      return "EXCEPTION_ILLEGAL_INSTRUCTION";
		case EXCEPTION_INT_DIVIDE_BY_ZERO:       return "EXCEPTION_INT_DIVIDE_BY_ZERO";
		case EXCEPTION_STACK_OVERFLOW:           return "EXCEPTION_STACK_OVERFLOW";
		case EXCEPTION_IN_PAGE_ERROR:            return "EXCEPTION_IN_PAGE_ERROR";
		default:                                 return "NATIVE_WINDOWS_EXCEPTION";
	}
}

static void dispatchWinNativeCrash(const char* reason, DWORD code, void* addr) {
	if (InterlockedExchange(&sWinCrashHandled, 1) != 0) {
		ExitProcess(1);
	}
	char report[8192];
	int pos = 0;
	int cap = (int)sizeof(report) - 1;
	pos += _snprintf(report + pos, cap - pos,
		"Native Windows Crash Detected!\\r\\nException: %s (0x%08lX)\\r\\nAddress: %p\\r\\n\\r\\nNative Backtrace:\\r\\n",
		reason ? reason : winExceptionLabel(code), (unsigned long)code, addr);

	void* frames[32];
	USHORT count = CaptureStackBackTrace(1, 32, frames, NULL);
	for (USHORT i = 0; i < count && pos < cap - 160; ++i) {
		HMODULE mod = NULL;
		char modPath[MAX_PATH];
		modPath[0] = 0;
		if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCSTR)frames[i], &mod) && mod != NULL) {
			GetModuleFileNameA(mod, modPath, MAX_PATH);
			const char* base = strrchr(modPath, \'\\\\\');
			base = base ? (base + 1) : modPath;
			uintptr_t rel = (uintptr_t)frames[i] - (uintptr_t)mod;
			pos += _snprintf(report + pos, cap - pos, "  #%02u %s + 0x%llX\\r\\n", (unsigned)i, base, (unsigned long long)rel);
		} else {
			pos += _snprintf(report + pos, cap - pos, "  #%02u 0x%p\\r\\n", (unsigned)i, frames[i]);
		}
	}
	if (pos < cap - 64) {
		pos += _snprintf(report + pos, cap - pos, "\\r\\n> Crash Handler: Native Guard (Windows)\\r\\n");
	}
	report[cap] = 0;

	CreateDirectoryA("crash", NULL);
	SYSTEMTIME st;
	GetLocalTime(&st);
	char dumpPath[256];
	_snprintf(dumpPath, sizeof(dumpPath),
		"crash\\\\UlisegasEngine_native_%04u-%02u-%02u_%02u\'%02u\'%02u.txt",
		(unsigned)st.wYear, (unsigned)st.wMonth, (unsigned)st.wDay,
		(unsigned)st.wHour, (unsigned)st.wMinute, (unsigned)st.wSecond);
	FILE* fp = fopen(dumpPath, "wb");
	if (fp) {
		fwrite(report, 1, strlen(report), fp);
		fclose(fp);
	}

	char msgBox[8600];
	_snprintf(msgBox, sizeof(msgBox), "%s\\r\\nCrash log saved to:\\r\\n%s", report, dumpPath);
	MessageBoxA(curHandle, msgBox, "Uli Engine - Crash Report", MB_OK | MB_ICONERROR | MB_TOPMOST);
	ExitProcess(1);
}

static LONG WINAPI ulisegasWinCrashFilter(EXCEPTION_POINTERS* ep) {
	DWORD code = (ep && ep->ExceptionRecord) ? ep->ExceptionRecord->ExceptionCode : 0;
	void* addr = (ep && ep->ExceptionRecord) ? ep->ExceptionRecord->ExceptionAddress : NULL;
	dispatchWinNativeCrash(winExceptionLabel(code), code, addr);
	return EXCEPTION_EXECUTE_HANDLER;
}

static void ulisegasWinCppTerminate() {
	dispatchWinNativeCrash("C++ Unhandled Exception (std::terminate)", 0, NULL);
}

static bool sWinCrashInstalled = false;
static void installWinNativeCrashHandler() {
	if (sWinCrashInstalled) return;
	sWinCrashInstalled = true;
	SetUnhandledExceptionFilter(ulisegasWinCrashFilter);
	std::set_terminate(ulisegasWinCppTerminate);
}
')
#end
#if (cpp && linux && !android)
@:cppFileCode('#include <malloc.h>')
#end
#if (cpp && android)
@:cppFileCode('
#include <dlfcn.h>
typedef int (*PFN_uli_mallopt)(int, int);
static void uliAndroidPurgeMalloc() {
	static PFN_uli_mallopt sMallopt = NULL;
	static int sTried = 0;
	if (!sTried) {
		sTried = 1;
		sMallopt = (PFN_uli_mallopt)dlsym(RTLD_DEFAULT, "mallopt");
	}
	if (sMallopt != NULL) {
		// Android Bionic M_PURGE (-101, API 26+) returns freed Native Heap pages to the OS
		sMallopt(-101, 0);
	}
}
')
#end
class Native
{
	public static function __init__()
	{
		registerDPIAware();
	}

	public static function installNativeCrashHandler()
	{
		#if (cpp && windows)
		untyped __cpp__('installWinNativeCrashHandler()');
		#end
	}

	public static function registerDPIAware()
	{
		#if (cpp && windows)
		// DPI Scaling fix for windows 
		// this shouldn't be needed for other systems
		// Credit to YoshiCrafter29 for finding this function
		untyped __cpp__('
			SetProcessDPIAware();	
			#ifdef DPI_AWARENESS_CONTEXT
			SetProcessDpiAwarenessContext(
				#ifdef DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
				DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
				#else
				DPI_AWARENESS_CONTEXT_SYSTEM_AWARE
				#endif
			);
			#endif
		');
		#end
	}

	private static var fixedScaling:Bool = false;
	public static function fixScaling()
	{
		if (fixedScaling) return;
		fixedScaling = true;

		#if (cpp && windows)
		var display:Null<Display> = (Application.current != null && Application.current.window != null && Application.current.window.display != null)
			? Application.current.window.display
			: System.getDisplay(0);
		if (display != null && Application.current != null && Application.current.window != null)
		{
			var dpiScale:Float = display.dpi / 96;
			var targetW:Float = Main.game.width * dpiScale;
			var targetH:Float = Main.game.height * dpiScale;
			// clamp proportionally inside display bounds so high-DPI laptops never clip one axis
			// and launch with a squished non-16:9 aspect ratio.
			if (display.bounds != null && display.bounds.width > 0 && display.bounds.height > 0)
			{
				var maxW:Float = display.bounds.width * 0.94;
				var maxH:Float = display.bounds.height * 0.90;
				var fitScale = Math.min(1.0, Math.min(maxW / targetW, maxH / targetH));
				targetW *= fitScale;
				targetH *= fitScale;
			}
			@:privateAccess Application.current.window.width = Std.int(Math.round(targetW));
			@:privateAccess Application.current.window.height = Std.int(Math.round(targetH));

			if (Application.current.window.display != null && Application.current.window.display.bounds != null)
			{
				Application.current.window.x = Std.int(Application.current.window.display.bounds.x + (Application.current.window.display.bounds.width - Application.current.window.width) / 2);
				Application.current.window.y = Std.int(Application.current.window.display.bounds.y + (Application.current.window.display.bounds.height - Application.current.window.height) / 2);
			}
		}

		untyped __cpp__('
			getHandle();
			if (curHandle != (HWND)0) {
				HDC curHDC = GetDC(curHandle);
				RECT curRect;
				GetClientRect(curHandle, &curRect);
				FillRect(curHDC, &curRect, (HBRUSH)GetStockObject(BLACK_BRUSH));
				ReleaseDC(curHandle, curHDC);
			}
		');

		setWindowDarkMode();
		if (!darkModeApplied)
			Application.current.window.onActivate.add(setWindowDarkMode);
		#end
	}

	private static var darkModeApplied:Bool = false;
	public static function setWindowDarkMode()
	{
		if (darkModeApplied) return;
		#if (cpp && windows)
		var applied:Bool = untyped __cpp__('applyDarkWindowTheme()');
		if (applied)
		{
			darkModeApplied = true;
			Application.current.window.onActivate.remove(setWindowDarkMode);
		}
		#end
	}

	public static function setWindowIcon(smallImg:lime.graphics.Image, bigImg:lime.graphics.Image):Bool
	{
		#if (cpp && windows)
		if (smallImg == null || bigImg == null || smallImg.buffer == null || bigImg.buffer == null)
			return false;
		if (smallImg.buffer.data == null || bigImg.buffer.data == null)
			return false;

		var sBytes = smallImg.buffer.data.buffer;
		var bBytes = bigImg.buffer.data.buffer;
		if (sBytes == null || bBytes == null)
			return false;

		var sArr:Array<cpp.UInt8> = sBytes.getData();
		var bArr:Array<cpp.UInt8> = bBytes.getData();
		var sw:Int = smallImg.width;
		var sh:Int = smallImg.height;
		var bw:Int = bigImg.width;
		var bh:Int = bigImg.height;
		if (sArr.length < sw * sh * 4 || bArr.length < bw * bh * 4)
			return false;

		var sPtr:cpp.RawConstPointer<cpp.UInt8> = cpp.NativeArray.address(sArr, 0).constRaw;
		var bPtr:cpp.RawConstPointer<cpp.UInt8> = cpp.NativeArray.address(bArr, 0).constRaw;
		return untyped __cpp__('applyNativeWindowIconRGBA({0}, {1}, {2}, {3}, {4}, {5})', sPtr, sw, sh, bPtr, bw, bh);
		#else
		return false;
		#end
	}

	public static function launchDetachedExe(exePath:String, args:String = '', workDir:String = ''):Bool
	{
		#if (cpp && windows)
		if (exePath == null || exePath.length == 0) return false;
		var cmdLine:String = '"' + exePath + '"' + ((args != null && args.length > 0) ? (' ' + args) : '');
		var wd:String = (workDir != null) ? workDir : '';
		return untyped __cpp__('
			([](const char* cmdUtf8, const char* wdUtf8) -> bool {
				int cmdLen = MultiByteToWideChar(CP_UTF8, 0, cmdUtf8, -1, NULL, 0);
				if (cmdLen <= 0) return false;
				wchar_t* cmdW = new wchar_t[cmdLen];
				MultiByteToWideChar(CP_UTF8, 0, cmdUtf8, -1, cmdW, cmdLen);

				wchar_t* wdW = NULL;
				if (wdUtf8 && wdUtf8[0] != 0) {
					int wdLen = MultiByteToWideChar(CP_UTF8, 0, wdUtf8, -1, NULL, 0);
					if (wdLen > 0) {
						wdW = new wchar_t[wdLen];
						MultiByteToWideChar(CP_UTF8, 0, wdUtf8, -1, wdW, wdLen);
					}
				}

				STARTUPINFOW si;
				PROCESS_INFORMATION pi;
				ZeroMemory(&si, sizeof(si));
				ZeroMemory(&pi, sizeof(pi));
				si.cb = sizeof(si);
				BOOL ok = CreateProcessW(NULL, cmdW, NULL, NULL, FALSE, 0, NULL, wdW, &si, &pi);
				if (ok) {
					CloseHandle(pi.hThread);
					CloseHandle(pi.hProcess);
				}
				delete[] cmdW;
				if (wdW) delete[] wdW;
				return ok != FALSE;
			})({0}.c_str(), {1}.c_str())
		', cmdLine, wd);
		#else
		return false;
		#end
	}

	public static function configureLinuxAllocator()
	{
		#if (cpp && linux && !android)
		try
		{
			// Prevent glibc from spawning dozens of 64 MB per-thread arenas across worker threads
			untyped __cpp__('
				mallopt(M_ARENA_MAX, 2);
				mallopt(M_MMAP_THRESHOLD, 131072);
			');
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function trimProcessMemory()
	{
		#if (cpp && windows)
		try
		{
			untyped __cpp__('
				_heapmin();
				HANDLE hHeap = GetProcessHeap();
				if (hHeap != NULL) HeapCompact(hHeap, 0);
			');
		}
		catch (_:Dynamic) {}
		#elseif (cpp && linux && !android)
		try
		{
			untyped __cpp__('malloc_trim(0)');
		}
		catch (_:Dynamic) {}
		#elseif (cpp && android)
		try
		{
			untyped __cpp__('uliAndroidPurgeMalloc()');
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function getProcessMemoryMb():Int
	{
		#if (cpp && windows)
		try
		{
			var mb:Int = untyped __cpp__('
				([]() -> int {
					PROCESS_MEMORY_COUNTERS_EX pmc;
					ZeroMemory(&pmc, sizeof(pmc));
					pmc.cb = sizeof(pmc);
					if (GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS*)&pmc, sizeof(pmc))) {
						SIZE_T best = pmc.WorkingSetSize > pmc.PrivateUsage ? pmc.WorkingSetSize : pmc.PrivateUsage;
						return (int)(best / (1024ULL * 1024ULL));
					}
					return -1;
				})()
			');
			if (mb >= 0) return mb;
		}
		catch (_:Dynamic) {}
		#elseif (android || linux)
		try
		{
			if (sys.FileSystem.exists('/proc/self/status'))
			{
				var txt = sys.io.File.getContent('/proc/self/status');
				for (line in txt.split('\n'))
				{
					if (StringTools.startsWith(line, 'VmRSS:'))
					{
						var rest = StringTools.trim(line.substr(6));
						var parts = rest.split(' ');
						var kb:Null<Int> = Std.parseInt(parts[0]);
						if (kb != null && kb >= 0) return Std.int(Math.round(kb / 1024.0));
					}
				}
			}
		}
		catch (_:Dynamic) {}
		#end
		try
		{
			return Std.int(Math.round(Math.abs(openfl.system.System.totalMemory) / (1024.0 * 1024.0)));
		}
		catch (_:Dynamic) {}
		return 0;
	}

	@:access(lime._internal.backend.native.NativeCFFI)
	public static function getClipboardText():String
	{
		#if (linux && lime_cffi && !macro)
		try
		{
			// Lime 8.1.2 caches Clipboard._text on Linux after the first read and calls set_text(_text),
			// which stops updates under Wayland/XWayland. Read directly from SDL each paste.
			return lime._internal.backend.native.NativeCFFI.lime_clipboard_get_text();
		}
		catch (_:Dynamic) {}
		#end
		return lime.system.Clipboard.text;
	}

	public static function setClipboardText(text:String):Bool
	{
		if (text == null) text = '';
		#if (cpp && windows)
		try
		{
			var ok:Bool = untyped __cpp__('
				([](const char* utf8) -> bool {
					if (!utf8) utf8 = "";
					int wlen = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, NULL, 0);
					if (wlen <= 0) return false;
					HGLOBAL hMem = GlobalAlloc(GMEM_MOVEABLE, (SIZE_T)wlen * sizeof(wchar_t));
					if (!hMem) return false;
					wchar_t* dst = (wchar_t*)GlobalLock(hMem);
					if (!dst) { GlobalFree(hMem); return false; }
					MultiByteToWideChar(CP_UTF8, 0, utf8, -1, dst, wlen);
					GlobalUnlock(hMem);
					bool opened = false;
					for (int attempt = 0; attempt < 8; attempt++) {
						if (OpenClipboard(NULL)) { opened = true; break; }
						Sleep(5);
					}
					if (!opened) { GlobalFree(hMem); return false; }
					EmptyClipboard();
					HANDLE res = SetClipboardData(CF_UNICODETEXT, hMem);
					CloseClipboard();
					if (!res) { GlobalFree(hMem); return false; }
					return true;
				})({0}.c_str())
			', text);
			return ok;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	public static function initRuntimeConsole(allocIfMissing:Bool):Bool
	{
		#if (cpp && windows)
		try
		{
			var attached:Bool = untyped __cpp__('
				([](bool allocMissing) -> bool {
					HANDLE hOut = GetStdHandle(STD_OUTPUT_HANDLE);
					if (hOut != NULL && hOut != INVALID_HANDLE_VALUE && GetFileType(hOut) != FILE_TYPE_UNKNOWN) {
						setvbuf(stdout, NULL, _IONBF, 0);
						setvbuf(stderr, NULL, _IONBF, 0);
						return true;
					}
					if (!AttachConsole(ATTACH_PARENT_PROCESS)) {
						if (!allocMissing || !AllocConsole()) return false;
					}
					freopen("CONOUT$", "w", stdout);
					freopen("CONOUT$", "w", stderr);
					setvbuf(stdout, NULL, _IONBF, 0);
					setvbuf(stderr, NULL, _IONBF, 0);
					return true;
				})({0})
			', allocIfMissing);
			return attached;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	public static function pumpWinMessages(rounds:Int = 4)
	{
		#if (cpp && windows)
		try
		{
			untyped __cpp__('
				([](int count) {
					for (int i = 0; i < count; i++) {
						MSG msg;
						while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
							TranslateMessage(&msg);
							DispatchMessageW(&msg);
						}
						if (i + 1 < count) Sleep(12);
					}
				})({0})
			', rounds);
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function showWindowsAlert(message:String, title:String, minimizeWhileOpen:Bool):Bool
	{
		#if (cpp && windows)
		try
		{
			var msgText:String = (message != null) ? message : '';
			var titleText:String = (title != null && title.length > 0) ? title : 'Alert';
			var ok:Bool = untyped __cpp__('
				([](const char* msgUtf8, const char* titleUtf8, bool minWin) -> bool {
					auto toWide = [](const char* src) -> wchar_t* {
						if (!src) src = "";
						int wlen = MultiByteToWideChar(CP_UTF8, 0, src, -1, NULL, 0);
						if (wlen <= 0) return NULL;
						wchar_t* buf = (wchar_t*)malloc((size_t)wlen * sizeof(wchar_t));
						if (!buf) return NULL;
						MultiByteToWideChar(CP_UTF8, 0, src, -1, buf, wlen);
						return buf;
					};
					getHandle();
					ClipCursor(NULL);
					ReleaseCapture();
					int shownBoost = 0;
					while (ShowCursor(TRUE) < 0 && shownBoost < 16) shownBoost++;
					bool didMinimize = false;
					if (curHandle != (HWND)0) {
						SetWindowPos(curHandle, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
						if (minWin && !IsIconic(curHandle)) {
							ShowWindow(curHandle, SW_MINIMIZE);
							didMinimize = true;
						}
					}
					for (int i = 0; i < 4; i++) {
						MSG msg;
						while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
							TranslateMessage(&msg);
							DispatchMessageW(&msg);
						}
						if (i < 3) Sleep(12);
					}
					wchar_t* wMsg = toWide(msgUtf8);
					wchar_t* wTitle = toWide(titleUtf8);
					UINT flags = MB_OK | MB_ICONWARNING | MB_SETFOREGROUND | MB_TOPMOST | MB_SYSTEMMODAL;
					MessageBoxW(NULL, wMsg ? wMsg : L"", wTitle ? wTitle : L"Alert", flags);
					if (wMsg) free(wMsg);
					if (wTitle) free(wTitle);
					if (didMinimize && curHandle != (HWND)0) {
						ShowWindow(curHandle, SW_RESTORE);
						SetForegroundWindow(curHandle);
					}
					for (int i = 0; i < shownBoost; i++) ShowCursor(FALSE);
					return true;
				})({0}.c_str(), {1}.c_str(), {2})
			', msgText, titleText, minimizeWhileOpen);
			return ok;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}
}