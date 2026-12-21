package backend;

#if cpp
@:cppFileCode('
#include <exception>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

static char g_uliCrashPath[1024] = {0};
static char g_uliCrashExe[1024] = {0};
static char g_uliBreadcrumb[512] = "Startup";

#if defined(_WIN32)
#include <windows.h>

static void uliWriteNativeCrashWin(const char* title, unsigned long code, void* addr) {
	if (g_uliCrashPath[0] == 0) return;
	FILE* f = fopen(g_uliCrashPath, "wb");
	if (f) {
		HMODULE baseMod = GetModuleHandleA(NULL);
		uintptr_t baseAddr = (uintptr_t)baseMod;
		uintptr_t faultAddr = (uintptr_t)addr;
		uintptr_t rva = (faultAddr >= baseAddr) ? (faultAddr - baseAddr) : 0;
		fprintf(f, "Native Crash Guard (Windows x64)\\n\\n");
		fprintf(f, "Fatal Native Error: %s\\n", title ? title : "Unhandled Native Exception");
		fprintf(f, "Context: %s\\n", g_uliBreadcrumb[0] ? g_uliBreadcrumb : "Unknown");
		fprintf(f, "Exception Code: 0x%08lX\\n", code);
		fprintf(f, "Fault Address: 0x%p (RVA: +0x%llX)\\n", addr, (unsigned long long)rva);
		void* frames[64];
		USHORT nFrames = CaptureStackBackTrace(0, 64, frames, NULL);
		if (nFrames > 0) {
			fprintf(f, "Stack RVAs:");
			for (USHORT i = 0; i < nFrames; i++) {
				uintptr_t fa = (uintptr_t)frames[i];
				if (fa >= baseAddr && fa - baseAddr < 0x10000000ULL)
					fprintf(f, " +0x%llX", (unsigned long long)(fa - baseAddr));
			}
			fprintf(f, "\\n");
		}
		fprintf(f, "\\nThis crash happened inside native C++/OpenGL/audio code and was caught by Uli Engine Crash Guard.\\n");
		fclose(f);
	}
}

static LONG WINAPI uliWinSehFilter(EXCEPTION_POINTERS* ep) {
	unsigned long code = (ep && ep->ExceptionRecord) ? ep->ExceptionRecord->ExceptionCode : 0;
	void* addr = (ep && ep->ExceptionRecord) ? ep->ExceptionRecord->ExceptionAddress : NULL;
	const char* name = "Unhandled Native Exception";
	switch (code) {
		case EXCEPTION_ACCESS_VIOLATION: name = "Access Violation (Memory Read/Write Fault)"; break;
		case EXCEPTION_INT_DIVIDE_BY_ZERO: name = "Integer Divide By Zero"; break;
		case EXCEPTION_STACK_OVERFLOW: name = "Stack Overflow"; break;
		case EXCEPTION_ILLEGAL_INSTRUCTION: name = "Illegal CPU Instruction"; break;
		case EXCEPTION_ARRAY_BOUNDS_EXCEEDED: name = "Array Bounds Exceeded"; break;
		default: break;
	}
	uliWriteNativeCrashWin(name, code, addr);
	return EXCEPTION_EXECUTE_HANDLER;
}

static void uliWinTerminate() {
	uliWriteNativeCrashWin("C++ std::terminate() called", 0xE06D7363UL, NULL);
	_exit(1);
}

#elif defined(__ANDROID__) || defined(__linux__)
#include <signal.h>
#include <ucontext.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdint.h>
#include <unwind.h>
#include <dlfcn.h>

static char g_uliAltStack[65536];

static void uliWriteStrFd(int fd, const char* s) {
	if (fd < 0 || !s) return;
	size_t n = 0;
	while (s[n] != 0) n++;
	if (n > 0) {
		ssize_t ignored = write(fd, s, n);
		(void)ignored;
	}
}

static void uliWriteHexFd(int fd, uintptr_t v) {
	static const char hex[] = "0123456789abcdef";
	char buf[20];
	int pos = 0;
	buf[pos++] = 48;
	buf[pos++] = 120;
	int started = 0;
	for (int shift = (int)(sizeof(uintptr_t) * 8) - 4; shift >= 0; shift -= 4) {
		unsigned int nib = (unsigned int)((v >> shift) & 0xF);
		if (nib != 0 || started || shift == 0) {
			started = 1;
			buf[pos++] = hex[nib];
		}
	}
	buf[pos] = 0;
	uliWriteStrFd(fd, buf);
}

static void uliWriteDecFd(int fd, long v) {
	char buf[32];
	int pos = 0;
	unsigned long uv;
	if (v < 0) {
		buf[pos++] = 45;
		uv = (unsigned long)(-(v + 1)) + 1UL;
	} else {
		uv = (unsigned long)v;
	}
	char tmp[24];
	int t = 0;
	do {
		tmp[t++] = (char)(48 + (uv % 10));
		uv /= 10;
	} while (uv > 0 && t < 23);
	while (t > 0) buf[pos++] = tmp[--t];
	buf[pos] = 0;
	uliWriteStrFd(fd, buf);
}

struct UliBtState {
	uintptr_t* addrs;
	int count;
	int maxCount;
};

static _Unwind_Reason_Code uliUnwindCb(struct _Unwind_Context* ctx, void* arg) {
	UliBtState* st = (UliBtState*)arg;
	if (!st || st->count >= st->maxCount) return _URC_END_OF_STACK;
	uintptr_t pc = _Unwind_GetIP(ctx);
	if (pc != 0) st->addrs[st->count++] = pc;
	return _URC_NO_REASON;
}

static void uliWriteBacktraceFd(int fd) {
	uintptr_t frames[28];
	UliBtState st;
	st.addrs = frames;
	st.count = 0;
	st.maxCount = 28;
	_Unwind_Backtrace(uliUnwindCb, &st);
	if (st.count <= 0) {
		uliWriteStrFd(fd, "  (no native frames captured)\\n");
		return;
	}
	for (int i = 0; i < st.count; i++) {
		uliWriteStrFd(fd, "  #");
		if (i < 10) uliWriteStrFd(fd, "0");
		uliWriteDecFd(fd, i);
		uliWriteStrFd(fd, " ");
		uliWriteHexFd(fd, frames[i]);
		Dl_info dli;
		if (dladdr((void*)frames[i], &dli)) {
			if (dli.dli_fname && dli.dli_fname[0] != 0) {
				const char* base = dli.dli_fname;
				for (const char* p = dli.dli_fname; *p; p++) {
					if (*p == 47) base = p + 1;
				}
				uliWriteStrFd(fd, " ");
				uliWriteStrFd(fd, base);
				if (dli.dli_fbase) {
					uintptr_t rel = frames[i] - (uintptr_t)dli.dli_fbase;
					uliWriteStrFd(fd, "+");
					uliWriteHexFd(fd, rel);
				}
			}
			if (dli.dli_sname && dli.dli_sname[0] != 0) {
				uliWriteStrFd(fd, " (");
				uliWriteStrFd(fd, dli.dli_sname);
				if (dli.dli_saddr) {
					uintptr_t srel = frames[i] - (uintptr_t)dli.dli_saddr;
					uliWriteStrFd(fd, "+");
					uliWriteHexFd(fd, srel);
				}
				uliWriteStrFd(fd, ")");
			}
		}
		uliWriteStrFd(fd, "\\n");
	}
}

static void uliWriteSymAddrFd(int fd, const char* prefix, uintptr_t addr) {
	uliWriteStrFd(fd, prefix);
	uliWriteHexFd(fd, addr);
	Dl_info dli;
	if (addr != 0 && dladdr((void*)addr, &dli)) {
		if (dli.dli_fname && dli.dli_fname[0] != 0) {
			const char* base = dli.dli_fname;
			for (const char* p = dli.dli_fname; *p; p++) {
				if (*p == 47) base = p + 1;
			}
			uliWriteStrFd(fd, " ");
			uliWriteStrFd(fd, base);
			if (dli.dli_fbase) {
				uintptr_t rel = addr - (uintptr_t)dli.dli_fbase;
				uliWriteStrFd(fd, "+");
				uliWriteHexFd(fd, rel);
			}
		}
		if (dli.dli_sname && dli.dli_sname[0] != 0) {
			uliWriteStrFd(fd, " (");
			uliWriteStrFd(fd, dli.dli_sname);
			if (dli.dli_saddr) {
				uintptr_t srel = addr - (uintptr_t)dli.dli_saddr;
				uliWriteStrFd(fd, "+");
				uliWriteHexFd(fd, srel);
			}
			uliWriteStrFd(fd, ")");
		}
	}
	uliWriteStrFd(fd, "\\n");
}

static void uliPosixSigHandler(int sig, siginfo_t* info, void* ctx) {
	const char* sigName = "Unknown Signal";
	switch (sig) {
		case SIGSEGV: sigName = "SIGSEGV (Segmentation Fault / Null Native Pointer)"; break;
		case SIGABRT: sigName = "SIGABRT (Native Abort / JNI, Assertion, or OOM)"; break;
		case SIGBUS:  sigName = "SIGBUS (Memory Bus Error)"; break;
		case SIGFPE:  sigName = "SIGFPE (Arithmetic / Division Error)"; break;
		case SIGILL:  sigName = "SIGILL (Illegal CPU Instruction)"; break;
		default: break;
	}
	if (g_uliCrashPath[0] != 0) {
		int fd = open(g_uliCrashPath, O_WRONLY | O_CREAT | O_TRUNC, 0644);
		if (fd >= 0) {
			uliWriteStrFd(fd, "Native Crash Guard (Android C++)\\n\\nFatal Signal: ");
			uliWriteStrFd(fd, sigName);
			uliWriteStrFd(fd, " (sig=");
			uliWriteDecFd(fd, sig);
			if (info) {
				uliWriteStrFd(fd, ", code=");
				uliWriteDecFd(fd, info->si_code);
				uliWriteStrFd(fd, ", addr=");
				uliWriteHexFd(fd, (uintptr_t)info->si_addr);
			}
			uliWriteStrFd(fd, ")\\nContext: ");
			uliWriteStrFd(fd, g_uliBreadcrumb[0] ? g_uliBreadcrumb : "Unknown");
			uliWriteStrFd(fd, "\\n\\n--- NATIVE BACKTRACE ---\\n");
			if (ctx) {
				ucontext_t* uc = (ucontext_t*)ctx;
				#if defined(__aarch64__)
				uliWriteSymAddrFd(fd, "  PC: ", (uintptr_t)uc->uc_mcontext.pc);
				uliWriteSymAddrFd(fd, "  LR: ", (uintptr_t)uc->uc_mcontext.regs[30]);
				#elif defined(__arm__)
				uliWriteSymAddrFd(fd, "  PC: ", (uintptr_t)uc->uc_mcontext.arm_pc);
				uliWriteSymAddrFd(fd, "  LR: ", (uintptr_t)uc->uc_mcontext.arm_lr);
				#endif
			}
			uliWriteBacktraceFd(fd);
			close(fd);
		}
	}
	// Restore default signal handler and re-raise so OS terminates cleanly
	signal(sig, SIG_DFL);
	raise(sig);
}

static void uliPosixTerminate() {
	if (g_uliCrashPath[0] != 0) {
		int fd = open(g_uliCrashPath, O_WRONLY | O_CREAT | O_TRUNC, 0644);
		if (fd >= 0) {
			uliWriteStrFd(fd, "Native Crash Guard (Android C++)\\n\\nFatal Error: C++ std::terminate() called\\nContext: ");
			uliWriteStrFd(fd, g_uliBreadcrumb[0] ? g_uliBreadcrumb : "Unknown");
			uliWriteStrFd(fd, "\\n\\n--- NATIVE BACKTRACE ---\\n");
			uliWriteBacktraceFd(fd);
			close(fd);
		}
	}
	_exit(1);
}
#endif
')
#end
class NativeCrashGuard
{
	public static function install(pendingCrashPath:String)
	{
		if (pendingCrashPath == null || pendingCrashPath.length == 0) return;
		#if cpp
		installNative(pendingCrashPath);
		#end
	}

	public static function setBreadcrumb(info:String)
	{
		if (info == null || info.length == 0) return;
		#if cpp
		setBreadcrumbNative(info);
		#end
	}

	#if cpp
	@:functionCode('
		if (info.c_str() != NULL) {
			strncpy(g_uliBreadcrumb, info.c_str(), sizeof(g_uliBreadcrumb) - 1);
			g_uliBreadcrumb[sizeof(g_uliBreadcrumb) - 1] = 0;
		}
	')
	static function setBreadcrumbNative(info:String) {}
	@:functionCode('
		if (pendingCrashPath.c_str() != NULL) {
			strncpy(g_uliCrashPath, pendingCrashPath.c_str(), sizeof(g_uliCrashPath) - 1);
			g_uliCrashPath[sizeof(g_uliCrashPath) - 1] = 0;
		}
		#if defined(_WIN32)
			SetUnhandledExceptionFilter(uliWinSehFilter);
			std::set_terminate(uliWinTerminate);
		#elif defined(__ANDROID__) || defined(__linux__)
			stack_t ss;
			ss.ss_sp = g_uliAltStack;
			ss.ss_size = sizeof(g_uliAltStack);
			ss.ss_flags = 0;
			sigaltstack(&ss, NULL);
			struct sigaction sa;
			memset(&sa, 0, sizeof(sa));
			sa.sa_sigaction = uliPosixSigHandler;
			sa.sa_flags = SA_SIGINFO | SA_RESETHAND | SA_ONSTACK;
			sigaction(SIGSEGV, &sa, NULL);
			sigaction(SIGABRT, &sa, NULL);
			sigaction(SIGBUS,  &sa, NULL);
			sigaction(SIGFPE,  &sa, NULL);
			sigaction(SIGILL,  &sa, NULL);
			std::set_terminate(uliPosixTerminate);
		#endif
	')
	static function installNative(pendingCrashPath:String) {}
	#end
}
