package backend;

#if (linux && cpp)
@:cppFileCode('
#include <dirent.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static bool uli_read_trimmed(const char* path, char* out, size_t cap)
{
	FILE* f = fopen(path, "r");
	if (!f) return false;
	size_t n = fread(out, 1, cap - 1, f);
	fclose(f);
	if (n == 0) return false;
	out[n] = \'\\0\';
	while (n > 0 && (out[n - 1] == \'\\n\' || out[n - 1] == \'\\r\' || out[n - 1] == \' \' || out[n - 1] == \'\\t\'))
		out[--n] = \'\\0\';
	return n > 0;
}

static bool uli_has_nonempty_env(const char* name)
{
	const char* v = getenv(name);
	return v != NULL && v[0] != \'\\0\';
}

static bool uli_has_nvidia_glx(void)
{
	static const char* kPaths[] = {
		"/usr/lib/x86_64-linux-gnu/libGLX_nvidia.so.0",
		"/usr/lib64/libGLX_nvidia.so.0",
		"/usr/lib/libGLX_nvidia.so.0",
		"/usr/share/glvnd/egl_vendor.d/10_nvidia.json",
		NULL
	};
	for (int i = 0; kPaths[i] != NULL; ++i)
	{
		if (access(kPaths[i], R_OK) == 0)
			return true;
	}
	return false;
}

static void uli_auto_select_linux_gpu(void) __attribute__((constructor(101)));
static void uli_auto_select_linux_gpu(void)
{
	if (uli_has_nonempty_env("ULI_DISABLE_AUTO_GPU")
		|| uli_has_nonempty_env("__GLX_VENDOR_LIBRARY_NAME")
		|| uli_has_nonempty_env("__NV_PRIME_RENDER_OFFLOAD")
		|| uli_has_nonempty_env("DRI_PRIME"))
	{
		return;
	}

	DIR* dir = opendir("/sys/class/drm");
	if (!dir) return;

	int gpuCount = 0;
	bool hasNonBootNvidia = false;
	bool hasNonBootAmd = false;

	struct dirent* ent;
	while ((ent = readdir(dir)) != NULL)
	{
		const char* name = ent->d_name;
		if (strncmp(name, "card", 4) != 0) continue;
		if (name[4] < \'0\' || name[4] > \'9\') continue;
		if (strchr(name, \'-\') != NULL) continue;

		char p[PATH_MAX];
		char vendor[64];
		snprintf(p, sizeof(p), "/sys/class/drm/%s/device/vendor", name);
		if (!uli_read_trimmed(p, vendor, sizeof(vendor))) continue;
		gpuCount++;

		char boot[16];
		snprintf(p, sizeof(p), "/sys/class/drm/%s/device/boot_vga", name);
		bool isBoot = false;
		if (uli_read_trimmed(p, boot, sizeof(boot)) && boot[0] == \'1\')
			isBoot = true;
		if (isBoot) continue;

		char driverLink[PATH_MAX];
		snprintf(p, sizeof(p), "/sys/class/drm/%s/device/driver", name);
		ssize_t ln = readlink(p, driverLink, sizeof(driverLink) - 1);
		const char* driver = "";
		if (ln > 0)
		{
			driverLink[ln] = \'\\0\';
			const char* slash = strrchr(driverLink, \'/\');
			driver = slash ? (slash + 1) : driverLink;
		}

		if (strcmp(driver, "nvidia") == 0)
			hasNonBootNvidia = true;
		else if (strcmp(driver, "amdgpu") == 0 || strcmp(vendor, "0x1002") == 0)
			hasNonBootAmd = true;
	}
	closedir(dir);

	if (gpuCount < 2) return;

	if (hasNonBootNvidia && uli_has_nvidia_glx())
	{
		setenv("__NV_PRIME_RENDER_OFFLOAD", "1", 0);
		setenv("__GLX_VENDOR_LIBRARY_NAME", "nvidia", 0);
		setenv("__VK_LAYER_NV_optimus", "NVIDIA_only", 0);
		const char msg[] = "[GPU] Auto-selected NVIDIA PRIME offload\\n";
		ssize_t _wr = write(STDERR_FILENO, msg, sizeof(msg) - 1);
		(void)_wr;
	}
	else if (hasNonBootAmd)
	{
		setenv("DRI_PRIME", "1", 0);
		const char msg[] = "[GPU] Auto-selected discrete AMD GPU (DRI_PRIME=1)\\n";
		ssize_t _wr = write(STDERR_FILENO, msg, sizeof(msg) - 1);
		(void)_wr;
	}
}
')
#end
@:keep class LinuxGpuAutoSelect
{
	#if (linux && cpp)
	static function __init__() {}
	#end
}
