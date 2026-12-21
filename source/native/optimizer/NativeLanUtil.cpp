#include <cstring>
#include <cstdio>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <shellapi.h>
#include <cstdlib>
#include <cctype>
#include <string>

static bool containsInsensitive(const std::string& haystack, const char* needle)
{
	if (!needle || !*needle) return false;
	std::string h = haystack;
	for (size_t i = 0; i < h.size(); ++i)
		h[i] = static_cast<char>(std::tolower(static_cast<unsigned char>(h[i])));
	std::string n(needle);
	for (size_t i = 0; i < n.size(); ++i)
		n[i] = static_cast<char>(std::tolower(static_cast<unsigned char>(n[i])));
	return h.find(n) != std::string::npos;
}

static std::string wideToAscii(const wchar_t* ws)
{
	if (!ws) return std::string();
	std::string out;
	while (*ws)
	{
		wchar_t c = *ws++;
		if (c == L'|' || c == L'\r' || c == L'\n') out.push_back(' ');
		else if (c >= 32 && c < 127) out.push_back(static_cast<char>(c));
		else out.push_back('?');
	}
	return out;
}

extern "C" int ulisegas_get_lan_interfaces(char* outBuf, int outCap)
{
	if (!outBuf || outCap <= 1) return 0;
	outBuf[0] = '\0';

	ULONG bufLen = 16384;
	IP_ADAPTER_ADDRESSES* addrs = nullptr;
	ULONG ret = ERROR_BUFFER_OVERFLOW;

	for (int attempt = 0; attempt < 3; ++attempt)
	{
		addrs = static_cast<IP_ADAPTER_ADDRESSES*>(std::malloc(bufLen));
		if (!addrs) return 0;
		ret = GetAdaptersAddresses(
			AF_INET,
			GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
			nullptr,
			addrs,
			&bufLen
		);
		if (ret == ERROR_BUFFER_OVERFLOW)
		{
			std::free(addrs);
			addrs = nullptr;
			continue;
		}
		break;
	}

	if (ret != NO_ERROR || !addrs)
	{
		if (addrs) std::free(addrs);
		return 0;
	}

	int written = 0;
	for (IP_ADAPTER_ADDRESSES* a = addrs; a != nullptr; a = a->Next)
	{
		if (a->OperStatus != IfOperStatusUp) continue;
		if (a->IfType == IF_TYPE_SOFTWARE_LOOPBACK) continue;

		std::string desc = wideToAscii(a->Description);
		std::string fname = wideToAscii(a->FriendlyName);
		std::string combined = fname + " " + desc;

		bool isVirtual =
			containsInsensitive(combined, "vethernet")
			|| containsInsensitive(combined, "wsl")
			|| containsInsensitive(combined, "hyper-v")
			|| containsInsensitive(combined, "virtualbox")
			|| containsInsensitive(combined, "vmware")
			|| containsInsensitive(combined, "zerotier")
			|| containsInsensitive(combined, "tailscale")
			|| containsInsensitive(combined, "radmin")
			|| containsInsensitive(combined, "hamachi")
			|| containsInsensitive(combined, "wireguard")
			|| containsInsensitive(combined, "wintun")
			|| containsInsensitive(combined, "tap-windows")
			|| containsInsensitive(combined, "bluetooth")
			|| containsInsensitive(combined, "loopback");

		bool isHotspot =
			containsInsensitive(combined, "local area connection*")
			|| containsInsensitive(combined, "wi-fi direct virtual")
			|| containsInsensitive(combined, "hosted network")
			|| containsInsensitive(combined, "mobile hotspot");

		int priority = 40;
		if (isHotspot) priority = 100;
		else if (isVirtual) priority = 10;
		else if (a->IfType == IF_TYPE_IEEE80211 || containsInsensitive(combined, "wi-fi") || containsInsensitive(combined, "wifi") || containsInsensitive(combined, "wireless"))
			priority = 85;
		else if (a->IfType == IF_TYPE_ETHERNET_CSMACD)
			priority = 65;

		for (IP_ADAPTER_UNICAST_ADDRESS* u = a->FirstUnicastAddress; u != nullptr; u = u->Next)
		{
			if (!u->Address.lpSockaddr || u->Address.lpSockaddr->sa_family != AF_INET) continue;
			const sockaddr_in* sin = reinterpret_cast<const sockaddr_in*>(u->Address.lpSockaddr);
			unsigned int ipHost = ntohl(sin->sin_addr.s_addr);
			unsigned int o1 = (ipHost >> 24) & 0xFFu;
			unsigned int o2 = (ipHost >> 16) & 0xFFu;
			unsigned int o3 = (ipHost >> 8) & 0xFFu;
			unsigned int o4 = ipHost & 0xFFu;

			// Skip loopback (127.x.x.x), zero (0.x.x.x), and APIPA link-local (169.254.x.x)
			if (o1 == 127u || o1 == 0u || (o1 == 169u && o2 == 254u)) continue;

			unsigned int prefix = static_cast<unsigned int>(u->OnLinkPrefixLength);
			if (prefix > 32u) prefix = 24u;
			unsigned int mask = (prefix == 0u) ? 0u : (0xFFFFFFFFu << (32u - prefix));
			unsigned int bcastHost = ipHost | (~mask);
			unsigned int b1 = (bcastHost >> 24) & 0xFFu;
			unsigned int b2 = (bcastHost >> 16) & 0xFFu;
			unsigned int b3 = (bcastHost >> 8) & 0xFFu;
			unsigned int b4 = bcastHost & 0xFFu;

			// Boost standard Windows Mobile Hotspot subnet (192.168.137.1)
			int effPrio = priority;
			if (o1 == 192u && o2 == 168u && o3 == 137u && o4 == 1u) effPrio = 105;
			else if (o1 == 192u && o2 == 168u && effPrio >= 60) effPrio += 5;

			char line[320];
			int n = std::snprintf(
				line, sizeof(line),
				"%u.%u.%u.%u|%u.%u.%u.%u|%d|%s\n",
				o1, o2, o3, o4,
				b1, b2, b3, b4,
				effPrio,
				fname.empty() ? desc.c_str() : fname.c_str()
			);
			if (n > 0 && written + n < outCap)
			{
				std::memcpy(outBuf + written, line, static_cast<size_t>(n));
				written += n;
				outBuf[written] = '\0';
			}
		}
	}

	std::free(addrs);
	return written;
}

extern "C" int ulisegas_get_lan_arp_neighbors(char* outBuf, int outCap)
{
	if (!outBuf || outCap <= 1) return 0;
	outBuf[0] = '\0';

	ULONG bufLen = 16384;
	MIB_IPNETTABLE* table = nullptr;
	ULONG ret = ERROR_INSUFFICIENT_BUFFER;

	for (int attempt = 0; attempt < 3; ++attempt)
	{
		table = static_cast<MIB_IPNETTABLE*>(std::malloc(bufLen));
		if (!table) return 0;
		ret = GetIpNetTable(table, &bufLen, FALSE);
		if (ret == ERROR_INSUFFICIENT_BUFFER)
		{
			std::free(table);
			table = nullptr;
			continue;
		}
		break;
	}

	if (ret != NO_ERROR || !table)
	{
		if (table) std::free(table);
		return 0;
	}

	int written = 0;
	for (DWORD i = 0; i < table->dwNumEntries; ++i)
	{
		const MIB_IPNETROW& row = table->table[i];
		if (row.dwType != MIB_IPNET_TYPE_DYNAMIC && row.dwType != MIB_IPNET_TYPE_STATIC) continue;
		if (row.dwPhysAddrLen == 0) continue;

		unsigned int ipHost = ntohl(row.dwAddr);
		unsigned int o1 = (ipHost >> 24) & 0xFFu;
		unsigned int o2 = (ipHost >> 16) & 0xFFu;
		unsigned int o3 = (ipHost >> 8) & 0xFFu;
		unsigned int o4 = ipHost & 0xFFu;

		// Skip loopback, unspecified, multicast (224..255), APIPA, and .0/.255 network/broadcast addresses
		if (o1 == 0u || o1 == 127u || o1 >= 224u) continue;
		if (o1 == 169u && o2 == 254u) continue;
		if (o4 == 0u || o4 == 255u) continue;

		char line[32];
		int n = std::snprintf(line, sizeof(line), "%u.%u.%u.%u\n", o1, o2, o3, o4);
		if (n > 0 && written + n < outCap)
		{
			std::memcpy(outBuf + written, line, static_cast<size_t>(n));
			written += n;
			outBuf[written] = '\0';
		}
	}

	std::free(table);
	return written;
}

extern "C" int ulisegas_win_lan_firewall_ok()
{
	// Non-admin read-only check: netsh returns exit code 0 iff the rule exists (language-independent).
	wchar_t cmdLine[] = L"netsh.exe advfirewall firewall show rule name=\"Ulisegas Engine LAN\"";
	STARTUPINFOW si;
	PROCESS_INFORMATION pi;
	std::memset(&si, 0, sizeof(si));
	std::memset(&pi, 0, sizeof(pi));
	si.cb = sizeof(si);
	si.dwFlags = STARTF_USESHOWWINDOW;
	si.wShowWindow = SW_HIDE;

	if (!CreateProcessW(nullptr, cmdLine, nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi))
		return 0;

	DWORD waitRes = WaitForSingleObject(pi.hProcess, 4000);
	DWORD exitCode = 1;
	if (waitRes == WAIT_OBJECT_0)
		GetExitCodeProcess(pi.hProcess, &exitCode);
	else
		TerminateProcess(pi.hProcess, 1);

	CloseHandle(pi.hProcess);
	CloseHandle(pi.hThread);
	return (exitCode == 0) ? 1 : 0;
}

extern "C" int ulisegas_win_allow_lan_firewall()
{
	wchar_t exePath[MAX_PATH * 2];
	DWORD pathLen = GetModuleFileNameW(nullptr, exePath, static_cast<DWORD>(sizeof(exePath) / sizeof(exePath[0])));
	if (pathLen == 0 || pathLen >= sizeof(exePath) / sizeof(exePath[0]))
		return 0;

	std::wstring exeW(exePath, pathLen);
	std::wstring args =
		L"/c netsh advfirewall firewall delete rule name=\"Ulisegas Engine LAN\" >nul 2>&1 & "
		L"netsh advfirewall firewall add rule name=\"Ulisegas Engine LAN\" dir=in action=allow program=\"" + exeW + L"\" enable=yes profile=any >nul 2>&1 & "
		L"netsh advfirewall firewall delete rule name=\"Ulisegas Engine LAN Ports\" >nul 2>&1 & "
		L"netsh advfirewall firewall add rule name=\"Ulisegas Engine LAN Ports\" dir=in action=allow protocol=TCP localport=2567-2575 enable=yes profile=any >nul 2>&1 & "
		L"netsh advfirewall firewall delete rule name=\"Ulisegas Engine LAN Discovery\" >nul 2>&1 & "
		L"netsh advfirewall firewall add rule name=\"Ulisegas Engine LAN Discovery\" dir=in action=allow protocol=UDP localport=2568 enable=yes profile=any >nul 2>&1";

	SHELLEXECUTEINFOW sei;
	std::memset(&sei, 0, sizeof(sei));
	sei.cbSize = sizeof(sei);
	sei.fMask = SEE_MASK_NOCLOSEPROCESS;
	sei.lpVerb = L"runas";
	sei.lpFile = L"cmd.exe";
	sei.lpParameters = args.c_str();
	sei.nShow = SW_HIDE;

	if (!ShellExecuteExW(&sei))
		return 0;

	if (sei.hProcess)
	{
		WaitForSingleObject(sei.hProcess, 20000);
		CloseHandle(sei.hProcess);
	}
	return ulisegas_win_lan_firewall_ok();
}
#else
extern "C" int ulisegas_win_lan_firewall_ok()
{
	return 1;
}

extern "C" int ulisegas_win_allow_lan_firewall()
{
	return 1;
}
extern "C" int ulisegas_get_lan_interfaces(char* outBuf, int outCap)
{
	if (outBuf && outCap > 0) outBuf[0] = '\0';
	return 0;
}

extern "C" int ulisegas_get_lan_arp_neighbors(char* outBuf, int outCap)
{
	if (!outBuf || outCap <= 1) return 0;
	outBuf[0] = '\0';

	FILE* fp = std::fopen("/proc/net/arp", "r");
	if (!fp) return 0;

	char lineBuf[256];
	int written = 0;
	bool firstLine = true;
	while (std::fgets(lineBuf, sizeof(lineBuf), fp))
	{
		if (firstLine) { firstLine = false; continue; }
		char ipStr[64] = {0};
		char hwType[32] = {0};
		char flags[32] = {0};
		char mac[64] = {0};
		if (std::sscanf(lineBuf, "%63s %31s %31s %63s", ipStr, hwType, flags, mac) < 4) continue;
		if (std::strcmp(mac, "00:00:00:00:00:00") == 0) continue;

		unsigned int o1 = 0, o2 = 0, o3 = 0, o4 = 0;
		if (std::sscanf(ipStr, "%u.%u.%u.%u", &o1, &o2, &o3, &o4) != 4) continue;
		if (o1 == 0u || o1 == 127u || o1 >= 224u) continue;
		if (o1 == 169u && o2 == 254u) continue;
		if (o4 == 0u || o4 == 255u) continue;

		char outLine[32];
		int n = std::snprintf(outLine, sizeof(outLine), "%u.%u.%u.%u\n", o1, o2, o3, o4);
		if (n > 0 && written + n < outCap)
		{
			std::memcpy(outBuf + written, outLine, static_cast<size_t>(n));
			written += n;
			outBuf[written] = '\0';
		}
	}
	std::fclose(fp);
	return written;
}
#endif
