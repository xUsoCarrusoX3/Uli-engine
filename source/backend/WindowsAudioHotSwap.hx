package backend;

#if (cpp && windows)
@:buildXml('
<target id="haxe">
	<lib name="ole32.lib" if="windows"/>
</target>
')
@:cppFileCode('
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <objbase.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef void* (*PFN_alcGetCurrentContext)(void);
typedef void* (*PFN_alcGetContextsDevice)(void* context);
typedef void* (*PFN_alcGetProcAddress)(void* device, const char* funcname);
typedef void  (*PFN_alcGetIntegerv)(void* device, int param, int size, int* values);
typedef char  (*PFN_alcReopenDeviceSOFT)(void* device, const char* deviceName, const int* attribs);
typedef char  (*PFN_alcResetDeviceSOFT)(void* device, const int* attribs);
typedef void  (*PFN_alcDevicePauseSOFT)(void* device);
typedef void  (*PFN_alcDeviceResumeSOFT)(void* device);
typedef HRESULT (WINAPI *PFN_CoCreateInstance)(REFCLSID, LPUNKNOWN, DWORD, REFIID, LPVOID*);

static const int ULI_ALC_CONNECTED = 0x313;

static volatile LONG sUliAudioDirty = 0;
static volatile LONG sUliAudioInvalidated = 0;
static volatile ULONGLONG sUliAudioDirtyTick = 0;
static volatile LONG sUliAudioInited = 0;
static volatile LONG sUliHookInstalled = 0;
static ULONGLONG sUliLastPollCheckTick = 0;
static ULONGLONG sUliRetryCooldownTick = 0;

static PFN_CoCreateInstance sUliOrigCoCreate = NULL;
static CRITICAL_SECTION sUliStateCs;
static volatile LONG sUliStateCsInit = 0;
static WCHAR sUliLastActivatedId[256] = {0};

static void uliEnsureStateCs() {
	if (InterlockedCompareExchange(&sUliStateCsInit, 1, 0) == 0) {
		InitializeCriticalSection(&sUliStateCs);
		InterlockedExchange(&sUliStateCsInit, 2);
	}
	while (InterlockedCompareExchange(&sUliStateCsInit, 2, 2) != 2) {
		Sleep(0);
	}
}

static void uliRecordActivatedDevice(IMMDevice* dev) {
	if (!dev) return;
	LPWSTR id = NULL;
	if (SUCCEEDED(dev->GetId(&id)) && id) {
		uliEnsureStateCs();
		EnterCriticalSection(&sUliStateCs);
		wcsncpy_s(sUliLastActivatedId, 256, id, _TRUNCATE);
		LeaveCriticalSection(&sUliStateCs);
		CoTaskMemFree(id);
	}
}

static bool uliIsDeviceInvalidatedHr(HRESULT hr) {
	return hr == AUDCLNT_E_DEVICE_INVALIDATED || hr == AUDCLNT_E_RESOURCES_INVALIDATED;
}

class UliProxyAudioRenderClient : public IAudioRenderClient {
	LONG _ref;
	IAudioRenderClient* _real;
	UINT32 _bytesPerFrame;
	BYTE* _scratch;
	UINT32 _scratchCap;
	bool _usingScratch;

	BYTE* getScratchBuffer(UINT32 frames) {
		UINT32 need = frames * (_bytesPerFrame > 0 ? _bytesPerFrame : 8);
		if (need == 0) need = 64;
		if (need > _scratchCap) {
			BYTE* next = (BYTE*)realloc(_scratch, need);
			if (next) {
				_scratch = next;
				_scratchCap = need;
			}
		}
		if (_scratch && _scratchCap >= need) {
			memset(_scratch, 0, need);
		}
		return _scratch;
	}

public:
	UliProxyAudioRenderClient(IAudioRenderClient* r, UINT32 bpf)
		: _ref(1), _real(r), _bytesPerFrame(bpf > 0 ? bpf : 8), _scratch(NULL), _scratchCap(0), _usingScratch(false) {
		_real->AddRef();
	}
	virtual ~UliProxyAudioRenderClient() {
		if (_scratch) free(_scratch);
		if (_real) _real->Release();
	}

	ULONG STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&_ref); }
	ULONG STDMETHODCALLTYPE Release() override {
		LONG r = InterlockedDecrement(&_ref);
		if (r == 0) delete this;
		return (ULONG)r;
	}
	HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
		if (!ppv) return E_POINTER;
		if (IsEqualIID(riid, __uuidof(IUnknown)) || IsEqualIID(riid, __uuidof(IAudioRenderClient))) {
			*ppv = static_cast<IAudioRenderClient*>(this);
			AddRef();
			return S_OK;
		}
		return _real->QueryInterface(riid, ppv);
	}
	HRESULT STDMETHODCALLTYPE GetBuffer(UINT32 NumFramesRequested, BYTE** ppData) override {
		HRESULT hr = _real->GetBuffer(NumFramesRequested, ppData);
		if (uliIsDeviceInvalidatedHr(hr)) {
			InterlockedExchange(&sUliAudioInvalidated, 1);
			sUliAudioDirtyTick = GetTickCount64();
			InterlockedExchange(&sUliAudioDirty, 1);
			BYTE* sb = getScratchBuffer(NumFramesRequested);
			if (sb && ppData) {
				*ppData = sb;
				_usingScratch = true;
				return S_OK;
			}
		}
		_usingScratch = false;
		return hr;
	}
	HRESULT STDMETHODCALLTYPE ReleaseBuffer(UINT32 NumFramesWritten, DWORD dwFlags) override {
		if (_usingScratch) {
			_usingScratch = false;
			return S_OK;
		}
		HRESULT hr = _real->ReleaseBuffer(NumFramesWritten, dwFlags);
		if (uliIsDeviceInvalidatedHr(hr)) {
			InterlockedExchange(&sUliAudioInvalidated, 1);
			sUliAudioDirtyTick = GetTickCount64();
			InterlockedExchange(&sUliAudioDirty, 1);
			return S_OK;
		}
		return hr;
	}
};

class UliProxyAudioClient : public IAudioClient {
	LONG _ref;
	IAudioClient* _real;
	UINT32 _bufferFrames;
	UINT32 _bytesPerFrame;
	HANDLE _eventHandle;
public:
	UliProxyAudioClient(IAudioClient* r)
		: _ref(1), _real(r), _bufferFrames(1024), _bytesPerFrame(8), _eventHandle(NULL) {
		_real->AddRef();
	}
	virtual ~UliProxyAudioClient() {
		if (_real) _real->Release();
	}

	ULONG STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&_ref); }
	ULONG STDMETHODCALLTYPE Release() override {
		LONG r = InterlockedDecrement(&_ref);
		if (r == 0) delete this;
		return (ULONG)r;
	}
	HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
		if (!ppv) return E_POINTER;
		if (IsEqualIID(riid, __uuidof(IUnknown)) || IsEqualIID(riid, __uuidof(IAudioClient))) {
			*ppv = static_cast<IAudioClient*>(this);
			AddRef();
			return S_OK;
		}
		return _real->QueryInterface(riid, ppv);
	}
	HRESULT STDMETHODCALLTYPE Initialize(AUDCLNT_SHAREMODE ShareMode, DWORD StreamFlags, REFERENCE_TIME hnsBufferDuration, REFERENCE_TIME hnsPeriodicity, const WAVEFORMATEX* pFormat, LPCGUID AudioSessionGuid) override {
		if (pFormat && pFormat->nBlockAlign > 0) _bytesPerFrame = pFormat->nBlockAlign;
		return _real->Initialize(ShareMode, StreamFlags, hnsBufferDuration, hnsPeriodicity, pFormat, AudioSessionGuid);
	}
	HRESULT STDMETHODCALLTYPE GetBufferSize(UINT32* pNumBufferFrames) override {
		HRESULT hr = _real->GetBufferSize(pNumBufferFrames);
		if (SUCCEEDED(hr) && pNumBufferFrames && *pNumBufferFrames > 0) {
			_bufferFrames = *pNumBufferFrames;
		}
		return hr;
	}
	HRESULT STDMETHODCALLTYPE GetStreamLatency(REFERENCE_TIME* phnsLatency) override {
		return _real->GetStreamLatency(phnsLatency);
	}
	HRESULT STDMETHODCALLTYPE GetCurrentPadding(UINT32* pNumPaddingFrames) override {
		HRESULT hr = _real->GetCurrentPadding(pNumPaddingFrames);
		if (uliIsDeviceInvalidatedHr(hr)) {
			InterlockedExchange(&sUliAudioInvalidated, 1);
			sUliAudioDirtyTick = GetTickCount64();
			InterlockedExchange(&sUliAudioDirty, 1);
			if (pNumPaddingFrames) *pNumPaddingFrames = _bufferFrames;
			Sleep(15);
			return S_OK;
		}
		return hr;
	}
	HRESULT STDMETHODCALLTYPE IsFormatSupported(AUDCLNT_SHAREMODE ShareMode, const WAVEFORMATEX* pFormat, WAVEFORMATEX** ppClosestMatch) override {
		return _real->IsFormatSupported(ShareMode, pFormat, ppClosestMatch);
	}
	HRESULT STDMETHODCALLTYPE GetMixFormat(WAVEFORMATEX** ppDeviceFormat) override {
		return _real->GetMixFormat(ppDeviceFormat);
	}
	HRESULT STDMETHODCALLTYPE GetDevicePeriod(REFERENCE_TIME* phnsDefaultDevicePeriod, REFERENCE_TIME* phnsMinimumDevicePeriod) override {
		return _real->GetDevicePeriod(phnsDefaultDevicePeriod, phnsMinimumDevicePeriod);
	}
	HRESULT STDMETHODCALLTYPE Start() override {
		return _real->Start();
	}
	HRESULT STDMETHODCALLTYPE Stop() override {
		if (_eventHandle) SetEvent(_eventHandle);
		return _real->Stop();
	}
	HRESULT STDMETHODCALLTYPE Reset() override {
		return _real->Reset();
	}
	HRESULT STDMETHODCALLTYPE SetEventHandle(HANDLE eventHandle) override {
		_eventHandle = eventHandle;
		return _real->SetEventHandle(eventHandle);
	}
	HRESULT STDMETHODCALLTYPE GetService(REFIID riid, void** ppv) override {
		void* raw = NULL;
		HRESULT hr = _real->GetService(riid, &raw);
		if (SUCCEEDED(hr) && raw && ppv && IsEqualIID(riid, __uuidof(IAudioRenderClient))) {
			*ppv = static_cast<IAudioRenderClient*>(new UliProxyAudioRenderClient((IAudioRenderClient*)raw, _bytesPerFrame));
			((IAudioRenderClient*)raw)->Release();
			return S_OK;
		}
		if (ppv) *ppv = raw;
		return hr;
	}
};

class UliProxyDevice : public IMMDevice, public IMMEndpoint {
	LONG _ref;
	IMMDeviceEnumerator* _enum;
	IMMDevice* _real;
	CRITICAL_SECTION _cs;
public:
	UliProxyDevice(IMMDeviceEnumerator* e, IMMDevice* r) : _ref(1), _enum(e), _real(r) {
		_enum->AddRef();
		_real->AddRef();
		InitializeCriticalSection(&_cs);
	}
	virtual ~UliProxyDevice() {
		DeleteCriticalSection(&_cs);
		if (_real) _real->Release();
		if (_enum) _enum->Release();
	}
	ULONG STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&_ref); }
	ULONG STDMETHODCALLTYPE Release() override {
		LONG r = InterlockedDecrement(&_ref);
		if (r == 0) delete this;
		return (ULONG)r;
	}
	HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
		if (!ppv) return E_POINTER;
		if (IsEqualIID(riid, __uuidof(IUnknown)) || IsEqualIID(riid, __uuidof(IMMDevice))) {
			*ppv = static_cast<IMMDevice*>(this);
			AddRef();
			return S_OK;
		}
		if (IsEqualIID(riid, __uuidof(IMMEndpoint))) {
			*ppv = static_cast<IMMEndpoint*>(this);
			AddRef();
			return S_OK;
		}
		EnterCriticalSection(&_cs);
		HRESULT hr = _real->QueryInterface(riid, ppv);
		LeaveCriticalSection(&_cs);
		return hr;
	}
	HRESULT STDMETHODCALLTYPE Activate(REFIID iid, DWORD dwClsCtx, PROPVARIANT* pAct, void** ppIf) override {
		EnterCriticalSection(&_cs);
		if (IsEqualIID(iid, __uuidof(IAudioClient))) {
			IMMDevice* fresh = NULL;
			if (FAILED(_enum->GetDefaultAudioEndpoint(eRender, eConsole, &fresh)) || !fresh) {
				_enum->GetDefaultAudioEndpoint(eRender, eMultimedia, &fresh);
			}
			if (fresh) {
				if (_real) _real->Release();
				_real = fresh;
			}
			uliRecordActivatedDevice(_real);
		}
		void* rawIf = NULL;
		HRESULT hr = _real->Activate(iid, dwClsCtx, pAct, &rawIf);
		if (SUCCEEDED(hr) && rawIf && IsEqualIID(iid, __uuidof(IAudioClient))) {
			*ppIf = static_cast<IAudioClient*>(new UliProxyAudioClient((IAudioClient*)rawIf));
			((IAudioClient*)rawIf)->Release();
		} else if (ppIf) {
			*ppIf = rawIf;
		}
		LeaveCriticalSection(&_cs);
		return hr;
	}
	HRESULT STDMETHODCALLTYPE OpenPropertyStore(DWORD stgm, IPropertyStore** ppProps) override {
		EnterCriticalSection(&_cs);
		HRESULT hr = _real->OpenPropertyStore(stgm, ppProps);
		LeaveCriticalSection(&_cs);
		return hr;
	}
	HRESULT STDMETHODCALLTYPE GetId(LPWSTR* ppstrId) override {
		EnterCriticalSection(&_cs);
		HRESULT hr = _real->GetId(ppstrId);
		LeaveCriticalSection(&_cs);
		return hr;
	}
	HRESULT STDMETHODCALLTYPE GetState(DWORD* pdwState) override {
		EnterCriticalSection(&_cs);
		HRESULT hr = _real->GetState(pdwState);
		LeaveCriticalSection(&_cs);
		return hr;
	}
	HRESULT STDMETHODCALLTYPE GetDataFlow(EDataFlow* pDataFlow) override {
		EnterCriticalSection(&_cs);
		IMMEndpoint* ep = NULL;
		HRESULT hr = _real->QueryInterface(__uuidof(IMMEndpoint), (void**)&ep);
		if (SUCCEEDED(hr) && ep) {
			hr = ep->GetDataFlow(pDataFlow);
			ep->Release();
		}
		LeaveCriticalSection(&_cs);
		return hr;
	}
};

static bool uliIsRenderDevice(IMMDevice* dev) {
	if (!dev) return false;
	IMMEndpoint* ep = NULL;
	EDataFlow flow = eAll;
	if (SUCCEEDED(dev->QueryInterface(__uuidof(IMMEndpoint), (void**)&ep)) && ep) {
		ep->GetDataFlow(&flow);
		ep->Release();
	}
	return flow == eRender;
}

class UliProxyCollection : public IMMDeviceCollection {
	LONG _ref;
	IMMDeviceEnumerator* _enum;
	IMMDeviceCollection* _real;
public:
	UliProxyCollection(IMMDeviceEnumerator* e, IMMDeviceCollection* r) : _ref(1), _enum(e), _real(r) {
		_enum->AddRef();
		_real->AddRef();
	}
	virtual ~UliProxyCollection() {
		if (_real) _real->Release();
		if (_enum) _enum->Release();
	}
	ULONG STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&_ref); }
	ULONG STDMETHODCALLTYPE Release() override {
		LONG r = InterlockedDecrement(&_ref);
		if (r == 0) delete this;
		return (ULONG)r;
	}
	HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
		if (!ppv) return E_POINTER;
		if (IsEqualIID(riid, __uuidof(IUnknown)) || IsEqualIID(riid, __uuidof(IMMDeviceCollection))) {
			*ppv = static_cast<IMMDeviceCollection*>(this);
			AddRef();
			return S_OK;
		}
		return _real->QueryInterface(riid, ppv);
	}
	HRESULT STDMETHODCALLTYPE GetCount(UINT* pc) override { return _real->GetCount(pc); }
	HRESULT STDMETHODCALLTYPE Item(UINT nDevice, IMMDevice** ppDevice) override {
		IMMDevice* raw = NULL;
		HRESULT hr = _real->Item(nDevice, &raw);
		if (SUCCEEDED(hr) && raw && ppDevice && uliIsRenderDevice(raw)) {
			*ppDevice = static_cast<IMMDevice*>(new UliProxyDevice(_enum, raw));
			raw->Release();
			return S_OK;
		}
		if (ppDevice) *ppDevice = raw;
		return hr;
	}
};

class UliProxyEnumerator : public IMMDeviceEnumerator {
	LONG _ref;
	IMMDeviceEnumerator* _real;
public:
	UliProxyEnumerator(IMMDeviceEnumerator* r) : _ref(1), _real(r) {
		_real->AddRef();
	}
	virtual ~UliProxyEnumerator() {
		if (_real) _real->Release();
	}
	ULONG STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&_ref); }
	ULONG STDMETHODCALLTYPE Release() override {
		LONG r = InterlockedDecrement(&_ref);
		if (r == 0) delete this;
		return (ULONG)r;
	}
	HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
		if (!ppv) return E_POINTER;
		if (IsEqualIID(riid, __uuidof(IUnknown)) || IsEqualIID(riid, __uuidof(IMMDeviceEnumerator))) {
			*ppv = static_cast<IMMDeviceEnumerator*>(this);
			AddRef();
			return S_OK;
		}
		return _real->QueryInterface(riid, ppv);
	}
	HRESULT STDMETHODCALLTYPE EnumAudioEndpoints(EDataFlow df, DWORD mask, IMMDeviceCollection** pp) override {
		IMMDeviceCollection* c = NULL;
		HRESULT hr = _real->EnumAudioEndpoints(df, mask, &c);
		if (SUCCEEDED(hr) && c && pp && df == eRender) {
			*pp = static_cast<IMMDeviceCollection*>(new UliProxyCollection(_real, c));
			c->Release();
			return S_OK;
		}
		if (pp) *pp = c;
		return hr;
	}
	HRESULT STDMETHODCALLTYPE GetDefaultAudioEndpoint(EDataFlow df, ERole role, IMMDevice** pp) override {
		IMMDevice* r = NULL;
		HRESULT hr = _real->GetDefaultAudioEndpoint(df, role, &r);
		if (SUCCEEDED(hr) && r && pp && df == eRender) {
			*pp = static_cast<IMMDevice*>(new UliProxyDevice(_real, r));
			r->Release();
			return S_OK;
		}
		if (pp) *pp = r;
		return hr;
	}
	HRESULT STDMETHODCALLTYPE GetDevice(LPCWSTR id, IMMDevice** pp) override {
		IMMDevice* r = NULL;
		HRESULT hr = _real->GetDevice(id, &r);
		if (SUCCEEDED(hr) && r && pp && uliIsRenderDevice(r)) {
			*pp = static_cast<IMMDevice*>(new UliProxyDevice(_real, r));
			r->Release();
			return S_OK;
		}
		if (pp) *pp = r;
		return hr;
	}
	HRESULT STDMETHODCALLTYPE RegisterEndpointNotificationCallback(IMMNotificationClient* c) override {
		return _real->RegisterEndpointNotificationCallback(c);
	}
	HRESULT STDMETHODCALLTYPE UnregisterEndpointNotificationCallback(IMMNotificationClient* c) override {
		return _real->UnregisterEndpointNotificationCallback(c);
	}
};

static HRESULT WINAPI uliHookedCoCreateInstance(REFCLSID rclsid, LPUNKNOWN pUnkOuter, DWORD dwClsContext, REFIID riid, LPVOID* ppv) {
	PFN_CoCreateInstance orig = sUliOrigCoCreate;
	HRESULT hr = orig ? orig(rclsid, pUnkOuter, dwClsContext, riid, ppv) : CoCreateInstance(rclsid, pUnkOuter, dwClsContext, riid, ppv);
	if (SUCCEEDED(hr) && ppv && *ppv && IsEqualCLSID(rclsid, __uuidof(MMDeviceEnumerator))) {
		if (IsEqualIID(riid, __uuidof(IMMDeviceEnumerator)) || IsEqualIID(riid, __uuidof(IUnknown))) {
			IMMDeviceEnumerator* realEnum = (IMMDeviceEnumerator*)(*ppv);
			*ppv = static_cast<IMMDeviceEnumerator*>(new UliProxyEnumerator(realEnum));
			realEnum->Release();
		}
	}
	return hr;
}

static bool uliPatchLimeCoCreateInstance() {
	if (InterlockedCompareExchange(&sUliHookInstalled, 1, 0) != 0) return true;

	HMODULE mod = GetModuleHandleW(L"lime.ndll");
	if (!mod) {
		WCHAR exePath[MAX_PATH] = {0};
		DWORD len = GetModuleFileNameW(NULL, exePath, MAX_PATH);
		if (len > 0 && len < MAX_PATH) {
			WCHAR* lastSlash = wcsrchr(exePath, (WCHAR)92);
			if (lastSlash) {
				wcscpy_s(lastSlash + 1, MAX_PATH - (size_t)((lastSlash + 1) - exePath), L"lime.ndll");
				mod = LoadLibraryW(exePath);
			}
		}
		if (!mod) mod = LoadLibraryW(L"lime.ndll");
	}
	if (!mod) {
		InterlockedExchange(&sUliHookInstalled, 0);
		return false;
	}

	uint8_t* base = (uint8_t*)mod;
	IMAGE_DOS_HEADER* dos = (IMAGE_DOS_HEADER*)base;
	if (!dos || dos->e_magic != IMAGE_DOS_SIGNATURE) return false;
	IMAGE_NT_HEADERS* nt = (IMAGE_NT_HEADERS*)(base + dos->e_lfanew);
	if (!nt || nt->Signature != IMAGE_NT_SIGNATURE) return false;

	IMAGE_DATA_DIRECTORY impDir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
	if (!impDir.VirtualAddress) return false;

	IMAGE_IMPORT_DESCRIPTOR* imp = (IMAGE_IMPORT_DESCRIPTOR*)(base + impDir.VirtualAddress);
	for (; imp->Name; imp++) {
		const char* dll = (const char*)(base + imp->Name);
		if (_stricmp(dll, "ole32.dll") == 0) {
			IMAGE_THUNK_DATA* orig = (IMAGE_THUNK_DATA*)(base + (imp->OriginalFirstThunk ? imp->OriginalFirstThunk : imp->FirstThunk));
			IMAGE_THUNK_DATA* iat  = (IMAGE_THUNK_DATA*)(base + imp->FirstThunk);
			for (; orig->u1.AddressOfData; orig++, iat++) {
				if (!(orig->u1.Ordinal & IMAGE_ORDINAL_FLAG)) {
					IMAGE_IMPORT_BY_NAME* ibn = (IMAGE_IMPORT_BY_NAME*)(base + orig->u1.AddressOfData);
					if (strcmp((const char*)ibn->Name, "CoCreateInstance") == 0) {
						DWORD oldProt = 0;
						if (VirtualProtect(&iat->u1.Function, sizeof(void*), PAGE_READWRITE, &oldProt)) {
							sUliOrigCoCreate = (PFN_CoCreateInstance)(uintptr_t)iat->u1.Function;
							iat->u1.Function = (ULONGLONG)(uintptr_t)&uliHookedCoCreateInstance;
							VirtualProtect(&iat->u1.Function, sizeof(void*), oldProt, &oldProt);
							return true;
						}
					}
				}
			}
		}
	}
	return false;
}

class UliAudioEndpointClient : public IMMNotificationClient {
	LONG _ref;
public:
	UliAudioEndpointClient() : _ref(1) {}
	virtual ~UliAudioEndpointClient() {}

	ULONG STDMETHODCALLTYPE AddRef() override {
		return (ULONG)InterlockedIncrement(&_ref);
	}
	ULONG STDMETHODCALLTYPE Release() override {
		LONG r = InterlockedDecrement(&_ref);
		if (r == 0) delete this;
		return (ULONG)r;
	}
	HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, VOID** ppvInterface) override {
		if (!ppvInterface) return E_POINTER;
		if (riid == __uuidof(IUnknown) || riid == __uuidof(IMMNotificationClient)) {
			*ppvInterface = static_cast<IMMNotificationClient*>(this);
			AddRef();
			return S_OK;
		}
		*ppvInterface = NULL;
		return E_NOINTERFACE;
	}

	HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR, DWORD dwNewState) override {
		if (dwNewState == DEVICE_STATE_ACTIVE || dwNewState == DEVICE_STATE_UNPLUGGED || dwNewState == DEVICE_STATE_NOTPRESENT) {
			sUliAudioDirtyTick = GetTickCount64();
			InterlockedExchange(&sUliAudioDirty, 1);
		}
		return S_OK;
	}
	HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override { return S_OK; }
	HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override {
		sUliAudioDirtyTick = GetTickCount64();
		InterlockedExchange(&sUliAudioDirty, 1);
		return S_OK;
	}
	HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole role, LPCWSTR) override {
		if (flow == eRender && (role == eConsole || role == eMultimedia)) {
			sUliAudioDirtyTick = GetTickCount64();
			InterlockedExchange(&sUliAudioDirty, 1);
		}
		return S_OK;
	}
	HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override { return S_OK; }
};

static IMMDeviceEnumerator* sUliEnumerator = NULL;
static UliAudioEndpointClient* sUliNotifyClient = NULL;
static PFN_alcGetCurrentContext sFnGetCurrentContext = NULL;
static PFN_alcGetContextsDevice sFnGetContextsDevice = NULL;
static PFN_alcGetProcAddress sFnGetProcAddress = NULL;
static PFN_alcGetIntegerv sFnGetIntegerv = NULL;
static PFN_alcDevicePauseSOFT sFnDevicePause = NULL;
static PFN_alcDeviceResumeSOFT sFnDeviceResume = NULL;
static bool sUliAlResolved = false;

static void uliResolveOpenAL() {
	if (sUliAlResolved) return;
	HMODULE mod = GetModuleHandleW(L"lime.ndll");
	if (!mod) mod = GetModuleHandleW(NULL);
	if (!mod) return;
	sFnGetCurrentContext = (PFN_alcGetCurrentContext)GetProcAddress(mod, "alcGetCurrentContext");
	sFnGetContextsDevice = (PFN_alcGetContextsDevice)GetProcAddress(mod, "alcGetContextsDevice");
	sFnGetProcAddress    = (PFN_alcGetProcAddress)GetProcAddress(mod, "alcGetProcAddress");
	sFnGetIntegerv       = (PFN_alcGetIntegerv)GetProcAddress(mod, "alcGetIntegerv");
	sFnDevicePause       = (PFN_alcDevicePauseSOFT)GetProcAddress(mod, "alcDevicePauseSOFT");
	sFnDeviceResume      = (PFN_alcDeviceResumeSOFT)GetProcAddress(mod, "alcDeviceResumeSOFT");
	if (sFnGetCurrentContext && sFnGetContextsDevice && sFnGetProcAddress) {
		sUliAlResolved = true;
	}
}

static bool uliHasAvailableDefaultRenderEndpoint() {
	if (!sUliEnumerator) return true;
	IMMDevice* dev = NULL;
	HRESULT hr = sUliEnumerator->GetDefaultAudioEndpoint(eRender, eConsole, &dev);
	if (FAILED(hr) || !dev) {
		hr = sUliEnumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &dev);
	}
	if (SUCCEEDED(hr) && dev) {
		dev->Release();
		return true;
	}
	return false;
}

static bool uliReopenOrResetAudioDevice() {
	uliResolveOpenAL();
	if (!sUliAlResolved) return false;

	void* ctx = sFnGetCurrentContext();
	if (!ctx) return false;
	void* dev = sFnGetContextsDevice(ctx);
	if (!dev) return false;

	PFN_alcReopenDeviceSOFT fnReopen = (PFN_alcReopenDeviceSOFT)sFnGetProcAddress(dev, "alcReopenDeviceSOFT");
	if (fnReopen && fnReopen(dev, NULL, NULL)) {
		return true;
	}

	PFN_alcResetDeviceSOFT fnReset = (PFN_alcResetDeviceSOFT)sFnGetProcAddress(dev, "alcResetDeviceSOFT");
	if (!fnReset) return false;

	PFN_alcDevicePauseSOFT fnPause = sFnDevicePause ? sFnDevicePause : (PFN_alcDevicePauseSOFT)sFnGetProcAddress(dev, "alcDevicePauseSOFT");
	PFN_alcDeviceResumeSOFT fnResume = sFnDeviceResume ? sFnDeviceResume : (PFN_alcDeviceResumeSOFT)sFnGetProcAddress(dev, "alcDeviceResumeSOFT");

	// OpenAL Soft 1.19.0 only re-activates the underlying WASAPI device in reset when paused first.
	if (fnPause) fnPause(dev);
	bool ok = (fnReset(dev, NULL) != 0);
	if (fnResume) fnResume(dev);
	return ok;
}

static bool uliDidDefaultEndpointChange() {
	if (!sUliEnumerator) return false;
	uliEnsureStateCs();
	EnterCriticalSection(&sUliStateCs);
	bool hasRecorded = (sUliLastActivatedId[0] != 0);
	LeaveCriticalSection(&sUliStateCs);
	if (!hasRecorded) return false;

	IMMDevice* defDev = NULL;
	HRESULT hr = sUliEnumerator->GetDefaultAudioEndpoint(eRender, eConsole, &defDev);
	if (FAILED(hr) || !defDev) {
		hr = sUliEnumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &defDev);
	}
	if (FAILED(hr) || !defDev) return false;

	LPWSTR defId = NULL;
	bool changed = false;
	if (SUCCEEDED(defDev->GetId(&defId)) && defId) {
		EnterCriticalSection(&sUliStateCs);
		changed = (wcscmp(defId, sUliLastActivatedId) != 0);
		LeaveCriticalSection(&sUliStateCs);
		CoTaskMemFree(defId);
	}
	defDev->Release();
	return changed;
}

static void uliInitWindowsAudioHotSwap() {
	uliPatchLimeCoCreateInstance();
	if (InterlockedCompareExchange(&sUliAudioInited, 1, 0) != 0) return;

	HRESULT hr = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
	if (FAILED(hr) && hr != RPC_E_CHANGED_MODE) return;

	IMMDeviceEnumerator* pEnum = NULL;
	hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), NULL, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator), (void**)&pEnum);
	if (SUCCEEDED(hr) && pEnum) {
		UliAudioEndpointClient* client = new UliAudioEndpointClient();
		if (SUCCEEDED(pEnum->RegisterEndpointNotificationCallback(client))) {
			sUliEnumerator = pEnum;
			sUliNotifyClient = client;
		} else {
			client->Release();
			pEnum->Release();
		}
	}
}

static void uliPollWindowsAudioHotSwap() {
	ULONGLONG now = GetTickCount64();

	if (InterlockedCompareExchange(&sUliAudioDirty, 0, 0) != 0) {
		ULONGLONG waitMs = (InterlockedCompareExchange(&sUliAudioInvalidated, 0, 0) != 0) ? 120 : 250;
		if (now >= sUliAudioDirtyTick && (now - sUliAudioDirtyTick) >= waitMs && now >= sUliRetryCooldownTick) {
			if (!uliHasAvailableDefaultRenderEndpoint()) {
				sUliRetryCooldownTick = now + 800;
				return;
			}
			InterlockedExchange(&sUliAudioDirty, 0);
			InterlockedExchange(&sUliAudioInvalidated, 0);
			if (!uliReopenOrResetAudioDevice()) {
				sUliRetryCooldownTick = now + 1000;
				sUliAudioDirtyTick = now;
				InterlockedExchange(&sUliAudioDirty, 1);
			}
			sUliLastPollCheckTick = now;
			return;
		}
	}

	// Safety net: every 0.8s check both ALC_CONNECTED and whether the Windows default render ID changed.
	if (now >= sUliLastPollCheckTick && (now - sUliLastPollCheckTick) >= 800) {
		sUliLastPollCheckTick = now;
		if (uliDidDefaultEndpointChange()) {
			sUliAudioDirtyTick = now;
			InterlockedExchange(&sUliAudioDirty, 1);
			return;
		}
		uliResolveOpenAL();
		if (sUliAlResolved && sFnGetIntegerv) {
			void* ctx = sFnGetCurrentContext();
			if (ctx) {
				void* dev = sFnGetContextsDevice(ctx);
				if (dev) {
					int connected = 1;
					sFnGetIntegerv(dev, ULI_ALC_CONNECTED, 1, &connected);
					if (connected == 0 && uliHasAvailableDefaultRenderEndpoint()) {
						uliReopenOrResetAudioDevice();
					}
				}
			}
		}
	}
}
')
#end
@:keep
class WindowsAudioHotSwap
{
	#if (cpp && windows)
	static function __init__()
	{
		untyped __cpp__('uliPatchLimeCoCreateInstance()');
	}
	#end

	public static function init()
	{
		#if (cpp && windows)
		untyped __cpp__('uliInitWindowsAudioHotSwap()');
		#end
	}

	public static function poll()
	{
		#if (cpp && windows)
		if (openfl.Lib.application != null && openfl.Lib.application.window != null && openfl.Lib.application.window.minimized)
			return;
		untyped __cpp__('uliPollWindowsAudioHotSwap()');
		#end
	}
}
