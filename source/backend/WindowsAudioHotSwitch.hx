package backend;

#if (windows && cpp)
@:cppFileCode('
#include <windows.h>
#include <mmsystem.h>
#include <string.h>

typedef UINT (WINAPI *PFN_waveOutGetDevCapsW)(UINT_PTR, LPWAVEOUTCAPSW, UINT);
typedef void* (__cdecl *PFN_alcGetCurrentContext)();
typedef void* (__cdecl *PFN_alcGetContextsDevice)(void*);
typedef void* (__cdecl *PFN_alcGetProcAddress)(void*, const char*);
typedef char (__cdecl *PFN_alcReopenDeviceSOFT)(void*, const char*, const int*);
typedef char (__cdecl *PFN_alcResetDeviceSOFT)(void*, const int*);

static WCHAR g_uliLastAudioDev[128] = {0};
static int g_uliAudioInit = 0;

static void uliReopenOpenALDefaultDevice() {
	HMODULE hMod = GetModuleHandleA("lime.ndll");
	if (!hMod) hMod = GetModuleHandleA("OpenAL32.dll");
	if (!hMod) hMod = GetModuleHandleA("soft_oal.dll");
	if (!hMod) hMod = GetModuleHandleA(NULL);
	if (!hMod) return;

	PFN_alcGetCurrentContext fnCurCtx = (PFN_alcGetCurrentContext)GetProcAddress(hMod, "alcGetCurrentContext");
	PFN_alcGetContextsDevice fnCtxDev = (PFN_alcGetContextsDevice)GetProcAddress(hMod, "alcGetContextsDevice");
	PFN_alcGetProcAddress fnGetProc = (PFN_alcGetProcAddress)GetProcAddress(hMod, "alcGetProcAddress");
	if (!fnCurCtx || !fnCtxDev || !fnGetProc) return;

	void* ctx = fnCurCtx();
	if (!ctx) return;
	void* dev = fnCtxDev(ctx);
	if (!dev) return;

	PFN_alcReopenDeviceSOFT fnReopen = (PFN_alcReopenDeviceSOFT)fnGetProc(dev, "alcReopenDeviceSOFT");
	if (fnReopen) {
		fnReopen(dev, NULL, NULL);
		return;
	}
	PFN_alcResetDeviceSOFT fnReset = (PFN_alcResetDeviceSOFT)fnGetProc(dev, "alcResetDeviceSOFT");
	if (fnReset) {
		fnReset(dev, NULL);
	}
}

static int uliPollWinDefaultAudioDeviceChanged() {
	static HMODULE hWinmm = NULL;
	static PFN_waveOutGetDevCapsW fnCaps = NULL;
	if (!hWinmm) {
		hWinmm = LoadLibraryA("winmm.dll");
		if (hWinmm) fnCaps = (PFN_waveOutGetDevCapsW)GetProcAddress(hWinmm, "waveOutGetDevCapsW");
	}
	if (!fnCaps) return 0;

	WAVEOUTCAPSW caps;
	memset(&caps, 0, sizeof(caps));
	if (fnCaps((UINT_PTR)WAVE_MAPPER, &caps, (UINT)sizeof(caps)) != MMSYSERR_NOERROR)
		return 0;

	if (!g_uliAudioInit) {
		wcsncpy(g_uliLastAudioDev, caps.szPname, 127);
		g_uliLastAudioDev[127] = 0;
		g_uliAudioInit = 1;
		return 0;
	}

	if (wcscmp(g_uliLastAudioDev, caps.szPname) != 0) {
		wcsncpy(g_uliLastAudioDev, caps.szPname, 127);
		g_uliLastAudioDev[127] = 0;
		uliReopenOpenALDefaultDevice();
		return 1;
	}
	return 0;
}
')
#end
class WindowsAudioHotSwitch
{
	static var _started:Bool = false;

	public static function start()
	{
		#if (windows && cpp)
		if (_started) return;
		_started = true;
		sys.thread.Thread.create(function()
		{
			// wait briefly for OpenAL context to initialize
			Sys.sleep(1.5);
			while (true)
			{
				try
				{
					if (pollChangedNative())
						trace('[AudioHotSwitch] Windows default audio output changed -> reopened OpenAL device.');
				}
				catch (_:Dynamic) {}
				Sys.sleep(1.2);
			}
		});
		#end
	}

	#if (windows && cpp)
	@:functionCode('return uliPollWinDefaultAudioDeviceChanged() != 0;')
	static function pollChangedNative():Bool { return false; }
	#end
}
