package backend;

#if (cpp && android)
@:cppFileCode('
#include <jni.h>
#include <signal.h>
#include <unistd.h>
#include <fcntl.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unwind.h>
#include <dlfcn.h>
#include <android/log.h>
#include <atomic>
#include <exception>

namespace {
	static JavaVM* sCrashJvm = nullptr;
	static jclass sMainActivityCls = nullptr;
	static jmethodID sLaunchMethod = nullptr;
	static char sCrashDir[512] = "/sdcard/.UliEngine/crash/";
	static char sInternalCrashDir[512] = "";
	static char sAltStack[131072];
	static char sReportBuf[8192];
	static char sDumpPath[640];
	static char sPendingPath[640];
	static std::atomic<int> sCrashHandled(0);
	static volatile sig_atomic_t sCleanExit = 0;
	static bool sSignalsArmed = false;

	struct UlBacktraceState {
		uintptr_t* current;
		uintptr_t* end;
		int skip;
	};

	static _Unwind_Reason_Code ulUnwindCb(struct _Unwind_Context* ctx, void* arg) {
		UlBacktraceState* st = (UlBacktraceState*)arg;
		uintptr_t pc = _Unwind_GetIP(ctx);
		if (pc != 0) {
			if (st->skip > 0) {
				st->skip--;
			} else {
				if (st->current >= st->end) return _URC_END_OF_STACK;
				*st->current++ = pc;
			}
		}
		return _URC_NO_REASON;
	}

	static const char* signalLabel(int sig) {
		switch (sig) {
			case SIGSEGV: return "SIGSEGV (Segmentation Fault)";
			case SIGABRT: return "SIGABRT (Abort / Assert)";
			case SIGBUS:  return "SIGBUS (Bus Error)";
			case SIGFPE:  return "SIGFPE (Arithmetic Exception)";
			case SIGILL:  return "SIGILL (Illegal Instruction)";
			case SIGTRAP: return "SIGTRAP (Trap / Breakpoint)";
			default:      return "Native Signal";
		}
	}

	static void ensureCrashDir(const char* dir) {
		if (!dir || !dir[0]) return;
		char tmp[512];
		strncpy(tmp, dir, sizeof(tmp) - 1);
		tmp[sizeof(tmp) - 1] = 0;
		size_t len = strlen(tmp);
		for (size_t i = 1; i < len; ++i) {
			if (tmp[i] == \'/\') {
				tmp[i] = 0;
				mkdir(tmp, 0777);
				tmp[i] = \'/\';
			}
		}
		mkdir(tmp, 0777);
	}

	static void writeFileRaw(const char* path, const char* data, size_t len) {
		if (!path || !path[0] || !data) return;
		int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0666);
		if (fd >= 0) {
			size_t written = 0;
			while (written < len) {
				ssize_t n = write(fd, data + written, len - written);
				if (n <= 0) break;
				written += (size_t)n;
			}
			fsync(fd);
			close(fd);
		}
	}

	static void writeCrashToDir(const char* dir, const char* fileName, const char* report, size_t reportLen, char* outFullPath, size_t outCap) {
		if (!dir || !dir[0]) return;
		ensureCrashDir(dir);
		size_t dirLen = strlen(dir);
		if (dirLen > 0 && dir[dirLen - 1] == \'/\') {
			snprintf(outFullPath, outCap, "%s%s", dir, fileName);
			snprintf(sPendingPath, sizeof(sPendingPath), "%s.pending_crash.txt", dir);
		} else {
			snprintf(outFullPath, outCap, "%s/%s", dir, fileName);
			snprintf(sPendingPath, sizeof(sPendingPath), "%s/.pending_crash.txt", dir);
		}
		writeFileRaw(outFullPath, report, reportLen);
		writeFileRaw(sPendingPath, report, reportLen);
	}

	static void sanitizeAscii(char* buf, size_t maxLen) {
		for (size_t i = 0; i < maxLen && buf[i] != 0; ++i) {
			unsigned char c = (unsigned char)buf[i];
			if (c != \'\\n\' && c != \'\\r\' && c != \'\\t\' && (c < 0x20 || c > 0x7E)) {
				buf[i] = \'?\';
			}
		}
	}

	static void appendStr(char* dst, int cap, int* ioPos, const char* s) {
		if (!s) return;
		while (*s && *ioPos < cap - 1) dst[(*ioPos)++] = *s++;
		dst[*ioPos] = 0;
	}

	static void appendHex(char* dst, int cap, int* ioPos, unsigned long long v) {
		static const char* H = "0123456789abcdef";
		char tmp[20];
		int n = 0;
		if (v == 0) tmp[n++] = \'0\';
		while (v > 0 && n < 20) { tmp[n++] = H[v & 0xF]; v >>= 4; }
		appendStr(dst, cap, ioPos, "0x");
		while (n > 0 && *ioPos < cap - 1) dst[(*ioPos)++] = tmp[--n];
		dst[*ioPos] = 0;
	}

	static void appendDec(char* dst, int cap, int* ioPos, long long v) {
		char tmp[24];
		int n = 0;
		if (v < 0) {
			if (*ioPos < cap - 1) dst[(*ioPos)++] = \'-\';
			v = -v;
		}
		if (v == 0) tmp[n++] = \'0\';
		while (v > 0 && n < 24) { tmp[n++] = (char)(\'0\' + (v % 10)); v /= 10; }
		while (n > 0 && *ioPos < cap - 1) dst[(*ioPos)++] = tmp[--n];
		dst[*ioPos] = 0;
	}

	static void dispatchNativeCrash(const char* reason, int sig, siginfo_t* info) {
		if (sCleanExit != 0) {
			_exit(0);
		}
		if (sCrashHandled.exchange(1) != 0) {
			_exit(1);
		}

		// Async-signal-safe early breadcrumb BEFORE gmtime_r / snprintf / _Unwind_Backtrace / dladdr,
		// so even a secondary SIGSEGV while unwinding leaves signal, fault address, pid, and tid.
		char earlyBuf[384];
		int ePos = 0;
		earlyBuf[0] = 0;
		appendStr(earlyBuf, (int)sizeof(earlyBuf), &ePos, "Native Crash Detected!\\nSignal: ");
		appendStr(earlyBuf, (int)sizeof(earlyBuf), &ePos, reason ? reason : signalLabel(sig));
		appendStr(earlyBuf, (int)sizeof(earlyBuf), &ePos, " (");
		appendDec(earlyBuf, (int)sizeof(earlyBuf), &ePos, sig);
		appendStr(earlyBuf, (int)sizeof(earlyBuf), &ePos, ")\\npid=");
		appendDec(earlyBuf, (int)sizeof(earlyBuf), &ePos, (long long)getpid());
		appendStr(earlyBuf, (int)sizeof(earlyBuf), &ePos, " tid=");
		appendDec(earlyBuf, (int)sizeof(earlyBuf), &ePos, (long long)gettid());
		if (info != nullptr) {
			appendStr(earlyBuf, (int)sizeof(earlyBuf), &ePos, " addr=");
			appendHex(earlyBuf, (int)sizeof(earlyBuf), &ePos, (unsigned long long)(uintptr_t)info->si_addr);
			appendStr(earlyBuf, (int)sizeof(earlyBuf), &ePos, " code=");
			appendDec(earlyBuf, (int)sizeof(earlyBuf), &ePos, (long long)info->si_code);
		}
		appendStr(earlyBuf, (int)sizeof(earlyBuf), &ePos, "\\n");
		__android_log_write(ANDROID_LOG_ERROR, "UlisegasCrash", earlyBuf);
		if (sInternalCrashDir[0] != 0) {
			int ip = 0;
			sPendingPath[0] = 0;
			appendStr(sPendingPath, (int)sizeof(sPendingPath), &ip, sInternalCrashDir);
			if (ip > 0 && sPendingPath[ip - 1] != \'/\') appendStr(sPendingPath, (int)sizeof(sPendingPath), &ip, "/");
			appendStr(sPendingPath, (int)sizeof(sPendingPath), &ip, ".pending_crash.txt");
			writeFileRaw(sPendingPath, earlyBuf, (size_t)ePos);
		}
		if (sCrashDir[0] != 0) {
			int ep = 0;
			sPendingPath[0] = 0;
			appendStr(sPendingPath, (int)sizeof(sPendingPath), &ep, sCrashDir);
			if (ep > 0 && sPendingPath[ep - 1] != \'/\') appendStr(sPendingPath, (int)sizeof(sPendingPath), &ep, "/");
			appendStr(sPendingPath, (int)sizeof(sPendingPath), &ep, ".pending_crash.txt");
			writeFileRaw(sPendingPath, earlyBuf, (size_t)ePos);
		}

		time_t now = time(nullptr);
		struct tm tmUtc;
		memset(&tmUtc, 0, sizeof(tmUtc));
		gmtime_r(&now, &tmUtc);

		char fileName[128];
		snprintf(fileName, sizeof(fileName),
			"UlisegasEngine_native_%04d-%02d-%02d_%02d\'%02d\'%02d.txt",
			tmUtc.tm_year + 1900, tmUtc.tm_mon + 1, tmUtc.tm_mday,
			tmUtc.tm_hour, tmUtc.tm_min, tmUtc.tm_sec);

		size_t dirLen = strlen(sCrashDir);
		if (dirLen > 0 && sCrashDir[dirLen - 1] == \'/\') {
			snprintf(sDumpPath, sizeof(sDumpPath), "%s%s", sCrashDir, fileName);
		} else {
			snprintf(sDumpPath, sizeof(sDumpPath), "%s/%s", sCrashDir, fileName);
		}

		int pos = 0;
		int cap = (int)sizeof(sReportBuf) - 1;
		pos += snprintf(sReportBuf + pos, cap - pos,
			"Native Crash Detected!\\nSignal: %s (%d)\\n",
			reason ? reason : signalLabel(sig), sig);

		if (info != nullptr && pos < cap) {
			pos += snprintf(sReportBuf + pos, cap - pos,
				"Fault Addr: %p  Code: %d\\n", info->si_addr, info->si_code);
			if (sig == SIGSEGV && info->si_code == SEGV_ACCERR) {
				pos += snprintf(sReportBuf + pos, cap - pos,
					"Hint: Stack overflow / guarded memory write (SEGV_ACCERR)\\n");
			}
		}

		if (pos < cap) {
			pos += snprintf(sReportBuf + pos, cap - pos, "\\nNative Backtrace:\\n");
		}

		uintptr_t frames[28];
		UlBacktraceState state = { frames, frames + 28, 1 };
		_Unwind_Backtrace(ulUnwindCb, &state);
		int count = (int)(state.current - frames);
		for (int i = 0; i < count && pos < cap - 128; ++i) {
			Dl_info dli;
			memset(&dli, 0, sizeof(dli));
			if (dladdr((void*)frames[i], &dli) && dli.dli_fname) {
				const char* baseName = strrchr(dli.dli_fname, \'/\');
				baseName = baseName ? (baseName + 1) : dli.dli_fname;
				uintptr_t rel = frames[i] - (uintptr_t)dli.dli_fbase;
				if (dli.dli_sname) {
					pos += snprintf(sReportBuf + pos, cap - pos,
						"  #%02d %s + 0x%llx (%s)\\n",
						i, baseName, (unsigned long long)rel, dli.dli_sname);
				} else {
					pos += snprintf(sReportBuf + pos, cap - pos,
						"  #%02d %s + 0x%llx\\n",
						i, baseName, (unsigned long long)rel);
				}
			} else {
				pos += snprintf(sReportBuf + pos, cap - pos,
					"  #%02d pc 0x%llx\\n", i, (unsigned long long)frames[i]);
			}
		}

		if (pos < cap - 64) {
			pos += snprintf(sReportBuf + pos, cap - pos,
				"\\n> Crash Handler: Native Guard (Android UI)\\n");
		}
		sReportBuf[cap] = 0;
		sanitizeAscii(sReportBuf, sizeof(sReportBuf));

		__android_log_write(ANDROID_LOG_ERROR, "UlisegasCrash", sReportBuf);

		size_t reportLen = strlen(sReportBuf);
		char internalDumpPath[640];
		internalDumpPath[0] = 0;
		if (sInternalCrashDir[0] != 0) {
			writeCrashToDir(sInternalCrashDir, fileName, sReportBuf, reportLen, internalDumpPath, sizeof(internalDumpPath));
		}
		writeCrashToDir(sCrashDir, fileName, sReportBuf, reportLen, sDumpPath, sizeof(sDumpPath));
		if (access(sDumpPath, F_OK) != 0 && internalDumpPath[0] != 0) {
			strncpy(sDumpPath, internalDumpPath, sizeof(sDumpPath) - 1);
			sDumpPath[sizeof(sDumpPath) - 1] = 0;
		}

		if (sCrashJvm != nullptr && sMainActivityCls != nullptr && sLaunchMethod != nullptr) {
			JNIEnv* jenv = nullptr;
			bool attachedHere = false;
			jint res = sCrashJvm->GetEnv((void**)&jenv, JNI_VERSION_1_6);
			if (res == JNI_EDETACHED) {
				if (sCrashJvm->AttachCurrentThread(&jenv, nullptr) == JNI_OK) {
					attachedHere = true;
				}
			}
			if (jenv != nullptr) {
				jstring jTitle = jenv->NewStringUTF("Uli Engine - Native Crash");
				jstring jErr   = jenv->NewStringUTF(sReportBuf);
				jstring jPath  = jenv->NewStringUTF(sDumpPath);
				if (jTitle && jErr && jPath && !jenv->ExceptionCheck()) {
					jenv->CallStaticVoidMethod(sMainActivityCls, sLaunchMethod, jTitle, jErr, jPath);
				}
				if (jenv->ExceptionCheck()) jenv->ExceptionClear();
				if (jTitle) jenv->DeleteLocalRef(jTitle);
				if (jErr)   jenv->DeleteLocalRef(jErr);
				if (jPath)  jenv->DeleteLocalRef(jPath);
				if (attachedHere) sCrashJvm->DetachCurrentThread();
			}
			usleep(400000);
		}

		_exit(1);
	}

	static void onNativeSignal(int sig, siginfo_t* info, void*) {
		dispatchNativeCrash(signalLabel(sig), sig, info);
	}

	static void onCppTerminate() {
		if (sCleanExit != 0) {
			_exit(0);
		}
		dispatchNativeCrash("C++ Unhandled Exception (std::terminate)", SIGABRT, nullptr);
	}

	static void disarmCrashSignalsForExit() {
		sCleanExit = 1;
		signal(SIGSEGV, SIG_DFL);
		signal(SIGABRT, SIG_DFL);
		signal(SIGBUS,  SIG_DFL);
		signal(SIGFPE,  SIG_DFL);
		signal(SIGILL,  SIG_DFL);
		signal(SIGTRAP, SIG_DFL);
		std::set_terminate([]() { _exit(0); });
	}

	static void armSignalsOnCurrentThread() {
		static bool sAltStackSet = false;
		if (!sAltStackSet) {
			sAltStackSet = true;
			stack_t ss;
			memset(&ss, 0, sizeof(ss));
			ss.ss_sp = sAltStack;
			ss.ss_size = sizeof(sAltStack);
			ss.ss_flags = 0;
			sigaltstack(&ss, nullptr);
		}

		if (sSignalsArmed) return;
		sSignalsArmed = true;

		struct sigaction sa;
		memset(&sa, 0, sizeof(sa));
		sigemptyset(&sa.sa_mask);
		sa.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESETHAND;
		sa.sa_sigaction = onNativeSignal;

		sigaction(SIGSEGV, &sa, nullptr);
		sigaction(SIGABRT, &sa, nullptr);
		sigaction(SIGBUS,  &sa, nullptr);
		sigaction(SIGFPE,  &sa, nullptr);
		sigaction(SIGILL,  &sa, nullptr);
		sigaction(SIGTRAP, &sa, nullptr);
		std::set_terminate(onCppTerminate);
	}
}

extern "C" JNIEXPORT void JNICALL
Java_com_ulisegas_ulisegasengine_MainActivity_nativeCrashInit(JNIEnv* env, jclass clazz, jstring jCrashDir, jstring jInternalDir) {
	if (env != nullptr) {
		env->GetJavaVM(&sCrashJvm);
		if (clazz != nullptr) {
			if (sMainActivityCls != nullptr) {
				env->DeleteGlobalRef(sMainActivityCls);
				sMainActivityCls = nullptr;
			}
			sMainActivityCls = (jclass)env->NewGlobalRef(clazz);
			if (sMainActivityCls != nullptr) {
				sLaunchMethod = env->GetStaticMethodID(
					sMainActivityCls,
					"launchCrashHandler",
					"(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V"
				);
				if (env->ExceptionCheck()) env->ExceptionClear();
			}
		}
		if (jCrashDir != nullptr) {
			const char* utf = env->GetStringUTFChars(jCrashDir, nullptr);
			if (utf != nullptr) {
				if (utf[0] != 0) {
					strncpy(sCrashDir, utf, sizeof(sCrashDir) - 1);
					sCrashDir[sizeof(sCrashDir) - 1] = 0;
				}
				env->ReleaseStringUTFChars(jCrashDir, utf);
			}
		}
		if (jInternalDir != nullptr) {
			const char* utfInt = env->GetStringUTFChars(jInternalDir, nullptr);
			if (utfInt != nullptr) {
				if (utfInt[0] != 0) {
					strncpy(sInternalCrashDir, utfInt, sizeof(sInternalCrashDir) - 1);
					sInternalCrashDir[sizeof(sInternalCrashDir) - 1] = 0;
				}
				env->ReleaseStringUTFChars(jInternalDir, utfInt);
			}
		}
	}
	armSignalsOnCurrentThread();
	__android_log_print(ANDROID_LOG_INFO, "UlisegasCrash", "Native Crash Handler armed -> ext=%s int=%s", sCrashDir, sInternalCrashDir);
}
')
#end
class AndroidCrashHandler
{
	public static function install(crashDir:String)
	{
		#if (cpp && android)
		try
		{
			// prevent linker --gc-sections from stripping the exported JNI native entry point
			untyped __cpp__('volatile void* keepSym = (void*)&::Java_com_ulisegas_ulisegasengine_MainActivity_nativeCrashInit; (void)keepSym;');
			var initFn = lime.system.JNI.createStaticMethod(
				'com/ulisegas/ulisegasengine/MainActivity',
				'initNativeCrash',
				'(Ljava/lang/String;)V'
			);
			initFn(crashDir);
		}
		catch (e:Dynamic)
		{
			trace('AndroidCrashHandler install failed: $e');
		}
		#end
	}

	public static function markCleanExit():Void
	{
		#if (cpp && android)
		untyped __cpp__('disarmCrashSignalsForExit();');
		#end
	}

	public static function hardExitZero():Void
	{
		#if (cpp && android)
		untyped __cpp__('disarmCrashSignalsForExit(); _exit(0);');
		#end
	}
}
