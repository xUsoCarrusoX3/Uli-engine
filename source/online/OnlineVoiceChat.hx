package online;

import haxe.io.Bytes;
import haxe.crypto.Base64;
import backend.ClientPrefs;
import backend.Language;
#if lime_openal
import lime.media.openal.AL;
import lime.media.openal.ALBuffer;
import lime.media.openal.ALSource;
import lime.utils.UInt8Array;
#end

typedef VoicePeerStream =
{
	var id:String;
	#if lime_openal
	var source:ALSource;
	var freeBuffers:Array<ALBuffer>;
	#end
	var level:Float;
	var targetLevel:Float;
	var lastPacketAt:Float;
	var pan:Float;
	var targetPan:Float;
	var recentSeqs:Array<Int>;
	var recentSeqWriteIdx:Int;
}

#if windows
@:cppFileCode('
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <mmsystem.h>
#pragma comment(lib, "winmm.lib")
#include <vector>
#include <deque>
#include <cmath>
#include <cstring>

namespace uli_voice_win {
	static const int SAMPLE_RATE = 16000;
	static const int FRAME_SAMPLES = 320; // 20 ms
	static const int NUM_BUFS = 6;
	static const int MAX_QUEUE = 10;

	static const int IMA_STEP_TABLE[89] = {
		7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
		34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143,
		157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
		724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
		3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
		15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
	};
	static const int IMA_INDEX_TABLE[16] = {
		-1, -1, -1, -1, 2, 4, 6, 8,
		-1, -1, -1, -1, 2, 4, 6, 8
	};

	static CRITICAL_SECTION g_cs;
	static bool g_csInit = false;
	static HWAVEIN g_hwi = NULL;
	static WAVEHDR g_hdrs[NUM_BUFS];
	static short g_pcmBufs[NUM_BUFS][FRAME_SAMPLES];
	static volatile bool g_running = false;
	static volatile float g_level = 0.0f;
	static volatile float g_micGain = 1.0f;
	static int g_stepIdx = 0;
	static int g_hangover = 0;
	static std::deque<std::vector<unsigned char>> g_queue;

	static void setMicGain(float g) {
		if (!(g == g)) g = 1.0f;
		if (g < 0.5f) g = 0.5f;
		else if (g > 3.0f) g = 3.0f;
		g_micGain = g;
	}

	static inline short applyMicGainAndLimiter(short raw, float gain) {
		double x = (raw / 32768.0) * (double)gain;
		const double knee = 0.52;
		const double ceilVal = 0.86;
		double ax = std::fabs(x);
		if (ax > knee) {
			double excess = (ax - knee) / (ceilVal - knee);
			double shaped = knee + (ceilVal - knee) * std::tanh(excess);
			x = (x < 0.0) ? -shaped : shaped;
		}
		int v = (int)std::lround(x * 32767.0);
		if (v > 32767) v = 32767;
		else if (v < -32768) v = -32768;
		return (short)v;
	}

	static void ensureCs() {
		if (!g_csInit) {
			InitializeCriticalSection(&g_cs);
			g_csInit = true;
		}
	}

	static inline int encodeNibble(int sample, int &pred, int &stepIdx) {
		int step = IMA_STEP_TABLE[stepIdx];
		int diff = sample - pred;
		int code = 0;
		if (diff < 0) { code = 8; diff = -diff; }
		if (diff >= step) { code |= 4; diff -= step; }
		if (diff >= (step >> 1)) { code |= 2; diff -= (step >> 1); }
		if (diff >= (step >> 2)) { code |= 1; }
		int delta = step >> 3;
		if (code & 4) delta += step;
		if (code & 2) delta += (step >> 1);
		if (code & 1) delta += (step >> 2);
		pred = (code & 8) ? (pred - delta) : (pred + delta);
		if (pred > 32767) pred = 32767;
		else if (pred < -32768) pred = -32768;
		stepIdx += IMA_INDEX_TABLE[code & 0x0F];
		if (stepIdx < 0) stepIdx = 0;
		else if (stepIdx > 88) stepIdx = 88;
		return code;
	}

	static void CALLBACK waveInProc(HWAVEIN hwi, UINT uMsg, DWORD_PTR dwInstance, DWORD_PTR dwParam1, DWORD_PTR dwParam2) {
		if (uMsg != WIM_DATA || !g_running) return;
		WAVEHDR* hdr = (WAVEHDR*)dwParam1;
		if (!hdr || !hdr->lpData) return;

		if (hdr->dwBytesRecorded >= (DWORD)(FRAME_SAMPLES * sizeof(short))) {
			const short* rawPcm = (const short*)hdr->lpData;
			short proc[FRAME_SAMPLES];
			float gain = g_micGain;
			double sumSq = 0.0;
			for (int i = 0; i < FRAME_SAMPLES; i++) {
				short limited = applyMicGainAndLimiter(rawPcm[i], gain);
				proc[i] = limited;
				double s = limited / 32768.0;
				sumSq += s * s;
			}
			float rms = (float)std::sqrt(sumSq / FRAME_SAMPLES);
			float norm = rms * 6.5f;
			if (norm > 1.0f) norm = 1.0f;
			float nextLvl = g_level * 0.45f + norm * 0.55f;

			bool sendFrame = false;
			if (norm >= 0.04f) {
				g_hangover = 18;
				sendFrame = true;
				g_level = nextLvl;
			} else if (g_hangover > 0) {
				g_hangover--;
				sendFrame = true;
				g_level = nextLvl * 0.85f;
			} else {
				g_level *= 0.65f;
			}

			if (sendFrame) {
				std::vector<unsigned char> pkt(4 + FRAME_SAMPLES / 2);
				int pred = proc[0];
				int lvlByte = (int)std::lround(g_level * 255.0f);
				if (lvlByte < 1) lvlByte = 1;
				if (lvlByte > 255) lvlByte = 255;
				pkt[0] = (unsigned char)(pred & 0xFF);
				pkt[1] = (unsigned char)((pred >> 8) & 0xFF);
				pkt[2] = (unsigned char)(g_stepIdx & 0xFF);
				pkt[3] = (unsigned char)(lvlByte & 0xFF);
				int outPos = 4;
				for (int i = 0; i < FRAME_SAMPLES; i += 2) {
					int n0 = encodeNibble(proc[i], pred, g_stepIdx);
					int n1 = encodeNibble(proc[i + 1], pred, g_stepIdx);
					pkt[outPos++] = (unsigned char)((n0 & 0x0F) | ((n1 & 0x0F) << 4));
				}
				EnterCriticalSection(&g_cs);
				while ((int)g_queue.size() >= MAX_QUEUE) g_queue.pop_front();
				g_queue.push_back(std::move(pkt));
				LeaveCriticalSection(&g_cs);
			}
		}

		if (g_running) {
			waveInAddBuffer(hwi, hdr, sizeof(WAVEHDR));
		}
	}

	static bool startCapture() {
		ensureCs();
		EnterCriticalSection(&g_cs);
		if (g_running) { LeaveCriticalSection(&g_cs); return true; }
		g_queue.clear();
		g_level = 0.0f;
		g_stepIdx = 0;
		g_hangover = 0;
		LeaveCriticalSection(&g_cs);

		WAVEFORMATEX wfx;
		std::memset(&wfx, 0, sizeof(wfx));
		wfx.wFormatTag = WAVE_FORMAT_PCM;
		wfx.nChannels = 1;
		wfx.nSamplesPerSec = SAMPLE_RATE;
		wfx.wBitsPerSample = 16;
		wfx.nBlockAlign = 2;
		wfx.nAvgBytesPerSec = SAMPLE_RATE * 2;

		MMRESULT res = waveInOpen(&g_hwi, WAVE_MAPPER, &wfx, (DWORD_PTR)waveInProc, 0, CALLBACK_FUNCTION);
		if (res != MMSYSERR_NOERROR || !g_hwi) {
			g_hwi = NULL;
			return false;
		}
		g_running = true;
		for (int i = 0; i < NUM_BUFS; i++) {
			std::memset(&g_hdrs[i], 0, sizeof(WAVEHDR));
			g_hdrs[i].lpData = (LPSTR)g_pcmBufs[i];
			g_hdrs[i].dwBufferLength = FRAME_SAMPLES * sizeof(short);
			waveInPrepareHeader(g_hwi, &g_hdrs[i], sizeof(WAVEHDR));
			waveInAddBuffer(g_hwi, &g_hdrs[i], sizeof(WAVEHDR));
		}
		if (waveInStart(g_hwi) != MMSYSERR_NOERROR) {
			g_running = false;
			waveInReset(g_hwi);
			for (int i = 0; i < NUM_BUFS; i++) waveInUnprepareHeader(g_hwi, &g_hdrs[i], sizeof(WAVEHDR));
			waveInClose(g_hwi);
			g_hwi = NULL;
			return false;
		}
		return true;
	}

	static void stopCapture() {
		if (!g_running && !g_hwi) return;
		g_running = false;
		g_level = 0.0f;
		HWAVEIN h = g_hwi;
		g_hwi = NULL;
		if (h) {
			waveInReset(h);
			for (int i = 0; i < NUM_BUFS; i++) waveInUnprepareHeader(h, &g_hdrs[i], sizeof(WAVEHDR));
			waveInClose(h);
		}
		if (g_csInit) {
			EnterCriticalSection(&g_cs);
			g_queue.clear();
			LeaveCriticalSection(&g_cs);
		}
	}

	static int pollFrame(unsigned char* dst, int maxLen) {
		if (!g_csInit || !dst || maxLen < 164) return 0;
		EnterCriticalSection(&g_cs);
		if (g_queue.empty()) {
			LeaveCriticalSection(&g_cs);
			return 0;
		}
		std::vector<unsigned char> front = std::move(g_queue.front());
		g_queue.pop_front();
		LeaveCriticalSection(&g_cs);
		int sz = (int)front.size();
		if (sz > maxLen) sz = maxLen;
		if (sz > 0) std::memcpy(dst, front.data(), sz);
		return sz;
	}

	static float getLevel() {
		return g_running ? g_level : 0.0f;
	}
}
')
#elseif (cpp && android)
@:cppFileCode('
#include <jni.h>
#include <deque>
#include <array>
#include <mutex>
#include <cstring>

namespace uli_voice_and {
	static const int FRAME_BYTES = 164;
	static const int MAX_QUEUE = 10;
	// Intentionally heap-leaked so JNI capture thread can never lock a destroyed mutex during exit().
	static std::mutex& queueMutex() {
		static std::mutex* m = new std::mutex();
		return *m;
	}
	static std::deque<std::array<unsigned char, FRAME_BYTES>>& queueRef() {
		static auto* q = new std::deque<std::array<unsigned char, FRAME_BYTES>>();
		return *q;
	}

	static int pollFrame(unsigned char* dst, int maxLen) {
		if (!dst || maxLen < FRAME_BYTES) return 0;
		std::lock_guard<std::mutex> lock(queueMutex());
		auto& q = queueRef();
		if (q.empty()) return 0;
		const auto& front = q.front();
		std::memcpy(dst, front.data(), FRAME_BYTES);
		q.pop_front();
		return FRAME_BYTES;
	}
}

extern "C" JNIEXPORT __attribute__((visibility("default"))) void JNICALL
Java_com_ulisegas_ulisegasengine_AndroidVoiceCapture_nativePushFrame(JNIEnv* env, jclass clazz, jbyteArray data, jint len) {
	if (!env || !data || len != uli_voice_and::FRAME_BYTES) return;
	std::array<unsigned char, uli_voice_and::FRAME_BYTES> pkt;
	env->GetByteArrayRegion(data, 0, uli_voice_and::FRAME_BYTES, reinterpret_cast<jbyte*>(pkt.data()));
	if (env->ExceptionCheck()) { env->ExceptionClear(); return; }
	std::lock_guard<std::mutex> lock(uli_voice_and::queueMutex());
	auto& q = uli_voice_and::queueRef();
	while ((int)q.size() >= uli_voice_and::MAX_QUEUE) q.pop_front();
	q.push_back(pkt);
}

extern "C" JNIEXPORT __attribute__((visibility("default"))) void JNICALL
Java_com_ulisegas_ulisegasengine_AndroidVoiceCapture_nativeClearFrames(JNIEnv* env, jclass clazz) {
	std::lock_guard<std::mutex> lock(uli_voice_and::queueMutex());
	uli_voice_and::queueRef().clear();
}
')
#elseif (cpp && linux)
@:cppFileCode('
#include <dlfcn.h>
#include <pthread.h>
#include <unistd.h>
#include <vector>
#include <deque>
#include <cmath>
#include <cstring>

namespace uli_voice_linux {
	static const int SAMPLE_RATE = 16000;
	static const int FRAME_SAMPLES = 320; // 20 ms
	static const int MAX_QUEUE = 10;
	static const int AL_FORMAT_MONO16 = 0x1101;
	static const int ALC_CAPTURE_SAMPLES = 0x312;

	static const int IMA_STEP_TABLE[89] = {
		7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
		34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143,
		157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
		724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
		3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
		15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
	};
	static const int IMA_INDEX_TABLE[16] = {
		-1, -1, -1, -1, 2, 4, 6, 8,
		-1, -1, -1, -1, 2, 4, 6, 8
	};

	typedef void* (*FnOpen)(const char*, unsigned int, int, int);
	typedef unsigned char (*FnClose)(void*);
	typedef void (*FnStart)(void*);
	typedef void (*FnStop)(void*);
	typedef void (*FnSamples)(void*, void*, int);
	typedef void (*FnGetInt)(void*, int, int, int*);

	static void* g_lib = nullptr;
	static FnOpen p_open = nullptr;
	static FnClose p_close = nullptr;
	static FnStart p_start = nullptr;
	static FnStop p_stop = nullptr;
	static FnSamples p_samples = nullptr;
	static FnGetInt p_getInt = nullptr;

	static void* g_dev = nullptr;
	static pthread_t g_thread;
	static bool g_threadStarted = false;
	static pthread_mutex_t g_mtx = PTHREAD_MUTEX_INITIALIZER;
	static volatile bool g_running = false;
	static volatile float g_level = 0.0f;
	static volatile float g_micGain = 1.0f;
	static int g_stepIdx = 0;
	static int g_hangover = 0;
	static std::deque<std::vector<unsigned char>> g_queue;

	static bool loadOpenAL() {
		if (p_open && p_close && p_start && p_stop && p_samples && p_getInt) return true;
		if (!g_lib) g_lib = dlopen("libopenal.so.1", RTLD_LAZY);
		if (!g_lib) g_lib = dlopen("libopenal.so", RTLD_LAZY);
		if (!g_lib) return false;
		p_open = reinterpret_cast<FnOpen>(dlsym(g_lib, "alcCaptureOpenDevice"));
		p_close = reinterpret_cast<FnClose>(dlsym(g_lib, "alcCaptureCloseDevice"));
		p_start = reinterpret_cast<FnStart>(dlsym(g_lib, "alcCaptureStart"));
		p_stop = reinterpret_cast<FnStop>(dlsym(g_lib, "alcCaptureStop"));
		p_samples = reinterpret_cast<FnSamples>(dlsym(g_lib, "alcCaptureSamples"));
		p_getInt = reinterpret_cast<FnGetInt>(dlsym(g_lib, "alcGetIntegerv"));
		return p_open && p_close && p_start && p_stop && p_samples && p_getInt;
	}

	static void setMicGain(float g) {
		if (!(g == g)) g = 1.0f;
		if (g < 0.5f) g = 0.5f;
		else if (g > 3.0f) g = 3.0f;
		g_micGain = g;
	}

	static inline short applyMicGainAndLimiter(short raw, float gain) {
		double x = (raw / 32768.0) * (double)gain;
		const double knee = 0.52;
		const double ceilVal = 0.86;
		double ax = std::fabs(x);
		if (ax > knee) {
			double excess = (ax - knee) / (ceilVal - knee);
			double shaped = knee + (ceilVal - knee) * std::tanh(excess);
			x = (x < 0.0) ? -shaped : shaped;
		}
		int v = (int)std::lround(x * 32767.0);
		if (v > 32767) v = 32767;
		else if (v < -32768) v = -32768;
		return (short)v;
	}

	static inline int encodeNibble(int sample, int &pred, int &stepIdx) {
		int step = IMA_STEP_TABLE[stepIdx];
		int diff = sample - pred;
		int code = 0;
		if (diff < 0) { code = 8; diff = -diff; }
		if (diff >= step) { code |= 4; diff -= step; }
		if (diff >= (step >> 1)) { code |= 2; diff -= (step >> 1); }
		if (diff >= (step >> 2)) { code |= 1; }
		int delta = step >> 3;
		if (code & 4) delta += step;
		if (code & 2) delta += (step >> 1);
		if (code & 1) delta += (step >> 2);
		pred = (code & 8) ? (pred - delta) : (pred + delta);
		if (pred > 32767) pred = 32767;
		else if (pred < -32768) pred = -32768;
		stepIdx += IMA_INDEX_TABLE[code & 0x0F];
		if (stepIdx < 0) stepIdx = 0;
		else if (stepIdx > 88) stepIdx = 88;
		return code;
	}

	static void* captureLoop(void*) {
		short rawPcm[FRAME_SAMPLES];
		short proc[FRAME_SAMPLES];
		while (g_running) {
			int avail = 0;
			p_getInt(g_dev, ALC_CAPTURE_SAMPLES, 1, &avail);
			while (avail >= FRAME_SAMPLES && g_running) {
				p_samples(g_dev, rawPcm, FRAME_SAMPLES);
				avail -= FRAME_SAMPLES;

				float gain = g_micGain;
				double sumSq = 0.0;
				for (int i = 0; i < FRAME_SAMPLES; i++) {
					short limited = applyMicGainAndLimiter(rawPcm[i], gain);
					proc[i] = limited;
					double s = limited / 32768.0;
					sumSq += s * s;
				}
				float rms = (float)std::sqrt(sumSq / FRAME_SAMPLES);
				float norm = rms * 6.5f;
				if (norm > 1.0f) norm = 1.0f;
				float nextLvl = g_level * 0.45f + norm * 0.55f;

				bool sendFrame = false;
				if (norm >= 0.04f) {
					g_hangover = 18;
					sendFrame = true;
					g_level = nextLvl;
				} else if (g_hangover > 0) {
					g_hangover--;
					sendFrame = true;
					g_level = nextLvl * 0.85f;
				} else {
					g_level *= 0.65f;
				}

				if (sendFrame) {
					std::vector<unsigned char> pkt(4 + FRAME_SAMPLES / 2);
					int pred = proc[0];
					int lvlByte = (int)std::lround(g_level * 255.0f);
					if (lvlByte < 1) lvlByte = 1;
					if (lvlByte > 255) lvlByte = 255;
					pkt[0] = (unsigned char)(pred & 0xFF);
					pkt[1] = (unsigned char)((pred >> 8) & 0xFF);
					pkt[2] = (unsigned char)(g_stepIdx & 0xFF);
					pkt[3] = (unsigned char)(lvlByte & 0xFF);
					int outPos = 4;
					for (int i = 0; i < FRAME_SAMPLES; i += 2) {
						int n0 = encodeNibble(proc[i], pred, g_stepIdx);
						int n1 = encodeNibble(proc[i + 1], pred, g_stepIdx);
						pkt[outPos++] = (unsigned char)((n0 & 0x0F) | ((n1 & 0x0F) << 4));
					}
					pthread_mutex_lock(&g_mtx);
					while ((int)g_queue.size() >= MAX_QUEUE) g_queue.pop_front();
					g_queue.push_back(std::move(pkt));
					pthread_mutex_unlock(&g_mtx);
				}
			}
			usleep(5000);
		}
		return nullptr;
	}

	static bool startCapture() {
		pthread_mutex_lock(&g_mtx);
		if (g_running) { pthread_mutex_unlock(&g_mtx); return true; }
		g_queue.clear();
		g_level = 0.0f;
		g_stepIdx = 0;
		g_hangover = 0;
		pthread_mutex_unlock(&g_mtx);

		if (!loadOpenAL()) return false;
		g_dev = p_open(nullptr, SAMPLE_RATE, AL_FORMAT_MONO16, FRAME_SAMPLES * 8);
		if (!g_dev) return false;
		p_start(g_dev);
		g_running = true;
		if (pthread_create(&g_thread, nullptr, captureLoop, nullptr) != 0) {
			g_running = false;
			p_stop(g_dev);
			p_close(g_dev);
			g_dev = nullptr;
			return false;
		}
		g_threadStarted = true;
		return true;
	}

	static void stopCapture() {
		if (!g_running && !g_dev && !g_threadStarted) return;
		g_running = false;
		g_level = 0.0f;
		if (g_threadStarted) {
			pthread_join(g_thread, nullptr);
			g_threadStarted = false;
		}
		if (g_dev) {
			p_stop(g_dev);
			p_close(g_dev);
			g_dev = nullptr;
		}
		pthread_mutex_lock(&g_mtx);
		g_queue.clear();
		pthread_mutex_unlock(&g_mtx);
	}

	static int pollFrame(unsigned char* dst, int maxLen) {
		if (!dst || maxLen < 164) return 0;
		pthread_mutex_lock(&g_mtx);
		if (g_queue.empty()) {
			pthread_mutex_unlock(&g_mtx);
			return 0;
		}
		std::vector<unsigned char> front = std::move(g_queue.front());
		g_queue.pop_front();
		pthread_mutex_unlock(&g_mtx);
		int sz = (int)front.size();
		if (sz > maxLen) sz = maxLen;
		if (sz > 0) std::memcpy(dst, front.data(), sz);
		return sz;
	}

	static float getLevel() {
		return g_running ? g_level : 0.0f;
	}
}
')
#end

@:keep
class OnlineVoiceChat
{
	public static inline final SAMPLE_RATE:Int = 16000;
	public static inline final FRAME_SAMPLES:Int = 320;
	public static inline final ADPCM_FRAME_BYTES:Int = 164; // 4 header + 160 nibbles (16 kHz direct P2P)
	public static inline final FALLBACK_SAMPLE_RATE:Int = 8000;
	public static inline final FALLBACK_FRAME_SAMPLES:Int = 160;
	public static inline final FALLBACK_ADPCM_BYTES:Int = 84; // 4 header + 80 nibbles (8 kHz ultra-low-BW Render WS fallback = 4.2 KB/s)
	public static inline final VOICE_BINARY_OPCODE:Int = 0x02;
	public static inline final VOICE_TARGETED_OPCODE:Int = 0x03;
	static inline final MAX_PAN:Float = 0.42;

	static final IMA_STEP_TABLE:Array<Int> = [
		7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
		34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143,
		157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
		724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
		3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
		15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
	];
	static final IMA_INDEX_TABLE:Array<Int> = [
		-1, -1, -1, -1, 2, 4, 6, 8,
		-1, -1, -1, -1, 2, 4, 6, 8
	];

	public static var micEnabled(default, null):Bool = false;
	public static var awaitingMicPermission(default, null):Bool = false;
	public static var localLevel(default, null):Float = 0.0;
	public static var muteAllActive(default, null):Bool = false;
	public static var onVoiceNotice:String->Void = null;
	public static var onNeedConsentModal:Void->Void = null;

	static var _peers:Map<String, VoicePeerStream> = new Map();
	static var _peerPans:Map<String, Float> = new Map();
	static var _peerVolumes:Map<String, Float> = new Map();
	static var _mutedPeers:Map<String, Bool> = new Map();
	static var _explicitlyUnmutedPeers:Map<String, Bool> = new Map();
	static var _txSeq:Int = 0;
	static var _accountVoiceConsent:Int = 0; // 0 = unknown/not asked, 1 = accepted, -1 = declined
	static var _hasAccountSignedIn:Bool = false;
	static var _lastUpdateAt:Float = 0.0;
	static var _lastLocalActiveAt:Float = 0.0;
	static var _lobbyDuckHold:Float = 0.0;
	static var _lobbyDuckVol:Float = -1.0;
	#if windows
	static var _winPollScratch:Bytes = null;
	#elseif (cpp && linux)
	static var _linPollScratch:Bytes = null;
	#elseif android
	static var _andPollScratch:Bytes = null;
	#end
	#if lime_openal
	static var _decodePcmBytes:Bytes = null;
	#end
	static var _transcodePcm16:Bytes = null;
	static var _transcodeStepIdx:Int = 0;
	static var _p2pRxScratch:Array<Bytes> = [];

	#if android
	static var _jniInit:Bool = false;
	static var _jniHasPerm:Dynamic = null;
	static var _jniReqPerm:Dynamic = null;
	static var _jniConsumeGranted:Dynamic = null;
	static var _jniConsumeDenied:Dynamic = null;
	static var _jniStartCap:Dynamic = null;
	static var _jniStopCap:Dynamic = null;
	static var _jniIsCap:Dynamic = null;
	static var _jniGetLvl:Dynamic = null;
	static var _jniPollFrame:Dynamic = null;
	static var _jniSetMicGain:Dynamic = null;

	static function ensureJni()
	{
		if (_jniInit) return;
		_jniInit = true;
		try
		{
			var cls = 'com/ulisegas/ulisegasengine/AndroidVoiceCapture';
			_jniHasPerm = lime.system.JNI.createStaticMethod(cls, 'hasPermission', '()Z');
			_jniReqPerm = lime.system.JNI.createStaticMethod(cls, 'requestPermission', '()V');
			_jniConsumeGranted = lime.system.JNI.createStaticMethod(cls, 'consumePermissionJustGranted', '()Z');
			_jniConsumeDenied = lime.system.JNI.createStaticMethod(cls, 'consumePermissionDenied', '()Z');
			_jniStartCap = lime.system.JNI.createStaticMethod(cls, 'startCapture', '()Z');
			_jniStopCap = lime.system.JNI.createStaticMethod(cls, 'stopCapture', '()V');
			_jniIsCap = lime.system.JNI.createStaticMethod(cls, 'isCapturing', '()Z');
			_jniGetLvl = lime.system.JNI.createStaticMethod(cls, 'getCurrentLevelByte', '()I');
			_jniPollFrame = lime.system.JNI.createStaticMethod(cls, 'pollEncodedFrame', '()Ljava/lang/String;');
			_jniSetMicGain = lime.system.JNI.createStaticMethod(cls, 'setMicGain', '(F)V');
		}
		catch (e:Dynamic)
		{
			trace('[OnlineVoiceChat] Android JNI init error: $e');
		}
	}
	#end

	static inline function clockNow():Float
	{
		return #if sys Sys.time() #else haxe.Timer.stamp() #end;
	}

	public static function syncAccountConsent(signedIn:Bool, accountConsent:Int)
	{
		_hasAccountSignedIn = signedIn;
		_accountVoiceConsent = signedIn ? accountConsent : 0;
		if (!hasConsent())
		{
			stopMic();
			clearAllPeers();
		}
		syncServerVoiceFlag();
	}

	public static function needsConsentPrompt():Bool
	{
		if (ClientPrefs.data.onlineVoiceConsent == 0) return true;
		if (_hasAccountSignedIn && _accountVoiceConsent == 0) return true;
		return false;
	}

	public static function hasConsent():Bool
	{
		if (ClientPrefs.data.onlineVoiceConsent != 1) return false;
		if (_hasAccountSignedIn && _accountVoiceConsent != 1) return false;
		return true;
	}

	public static function applyConsentChoice(accepted:Bool)
	{
		var val:Int = accepted ? 1 : -1;
		ClientPrefs.data.onlineVoiceConsent = val;
		ClientPrefs.saveSettings();
		if (_hasAccountSignedIn)
			_accountVoiceConsent = val;

		if (!accepted)
		{
			stopMic();
			clearAllPeers();
		}
		OnlineManager.sendVoiceConsent(accepted);
	}

	public static function syncServerVoiceFlag()
	{
		if (OnlineManager.connected)
		{
			OnlineManager.sendVoiceConsent(hasConsent());
			OnlineManager.sendClientPresenceFlags(true);
		}
	}

	public static function toggleMic():Bool
	{
		if (micEnabled)
		{
			stopMic();
			return false;
		}
		return startMic();
	}

	public static function startMic():Bool
	{
		if (!hasConsent())
		{
			if (onNeedConsentModal != null)
				onNeedConsentModal();
			else if (onVoiceNotice != null)
				onVoiceNotice(Language.getPhrase('online_voice_need_consent', 'Confirm Voice Chat notice first to use your mic.'));
			return false;
		}
		if (OnlineManager.room == null || !OnlineManager.connected || OnlineManager.isPassiveSpectator())
			return false;

		syncMicGain();

		#if android
		ensureJni();
		var hasPerm = false;
		try { if (_jniHasPerm != null) hasPerm = (_jniHasPerm() == true); } catch (_:Dynamic) {}
		if (!hasPerm)
		{
			awaitingMicPermission = true;
			try { if (_jniReqPerm != null) _jniReqPerm(); } catch (_:Dynamic) {}
			if (onVoiceNotice != null)
				onVoiceNotice(Language.getPhrase('online_voice_perm_request', 'Allow microphone permission to speak...'));
			return false;
		}
		var started = false;
		try { if (_jniStartCap != null) started = (_jniStartCap() == true); } catch (_:Dynamic) {}
		micEnabled = started;
		awaitingMicPermission = false;
		if (!started && onVoiceNotice != null)
			onVoiceNotice(Language.getPhrase('online_voice_mic_err', 'Could not access microphone.'));
		return started;
		#elseif windows
		var ok:Bool = untyped __cpp__('uli_voice_win::startCapture()');
		micEnabled = ok;
		if (!ok && onVoiceNotice != null)
			onVoiceNotice(Language.getPhrase('online_voice_mic_err', 'Could not access microphone.'));
		return ok;
		#elseif (cpp && linux)
		var ok:Bool = untyped __cpp__('uli_voice_linux::startCapture()');
		micEnabled = ok;
		if (!ok && onVoiceNotice != null)
			onVoiceNotice(Language.getPhrase('online_voice_mic_err', 'Could not access microphone.'));
		return ok;
		#else
		if (onVoiceNotice != null)
			onVoiceNotice(Language.getPhrase('online_voice_unsupported', 'Voice capture is not supported on this platform.'));
		return false;
		#end
	}

	public static function stopMic()
	{
		awaitingMicPermission = false;
		localLevel = 0.0;
		if (!micEnabled) return;
		micEnabled = false;
		#if android
		try { if (_jniStopCap != null) _jniStopCap(); } catch (_:Dynamic) {}
		#elseif windows
		untyped __cpp__('uli_voice_win::stopCapture()');
		#elseif (cpp && linux)
		untyped __cpp__('uli_voice_linux::stopCapture()');
		#end
	}

	public static function setPeerPan(peerId:String, rawPan:Float)
	{
		if (peerId == null || peerId.length == 0) return;
		var clamped = Math.max(-MAX_PAN, Math.min(MAX_PAN, rawPan));
		_peerPans.set(peerId, clamped);
		var p = _peers.get(peerId);
		if (p != null) p.targetPan = clamped;
	}

	public static function getPeerVolume(peerId:String):Float
	{
		if (peerId == null || peerId.length == 0 || !_peerVolumes.exists(peerId)) return 1.0;
		var v:Float = _peerVolumes.get(peerId);
		if (Math.isNaN(v) || !Math.isFinite(v)) return 1.0;
		return Math.max(0.0, Math.min(2.0, v));
	}

	public static function setPeerVolume(peerId:String, volume:Float)
	{
		if (peerId == null || peerId.length == 0 || peerId == OnlineManager.myId) return;
		var clamped:Float = (Math.isNaN(volume) || !Math.isFinite(volume)) ? 1.0 : Math.max(0.0, Math.min(2.0, volume));
		if (Math.abs(clamped - 1.0) < 0.005)
			_peerVolumes.remove(peerId);
		else
			_peerVolumes.set(peerId, clamped);
		if (clamped > 0.001)
		{
			if (_mutedPeers.get(peerId) == true)
				_mutedPeers.remove(peerId);
			if (muteAllActive)
				_explicitlyUnmutedPeers.set(peerId, true);
		}
		#if lime_openal
		var p = _peers.get(peerId);
		if (p != null && p.source != null)
		{
			try { AL.sourcef(p.source, AL.GAIN, getEffectivePeerGain(peerId)); } catch (_:Dynamic) {}
		}
		#end
	}

	public static inline function getEffectivePeerGain(peerId:String):Float
	{
		if (isPeerMuted(peerId)) return 0.0;
		var master = Math.max(0.0, Math.min(1.5, ClientPrefs.data.onlineVoiceVolume));
		return master * getPeerVolume(peerId);
	}

	public static function isPeerMuted(peerId:String):Bool
	{
		if (peerId == null || peerId.length == 0 || peerId == OnlineManager.myId) return false;
		if (_mutedPeers.get(peerId) == true) return true;
		if (muteAllActive && !_explicitlyUnmutedPeers.exists(peerId)) return true;
		return false;
	}

	public static function setPeerMuted(peerId:String, muted:Bool)
	{
		if (peerId == null || peerId.length == 0 || peerId == OnlineManager.myId) return;
		if (muted)
		{
			_explicitlyUnmutedPeers.remove(peerId);
			if (!muteAllActive)
				_mutedPeers.set(peerId, true);
			else
				_mutedPeers.remove(peerId);
			disposePeer(peerId);
		}
		else
		{
			_mutedPeers.remove(peerId);
			if (muteAllActive)
				_explicitlyUnmutedPeers.set(peerId, true);
		}
		OnlineManager.sendClientPresenceFlags(true);
	}

	static var _visualLevels:Map<String, {level:Float, ts:Float}> = new Map();

	public static function setRemoteVisualSpeakingLevel(peerId:String, level:Float)
	{
		if (peerId == null || peerId.length == 0 || peerId == OnlineManager.myId) return;
		var clamped = Math.max(0.0, Math.min(1.0, level));
		_visualLevels.set(peerId, {level: clamped, ts: clockNow()});
	}

	public static function getPeerVisualSpeakingLevel(peerId:String):Float
	{
		if (peerId == null || peerId.length == 0) return 0.0;
		if (peerId == OnlineManager.myId) return micEnabled ? localLevel : 0.0;
		var audioLvl:Float = hasConsent() ? getPeerSpeakingLevel(peerId) : 0.0;
		var vis = _visualLevels.get(peerId);
		var visLvl = 0.0;
		if (vis != null && (clockNow() - vis.ts) < 0.55)
			visLvl = vis.level;
		return Math.max(audioLvl, visLvl);
	}

	public static function getMutedPeerIdsForRoom():Array<String>
	{
		var out:Array<String> = [];
		if (OnlineManager.room == null || OnlineManager.room.members == null) return out;
		for (m in OnlineManager.room.members)
		{
			if (m == null || m.id == null || m.id == OnlineManager.myId) continue;
			if (isPeerMuted(m.id)) out.push(m.id);
		}
		return out;
	}

	public static function setMuteAll(active:Bool)
	{
		muteAllActive = active;
		_explicitlyUnmutedPeers.clear();
		_mutedPeers.clear();
		if (active)
			clearAllPeers();
		OnlineManager.sendClientPresenceFlags(true);
	}

	public static function toggleMuteAll():Bool
	{
		setMuteAll(!muteAllActive);
		return muteAllActive;
	}

	public static function getExplicitlyUnmutedCount():Int
	{
		if (!muteAllActive) return 0;
		var cnt = 0;
		if (OnlineManager.room != null && OnlineManager.room.members != null)
		{
			for (m in OnlineManager.room.members)
			{
				if (m != null && m.id != null && m.id != OnlineManager.myId && _explicitlyUnmutedPeers.exists(m.id))
					cnt++;
			}
		}
		else
		{
			for (_ in _explicitlyUnmutedPeers.keys()) cnt++;
		}
		return cnt;
	}

	public static function togglePeerMuted(peerId:String):Bool
	{
		var next = !isPeerMuted(peerId);
		setPeerMuted(peerId, next);
		return next;
	}

	public static function getPeerSpeakingLevel(peerId:String):Float
	{
		if (peerId == null) return 0.0;
		if (peerId == OnlineManager.myId) return localLevel;
		if (isPeerMuted(peerId) || getPeerVolume(peerId) <= 0.001) return 0.0;
		var p = _peers.get(peerId);
		return p != null ? p.level : 0.0;
	}

	public static function isPeerTalking(peerId:String):Bool
	{
		return getPeerSpeakingLevel(peerId) > 0.06;
	}

	public static function getMicGain():Float
	{
		var g:Float = ClientPrefs.data.onlineMicGain;
		if (Math.isNaN(g) || !Math.isFinite(g)) g = 1.0;
		return Math.max(0.5, Math.min(3.0, g));
	}

	public static function setMicGain(gain:Float)
	{
		var clamped:Float = Math.isNaN(gain) ? 1.0 : Math.max(0.5, Math.min(3.0, gain));
		ClientPrefs.data.onlineMicGain = clamped;
		syncMicGain();
	}

	public static function syncMicGain()
	{
		var g:Float = getMicGain();
		#if android
		ensureJni();
		try { if (_jniSetMicGain != null) _jniSetMicGain(g); } catch (_:Dynamic) {}
		#elseif windows
		var g32:cpp.Float32 = g;
		untyped __cpp__('uli_voice_win::setMicGain({0})', g32);
		#elseif (cpp && linux)
		var g32:cpp.Float32 = g;
		untyped __cpp__('uli_voice_linux::setMicGain({0})', g32);
		#end
	}

	public static function isRemoteSpeaking():Bool
	{
		if (!hasConsent()) return false;
		for (id => p in _peers)
		{
			if (p != null && !isPeerMuted(id) && getPeerVolume(id) > 0.001 && p.level > 0.06)
				return true;
		}
		return false;
	}

	public static function isAnyoneSpeaking():Bool
	{
		if (!hasConsent()) return false;
		if (micEnabled && localLevel > 0.06) return true;
		return isRemoteSpeaking();
	}

	static var _p2pSyncRoomSig:String = '';
	static var _p2pSyncRoomId:String = '';
	static var _p2pSyncMyId:String = '';
	static var _peerIdsScratch:Array<String> = [];
	#if lime_openal
	static var _decodeViewFull:UInt8Array = null;
	static var _decodeViewHalf:UInt8Array = null;
	#end

	public static function getActiveSpeakers():Array<{id:String, level:Float}>
	{
		var out:Array<{id:String, level:Float}> = [];
		if (!hasConsent()) return out;
		if (micEnabled && localLevel > 0.06 && OnlineManager.myId != null && OnlineManager.myId.length > 0)
			out.push({id: OnlineManager.myId, level: localLevel});
		for (id => p in _peers)
		{
			if (p != null && !isPeerMuted(id) && getPeerVolume(id) > 0.001 && p.level > 0.06)
				out.push({id: id, level: p.level});
		}
		return out;
	}

	public static function update()
	{
		var now:Float = clockNow();
		var dt:Float = (_lastUpdateAt > 0.0) ? Math.max(0.0, Math.min(0.05, now - _lastUpdateAt)) : 0.016;
		_lastUpdateAt = now;

		if (!OnlineManager.connected || OnlineManager.room == null)
		{
			if (micEnabled || awaitingMicPermission) stopMic();
			if (_peers.keys().hasNext()) clearAllPeers();
			_visualLevels.clear();
			_p2pSyncRoomSig = '';
			_p2pSyncRoomId = '';
			_p2pSyncMyId = '';
			if (OnlineP2PVoice.isRunning()) OnlineP2PVoice.stop();
			return;
		}

		// maintain direct P2P UDP voice mesh for all room peers & drain incoming direct P2P voice frames
		OnlineManager.sendVoiceSpeakLevel(micEnabled ? localLevel : 0.0);
		if (hasConsent() && OnlineManager.myId != null && OnlineManager.myId.length > 0)
		{
			var roomMembers = OnlineManager.room.members;
			var peerChanged = (_p2pSyncRoomId != OnlineManager.room.id || _p2pSyncMyId != OnlineManager.myId);
			var pIdx = 0;
			if (roomMembers != null)
			{
				for (rm in roomMembers)
				{
					if (rm != null && rm.id != null && rm.id != OnlineManager.myId)
					{
						if (pIdx >= _peerIdsScratch.length || _peerIdsScratch[pIdx] != rm.id)
							peerChanged = true;
						pIdx++;
					}
				}
			}
			if (pIdx != _peerIdsScratch.length) peerChanged = true;
			if (peerChanged || !OnlineP2PVoice.isRunning())
			{
				_p2pSyncRoomId = OnlineManager.room.id;
				_p2pSyncMyId = OnlineManager.myId;
				_peerIdsScratch.resize(0);
				if (roomMembers != null)
				{
					for (rm in roomMembers)
						if (rm != null && rm.id != null && rm.id != OnlineManager.myId)
							_peerIdsScratch.push(rm.id);
				}
				OnlineP2PVoice.syncRoom(OnlineManager.room.id, OnlineManager.myId, _peerIdsScratch);
			}
			_p2pRxScratch.resize(0);
			OnlineP2PVoice.drainIncomingFrames(_p2pRxScratch);
			for (rxPkt in _p2pRxScratch)
				onIncomingVoicePacket(rxPkt);
		}
		else
		{
			_p2pSyncRoomSig = '';
			_p2pSyncRoomId = '';
			_p2pSyncMyId = '';
			if (OnlineP2PVoice.isRunning()) OnlineP2PVoice.stop();
		}

		#if android
		if (awaitingMicPermission)
		{
			ensureJni();
			var granted = false;
			var denied = false;
			try { if (_jniConsumeGranted != null) granted = (_jniConsumeGranted() == true); } catch (_:Dynamic) {}
			try { if (_jniConsumeDenied != null) denied = (_jniConsumeDenied() == true); } catch (_:Dynamic) {}
			if (granted)
			{
				awaitingMicPermission = false;
				if (startMic() && onVoiceNotice != null)
					onVoiceNotice(Language.getPhrase('online_voice_mic_on', 'Microphone active!'));
			}
			else if (denied)
			{
				awaitingMicPermission = false;
				if (onVoiceNotice != null)
					onVoiceNotice(Language.getPhrase('online_voice_perm_denied', 'Microphone permission denied.'));
			}
		}
		#end

		if (micEnabled && hasConsent() && !OnlineManager.isPassiveSpectator())
		{
			var rawLvl = 0.0;
			#if android
			ensureJni();
			try
			{
				if (_jniGetLvl != null) rawLvl = (_jniGetLvl() : Int) / 255.0;
				if (_andPollScratch == null) _andPollScratch = Bytes.alloc(ADPCM_FRAME_BYTES);
				var sent = 0;
				while (sent < 4)
				{
					var got:Int = untyped __cpp__('uli_voice_and::pollFrame((unsigned char*){0}->b->getBase(), {1})', _andPollScratch, ADPCM_FRAME_BYTES);
					if (got != ADPCM_FRAME_BYTES) break;
					sendVoiceFrame(_andPollScratch);
					var fl = _andPollScratch.get(3) / 255.0;
					if (fl > rawLvl) rawLvl = fl;
					_lastLocalActiveAt = now;
					sent++;
				}
				while (sent < 4 && _jniPollFrame != null)
				{
					var b64:String = _jniPollFrame();
					if (b64 == null || b64.length == 0) break;
					var adpcm:Bytes = Base64.decode(b64);
					if (adpcm != null && adpcm.length == ADPCM_FRAME_BYTES)
					{
						sendVoiceFrame(adpcm);
						var fl = adpcm.get(3) / 255.0;
						if (fl > rawLvl) rawLvl = fl;
						_lastLocalActiveAt = now;
					}
					sent++;
				}
			}
			catch (_:Dynamic) {}
			#elseif windows
			if (_winPollScratch == null) _winPollScratch = Bytes.alloc(ADPCM_FRAME_BYTES);
			rawLvl = untyped __cpp__('uli_voice_win::getLevel()');
			var sent = 0;
			while (sent < 4)
			{
				var got:Int = untyped __cpp__('uli_voice_win::pollFrame((unsigned char*){0}->b->getBase(), {1})', _winPollScratch, ADPCM_FRAME_BYTES);
				if (got != ADPCM_FRAME_BYTES) break;
				sendVoiceFrame(_winPollScratch);
				var fl = _winPollScratch.get(3) / 255.0;
				if (fl > rawLvl) rawLvl = fl;
				_lastLocalActiveAt = now;
				sent++;
			}
			#elseif (cpp && linux)
			if (_linPollScratch == null) _linPollScratch = Bytes.alloc(ADPCM_FRAME_BYTES);
			rawLvl = untyped __cpp__('uli_voice_linux::getLevel()');
			var sent = 0;
			while (sent < 4)
			{
				var got:Int = untyped __cpp__('uli_voice_linux::pollFrame((unsigned char*){0}->b->getBase(), {1})', _linPollScratch, ADPCM_FRAME_BYTES);
				if (got != ADPCM_FRAME_BYTES) break;
				sendVoiceFrame(_linPollScratch);
				var fl = _linPollScratch.get(3) / 255.0;
				if (fl > rawLvl) rawLvl = fl;
				_lastLocalActiveAt = now;
				sent++;
			}
			#end

			if ((now - _lastLocalActiveAt) > 0.35 && rawLvl < 0.06)
				rawLvl = 0.0;
			localLevel = localLevel + (rawLvl - localLevel) * Math.min(1.0, dt * 18.0);
			if (localLevel < 0.01) localLevel = 0.0;
		}
		else
		{
			localLevel = Math.max(0.0, localLevel - dt * 5.0);
		}

		var staleIds:Array<String> = null;
		for (id => p in _peers)
		{
			if (p == null) continue;
			var age:Float = now - p.lastPacketAt;
			if (age > 0.28) p.targetLevel = 0.0;
			p.level = p.level + (p.targetLevel - p.level) * Math.min(1.0, dt * 16.0);
			if (p.level < 0.01) p.level = 0.0;

			p.pan = p.pan + (p.targetPan - p.pan) * Math.min(1.0, dt * 8.0);
			#if lime_openal
			if (p.source != null)
			{
				try
				{
					AL.source3f(p.source, AL.POSITION, p.pan, 0.0, -1.25);
					AL.sourcef(p.source, AL.GAIN, getEffectivePeerGain(id));
					var proc:Int = AL.getSourcei(p.source, AL.BUFFERS_PROCESSED);
					if (proc > 0)
					{
						var unq = AL.sourceUnqueueBuffers(p.source, proc);
						if (unq != null)
						{
							for (b in unq) p.freeBuffers.push(b);
						}
					}
				}
				catch (_:Dynamic) {}
			}
			#end
			if (age > 15.0)
			{
				if (staleIds == null) staleIds = [];
				staleIds.push(id);
			}
		}
		if (staleIds != null)
			for (sid in staleIds)
				disposePeer(sid);

		updateLobbyMusicDucking(dt);
	}

	static function updateLobbyMusicDucking(dt:Float)
	{
		if (!OnlineManager.connected || OnlineManager.room == null || OnlineManager.isInMatch())
		{
			_lobbyDuckHold = 0.0;
			_lobbyDuckVol = -1.0;
			return;
		}
		var mus = flixel.FlxG.sound != null ? flixel.FlxG.sound.music : null;
		if (mus == null || !mus.playing)
		{
			_lobbyDuckVol = -1.0;
			return;
		}
		// HaxeFlixel keeps mus.fadeTween non-null even after fadeIn finishes; check.active
		if (mus.fadeTween != null && mus.fadeTween.active)
		{
			_lobbyDuckVol = mus.volume;
			return;
		}

		var baseVol:Float = online.states.OnlineMenuState.isPlayingLobbyTheme ? 0.65 : 0.62;
		if (_lobbyDuckVol < 0.0)
			_lobbyDuckVol = (mus.volume > 0.05) ? mus.volume : baseVol;

		if (isAnyoneSpeaking())
			_lobbyDuckHold = 0.45;
		else if (_lobbyDuckHold > 0.0)
			_lobbyDuckHold = Math.max(0.0, _lobbyDuckHold - dt);

		var targetVol:Float = (_lobbyDuckHold > 0.0) ? 0.16 : baseVol;
		var speed:Float = (targetVol < _lobbyDuckVol) ? 12.0 : 3.4;
		_lobbyDuckVol += (targetVol - _lobbyDuckVol) * Math.min(1.0, dt * speed);
		if (Math.abs(mus.volume - _lobbyDuckVol) > 0.004)
			mus.volume = _lobbyDuckVol;
	}

	static function sendVoiceFrame(adpcm:Bytes)
	{
		if (adpcm == null || adpcm.length != ADPCM_FRAME_BYTES) return;
		_txSeq = (_txSeq + 1) & 0xFFFF;
		var lvlByte:Int = adpcm.get(3);

		// primary path: direct Full-Mesh P2P UDP at 16 kHz (0 bytes through Render)
		var totalP2pPeers:Int = OnlineP2PVoice.isSupported() ? OnlineP2PVoice.getTotalPeerCount() : 0;
		if (OnlineP2PVoice.isSupported() && OnlineManager.myId != null && OnlineManager.myId.length > 0 && totalP2pPeers > 0)
		{
			var fallbackIds = OnlineP2PVoice.sendVoiceFrame(OnlineManager.myId, _txSeq, lvlByte, adpcm);
			if (fallbackIds.length == 0)
				return; // all peers received direct P2P UDP, skip server relay

			// WS fallback only for peers blocked by strict CGNAT/firewall, transcoded to ultra-low-BW 8 kHz
			var compact8k = transcode16kTo8kAdpcm(adpcm);

			// when all room peers currently need WS fallback
			if (fallbackIds.length >= totalP2pPeers)
			{
				var bcastPkt = Bytes.alloc(4 + compact8k.length);
				bcastPkt.set(0, VOICE_BINARY_OPCODE);
				bcastPkt.set(1, _txSeq & 0xFF);
				bcastPkt.set(2, (_txSeq >> 8) & 0xFF);
				bcastPkt.set(3, lvlByte);
				bcastPkt.blit(4, compact8k, 0, compact8k.length);
				OnlineManager.sendVoiceBinaryPacket(bcastPkt);
				return;
			}

			var targetIds:Array<Bytes> = [];
			var targetsBytesTotal = 0;
			for (fid in fallbackIds)
			{
				if (fid == null || fid.length == 0) continue;
				var fb = Bytes.ofString(fid);
				if (fb.length > 0 && fb.length <= 48 && targetIds.length < 16)
				{
					targetIds.push(fb);
					targetsBytesTotal += 1 + fb.length;
				}
			}
			if (targetIds.length == 0) return;

			var pkt = Bytes.alloc(2 + targetsBytesTotal + 3 + compact8k.length);
			pkt.set(0, VOICE_TARGETED_OPCODE);
			pkt.set(1, targetIds.length);
			var pos = 2;
			for (tb in targetIds)
			{
				pkt.set(pos++, tb.length);
				pkt.blit(pos, tb, 0, tb.length);
				pos += tb.length;
			}
			pkt.set(pos++, _txSeq & 0xFF);
			pkt.set(pos++, (_txSeq >> 8) & 0xFF);
			pkt.set(pos++, lvlByte);
			pkt.blit(pos, compact8k, 0, compact8k.length);
			OnlineManager.sendVoiceBinaryPacket(pkt);
			return;
		}

		// fallback path when no P2P peers tracked yet (e.g. non-sys or solo test): compact 8 kHz broadcast
		var fallback8k = transcode16kTo8kAdpcm(adpcm);
		var pkt = Bytes.alloc(4 + fallback8k.length);
		pkt.set(0, VOICE_BINARY_OPCODE);
		pkt.set(1, _txSeq & 0xFF);
		pkt.set(2, (_txSeq >> 8) & 0xFF);
		pkt.set(3, lvlByte);
		pkt.blit(4, fallback8k, 0, fallback8k.length);
		OnlineManager.sendVoiceBinaryPacket(pkt);
	}

	static function transcode16kTo8kAdpcm(adpcm16k:Bytes):Bytes
	{
		if (_transcodePcm16 == null) _transcodePcm16 = Bytes.alloc(FRAME_SAMPLES * 2);
		decodeImaAdpcmFrame(adpcm16k, 0, _transcodePcm16, FRAME_SAMPLES);

		inline function readS16(idx:Int):Int
		{
			var o:Int = idx * 2;
			var v:Int = _transcodePcm16.get(o) | (_transcodePcm16.get(o + 1) << 8);
			return v >= 32768 ? (v - 65536) : v;
		}

		var out = Bytes.alloc(FALLBACK_ADPCM_BYTES);
		var firstSample:Int = (readS16(0) + readS16(1)) >> 1;
		var pred:Int = firstSample;
		var stepIdx:Int = _transcodeStepIdx;
		out.set(0, pred & 0xFF);
		out.set(1, (pred >> 8) & 0xFF);
		out.set(2, stepIdx & 0xFF);
		out.set(3, adpcm16k.get(3));

		var outPos = 4;
		var i = 0;
		while (i < FALLBACK_FRAME_SAMPLES)
		{
			var s0:Int = (readS16(i * 2) + readS16(i * 2 + 1)) >> 1;
			var s1:Int = (readS16((i + 1) * 2) + readS16((i + 1) * 2 + 1)) >> 1;

			var n0 = 0;
			{
				var step = IMA_STEP_TABLE[stepIdx];
				var diff = s0 - pred;
				if (diff < 0) { n0 = 8; diff = -diff; }
				if (diff >= step) { n0 |= 4; diff -= step; }
				if (diff >= (step >> 1)) { n0 |= 2; diff -= (step >> 1); }
				if (diff >= (step >> 2)) { n0 |= 1; }
				var delta = step >> 3;
				if ((n0 & 4) != 0) delta += step;
				if ((n0 & 2) != 0) delta += (step >> 1);
				if ((n0 & 1) != 0) delta += (step >> 2);
				pred = ((n0 & 8) != 0) ? (pred - delta) : (pred + delta);
				if (pred > 32767) pred = 32767;
				else if (pred < -32768) pred = -32768;
				stepIdx += IMA_INDEX_TABLE[n0 & 0x0F];
				if (stepIdx < 0) stepIdx = 0;
				else if (stepIdx > 88) stepIdx = 88;
			}

			var n1 = 0;
			{
				var step = IMA_STEP_TABLE[stepIdx];
				var diff = s1 - pred;
				if (diff < 0) { n1 = 8; diff = -diff; }
				if (diff >= step) { n1 |= 4; diff -= step; }
				if (diff >= (step >> 1)) { n1 |= 2; diff -= (step >> 1); }
				if (diff >= (step >> 2)) { n1 |= 1; }
				var delta = step >> 3;
				if ((n1 & 4) != 0) delta += step;
				if ((n1 & 2) != 0) delta += (step >> 1);
				if ((n1 & 1) != 0) delta += (step >> 2);
				pred = ((n1 & 8) != 0) ? (pred - delta) : (pred + delta);
				if (pred > 32767) pred = 32767;
				else if (pred < -32768) pred = -32768;
				stepIdx += IMA_INDEX_TABLE[n1 & 0x0F];
				if (stepIdx < 0) stepIdx = 0;
				else if (stepIdx > 88) stepIdx = 88;
			}

			out.set(outPos++, (n0 & 0x0F) | ((n1 & 0x0F) << 4));
			i += 2;
		}
		_transcodeStepIdx = stepIdx;
		return out;
	}

	public static function onIncomingVoicePacket(data:Bytes)
	{
		// HARD CONSENT GATE: never decode or play a single sample unless user accepted voice chat
		if (!hasConsent()) return;
		if (data == null || data.length < 8 || data.get(0) != VOICE_BINARY_OPCODE) return;

		var idLen:Int = data.get(1);
		if (idLen <= 0 || idLen > 48) return;
		var hdrLen:Int = 2 + idLen + 3;
		var adpcmLen:Int = data.length - hdrLen;
		var isLowBw8k = (adpcmLen == FALLBACK_ADPCM_BYTES);
		if (!isLowBw8k && adpcmLen < ADPCM_FRAME_BYTES) return;
		var sampleCount:Int = isLowBw8k ? FALLBACK_FRAME_SAMPLES : FRAME_SAMPLES;
		var sampleRate:Int = isLowBw8k ? FALLBACK_SAMPLE_RATE : SAMPLE_RATE;

		var senderId:String = data.getString(2, idLen);
		if (senderId == null || senderId.length == 0 || senderId == OnlineManager.myId) return;
		if (isPeerMuted(senderId)) return;

		var seq:Int = data.get(2 + idLen) | (data.get(2 + idLen + 1) << 8);
		var lvlByte:Int = data.get(2 + idLen + 2);
		var adpcmOff:Int = hdrLen;

		var peer = getOrCreatePeer(senderId);
		if (peer == null) return;
		var nowPkt:Float = clockNow();
		if ((nowPkt - peer.lastPacketAt) > 1.8 && peer.recentSeqs != null)
		{
			for (si in 0...peer.recentSeqs.length) peer.recentSeqs[si] = -1;
		}
		if (peer.recentSeqs != null)
		{
			if (peer.recentSeqs.indexOf(seq) >= 0)
				return; // duplicate frame (simultaneous direct P2P UDP + WS fallback probe) -> drop
			peer.recentSeqs[peer.recentSeqWriteIdx] = seq;
			peer.recentSeqWriteIdx = (peer.recentSeqWriteIdx + 1) & 63;
		}
		peer.lastPacketAt = nowPkt;
		peer.targetLevel = Math.max(0.08, Math.min(1.0, lvlByte / 255.0));

		#if lime_openal
		if (peer.source == null) return;
		var buf:ALBuffer = null;
		var queued = false;
		try
		{
			var proc:Int = AL.getSourcei(peer.source, AL.BUFFERS_PROCESSED);
			if (proc > 0)
			{
				var unq = AL.sourceUnqueueBuffers(peer.source, proc);
				if (unq != null)
				{
					for (b in unq) peer.freeBuffers.push(b);
				}
			}
			if (peer.freeBuffers.length == 0)
				return; // drop newest packet if >200ms jitter backlog

			buf = peer.freeBuffers.shift();
			if (buf == null) return;

			if (_decodePcmBytes == null)
			{
				_decodePcmBytes = Bytes.alloc(FRAME_SAMPLES * 2);
				_decodeViewFull = UInt8Array.fromBytes(_decodePcmBytes, 0, FRAME_SAMPLES * 2);
				_decodeViewHalf = UInt8Array.fromBytes(_decodePcmBytes, 0, FALLBACK_FRAME_SAMPLES * 2);
			}
			decodeImaAdpcmFrame(data, adpcmOff, _decodePcmBytes, sampleCount);

			var pcmLen:Int = sampleCount * 2;
			var pcmView:UInt8Array = (sampleCount == FRAME_SAMPLES && _decodeViewFull != null)
				? _decodeViewFull
				: ((sampleCount == FALLBACK_FRAME_SAMPLES && _decodeViewHalf != null) ? _decodeViewHalf : UInt8Array.fromBytes(_decodePcmBytes, 0, pcmLen));
			AL.bufferData(buf, AL.FORMAT_MONO16, pcmView, pcmLen, sampleRate);
			AL.sourceQueueBuffer(peer.source, buf);
			queued = true;

			var st:Int = AL.getSourcei(peer.source, AL.SOURCE_STATE);
			if (st != AL.PLAYING)
			{
				AL.source3f(peer.source, AL.POSITION, peer.pan, 0.0, -1.25);
				AL.sourcef(peer.source, AL.GAIN, getEffectivePeerGain(senderId));
				AL.sourcePlay(peer.source);
			}
		}
		catch (e:Dynamic)
		{
			if (buf != null && !queued && peer != null && peer.freeBuffers != null)
				peer.freeBuffers.push(buf);
			trace('[OnlineVoiceChat] OpenAL playback error: $e');
		}
		#end
	}

	static function decodeImaAdpcmFrame(src:Bytes, off:Int, dstPcm16:Bytes, sampleCount:Int = FRAME_SAMPLES)
	{
		var pLo:Int = src.get(off);
		var pHi:Int = src.get(off + 1);
		var pred:Int = pLo | (pHi << 8);
		if (pred >= 32768) pred -= 65536;
		var stepIdx:Int = src.get(off + 2);
		if (stepIdx < 0) stepIdx = 0;
		else if (stepIdx > 88) stepIdx = 88;

		var inPos:Int = off + 4;
		var outPos = 0;
		for (_ in 0...(sampleCount >> 1))
		{
			var packed:Int = src.get(inPos++);
			for (k in 0...2)
			{
				var code:Int = (k == 0) ? (packed & 0x0F) : ((packed >> 4) & 0x0F);
				var step:Int = IMA_STEP_TABLE[stepIdx];
				var delta:Int = step >> 3;
				if ((code & 4) != 0) delta += step;
				if ((code & 2) != 0) delta += (step >> 1);
				if ((code & 1) != 0) delta += (step >> 2);
				pred = ((code & 8) != 0) ? (pred - delta) : (pred + delta);
				if (pred > 32767) pred = 32767;
				else if (pred < -32768) pred = -32768;
				stepIdx += IMA_INDEX_TABLE[code];
				if (stepIdx < 0) stepIdx = 0;
				else if (stepIdx > 88) stepIdx = 88;

				dstPcm16.set(outPos++, pred & 0xFF);
				dstPcm16.set(outPos++, (pred >> 8) & 0xFF);
			}
		}
	}

	static function getOrCreatePeer(peerId:String):VoicePeerStream
	{
		var existing = _peers.get(peerId);
		if (existing != null) return existing;

		var initPan:Float = _peerPans.exists(peerId) ? _peerPans.get(peerId) : 0.0;
		#if lime_openal
		var src:ALSource = null;
		var bufs:Array<ALBuffer> = [];
		try
		{
			src = AL.createSource();
			if (src != null)
			{
				AL.sourcei(src, AL.SOURCE_RELATIVE, AL.TRUE);
				AL.source3f(src, AL.POSITION, initPan, 0.0, -1.25);
				AL.sourcef(src, AL.ROLLOFF_FACTOR, 0.0);
				AL.sourcef(src, AL.GAIN, getEffectivePeerGain(peerId));
				var gen = AL.genBuffers(10);
				if (gen != null && gen.length > 0)
					bufs = gen;
				else
				{
					try { AL.deleteSource(src); } catch (_:Dynamic) {}
					src = null;
				}
			}
		}
		catch (e:Dynamic)
		{
			if (src != null)
			{
				try { AL.deleteSource(src); } catch (_:Dynamic) {}
				src = null;
			}
			trace('[OnlineVoiceChat] OpenAL createSource failed: $e');
		}
		#end

		var seqRing:Array<Int> = [];
		seqRing.resize(64);
		for (si in 0...64) seqRing[si] = -1;
		var peer:VoicePeerStream = {
			id: peerId,
			#if lime_openal
			source: src,
			freeBuffers: bufs,
			#end
			level: 0.0,
			targetLevel: 0.0,
			lastPacketAt: clockNow() - 5.0,
			pan: initPan,
			targetPan: initPan,
			recentSeqs: seqRing,
			recentSeqWriteIdx: 0
		};
		_peers.set(peerId, peer);
		return peer;
	}

	static function disposePeer(peerId:String)
	{
		var p = _peers.get(peerId);
		if (p == null) return;
		_peers.remove(peerId);
		_peerPans.remove(peerId);
		#if lime_openal
		try
		{
			if (p.source != null)
			{
				AL.sourceStop(p.source);
				var q:Int = AL.getSourcei(p.source, AL.BUFFERS_QUEUED);
				if (q > 0)
				{
					var unq = AL.sourceUnqueueBuffers(p.source, q);
					if (unq != null) for (b in unq) AL.deleteBuffer(b);
				}
				AL.deleteSource(p.source);
				p.source = null;
			}
			if (p.freeBuffers != null && p.freeBuffers.length > 0)
			{
				AL.deleteBuffers(p.freeBuffers);
				p.freeBuffers = [];
			}
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function clearAllPeers()
	{
		var ids:Array<String> = [for (k in _peers.keys()) k];
		for (id in ids) disposePeer(id);
		_peerPans.clear();
	}

	public static function shutdown()
	{
		stopMic();
		clearAllPeers();
		_p2pSyncRoomSig = '';
		OnlineP2PVoice.stop();
		muteAllActive = false;
		_explicitlyUnmutedPeers.clear();
		_mutedPeers.clear();
		_peerVolumes.clear();
	}
}
