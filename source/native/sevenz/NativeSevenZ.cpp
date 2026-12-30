#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <unordered_set>
#include <algorithm>
#include <mutex>
#include <cerrno>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <direct.h>
#include <sys/stat.h>
#else
#include <sys/stat.h>
#include <sys/types.h>
#endif

#include "7z.h"
#include "7zAlloc.h"
#include "7zCrc.h"
#include "7zTypes.h"

static constexpr size_t kInputBufSize = (size_t)1 << 18;
static std::once_flag g_crcOnce;
static const ISzAlloc g_alloc = { SzAlloc, SzFree };

static void ensureCrcReady()
{
	std::call_once(g_crcOnce, []() {
		CrcGenerateTable();
	});
}

static char* dupCStr(const std::string& s)
{
	char* out = static_cast<char*>(std::malloc(s.size() + 1));
	if (!out) return nullptr;
	if (!s.empty()) std::memcpy(out, s.data(), s.size());
	out[s.size()] = '\0';
	return out;
}

static std::string sresMessage(SRes res, const char* op)
{
	const char* detail = "unknown error";
	switch (res)
	{
		case SZ_ERROR_DATA: detail = "corrupt data"; break;
		case SZ_ERROR_MEM: detail = "out of memory"; break;
		case SZ_ERROR_CRC: detail = "CRC mismatch (corrupt archive)"; break;
		case SZ_ERROR_UNSUPPORTED: detail = "unsupported 7z compression method or encrypted header"; break;
		case SZ_ERROR_PARAM: detail = "invalid parameter"; break;
		case SZ_ERROR_INPUT_EOF: detail = "unexpected end of file"; break;
		case SZ_ERROR_OUTPUT_EOF: detail = "output buffer overflow"; break;
		case SZ_ERROR_READ: detail = "read error"; break;
		case SZ_ERROR_WRITE: detail = "write error"; break;
		case SZ_ERROR_NO_ARCHIVE: detail = "not a valid 7z archive"; break;
		case SZ_ERROR_ARCHIVE: detail = "invalid or corrupt 7z archive"; break;
		default: break;
	}
	return std::string(op) + ": " + detail + " (code " + std::to_string(res) + ")";
}

static void appendUtf8(std::string& out, uint32_t cp)
{
	if (cp <= 0x7F)
	{
		out.push_back(static_cast<char>(cp));
	}
	else if (cp <= 0x7FF)
	{
		out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
		out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
	}
	else if (cp <= 0xFFFF)
	{
		out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
		out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
		out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
	}
	else if (cp <= 0x10FFFF)
	{
		out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
		out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
		out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
		out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
	}
	else
	{
		out.push_back('?');
	}
}

static std::string utf16ToUtf8(const UInt16* src, size_t len)
{
	std::string out;
	if (!src || len == 0) return out;
	out.reserve(len);
	for (size_t i = 0; i < len; ++i)
	{
		uint32_t c = src[i];
		if (c == 0) break;
		if (c >= 0xD800 && c <= 0xDBFF && (i + 1) < len)
		{
			uint32_t lo = src[i + 1];
			if (lo >= 0xDC00 && lo <= 0xDFFF)
			{
				c = 0x10000 + (((c - 0xD800) << 10) | (lo - 0xDC00));
				++i;
			}
		}
		appendUtf8(out, c);
	}
	return out;
}

#ifdef _WIN32
static std::wstring utf8ToWide(const std::string& s)
{
	if (s.empty()) return std::wstring();
	int needed = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
	if (needed <= 0) return std::wstring();
	std::wstring w(needed, L'\0');
	MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &w[0], needed);
	return w;
}
#endif

static FILE* openUtf8File(const std::string& path, const char* mode)
{
#ifdef _WIN32
	std::wstring wp = utf8ToWide(path);
	std::wstring wm = utf8ToWide(mode ? mode : "rb");
	if (wp.empty()) return nullptr;
	return _wfopen(wp.c_str(), wm.c_str());
#else
	return std::fopen(path.c_str(), mode ? mode : "rb");
#endif
}

static bool mkdirSingleUtf8(const std::string& path)
{
	if (path.empty()) return true;
#ifdef _WIN32
	std::wstring wp = utf8ToWide(path);
	if (wp.empty()) return false;
	if (_wmkdir(wp.c_str()) == 0 || errno == EEXIST) return true;
	DWORD attr = GetFileAttributesW(wp.c_str());
	return attr != INVALID_FILE_ATTRIBUTES && (attr & FILE_ATTRIBUTE_DIRECTORY) != 0;
#else
	if (mkdir(path.c_str(), 0755) == 0 || errno == EEXIST) return true;
	struct stat st;
	return stat(path.c_str(), &st) == 0 && S_ISDIR(st.st_mode);
#endif
}

static bool ensureDirRecursive(const std::string& dirPath)
{
	if (dirPath.empty()) return false;
	std::string p = dirPath;
	for (char& ch : p)
		if (ch == '\\') ch = '/';
	while (p.size() > 1 && p.back() == '/')
		p.pop_back();
	if (p.empty()) return false;

	size_t i = 0;
	if (p.size() >= 2 && p[1] == ':')
		i = 2;
	if (i < p.size() && p[i] == '/')
		++i;

	for (; i <= p.size(); ++i)
	{
		if (i == p.size() || p[i] == '/')
		{
			std::string sub = p.substr(0, i);
			if (!sub.empty() && !(sub.size() == 2 && sub[1] == ':'))
			{
				if (!mkdirSingleUtf8(sub))
					return false;
			}
		}
	}
	return true;
}

static std::string jsonEscape(const std::string& s)
{
	std::string out;
	out.reserve(s.size() + 8);
	for (unsigned char c : s)
	{
		if (c == '\\') out += "\\\\";
		else if (c == '"') out += "\\\"";
		else if (c == '\n') out += "\\n";
		else if (c == '\r') out += "\\r";
		else if (c == '\t') out += "\\t";
		else if (c < 0x20)
		{
			char buf[8];
			std::snprintf(buf, sizeof(buf), "\\u%04x", c);
			out += buf;
		}
		else out.push_back(static_cast<char>(c));
	}
	return out;
}

static std::string toLowerAscii(const std::string& s)
{
	std::string out = s;
	for (char& c : out)
		if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
	return out;
}

static std::string normalizeRelPath(const std::string& raw, bool& outSafe)
{
	outSafe = true;
	if (raw.empty()) return std::string();
	for (char c : raw)
	{
		if (c == '\0' || c == ':')
		{
			outSafe = false;
			return std::string();
		}
	}
	std::string s = raw;
	for (char& c : s)
		if (c == '\\') c = '/';
	while (s.rfind("./", 0) == 0)
		s.erase(0, 2);
	if (!s.empty() && s[0] == '/')
	{
		outSafe = false;
		return std::string();
	}
	std::string clean;
	size_t start = 0;
	while (start <= s.size())
	{
		size_t slash = s.find('/', start);
		std::string seg = (slash == std::string::npos) ? s.substr(start) : s.substr(start, slash - start);
		if (seg == "..")
		{
			outSafe = false;
			return std::string();
		}
		if (!seg.empty() && seg != ".")
		{
			if (!clean.empty()) clean.push_back('/');
			clean += seg;
		}
		if (slash == std::string::npos) break;
		start = slash + 1;
	}
	return clean;
}

static bool parseJsonStringArrayLower(const char* json, std::unordered_set<std::string>& outSet)
{
	if (!json || !*json) return false;
	const char* p = json;
	while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') ++p;
	if (*p != '[') return false;
	++p;
	while (*p)
	{
		while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n' || *p == ',') ++p;
		if (*p == ']') break;
		if (*p != '"') break;
		++p;
		std::string item;
		while (*p && *p != '"')
		{
			if (*p == '\\' && *(p + 1))
			{
				++p;
				if (*p == '"' || *p == '\\' || *p == '/') item.push_back(*p);
				else if (*p == 'n') item.push_back('\n');
				else if (*p == 'r') item.push_back('\r');
				else if (*p == 't') item.push_back('\t');
				else if (*p == 'u' && p[1] && p[2] && p[3] && p[4])
				{
					char hex[5] = { p[1], p[2], p[3], p[4], '\0' };
					uint32_t cp = static_cast<uint32_t>(std::strtoul(hex, nullptr, 16));
					appendUtf8(item, cp);
					p += 4;
				}
				else item.push_back(*p);
			}
			else
			{
				item.push_back(*p);
			}
			++p;
		}
		if (*p == '"') ++p;
		bool safe = true;
		std::string norm = normalizeRelPath(item, safe);
		if (safe && !norm.empty())
			outSet.insert(toLowerAscii(norm));
	}
	return !outSet.empty();
}

typedef struct
{
	ISeekInStream vt;
	FILE* fp;
} UliFileInStream;

static SRes uliFileRead(ISeekInStreamPtr pp, void* buf, size_t* size)
{
	Z7_CONTAINER_FROM_VTBL_TO_DECL_VAR_pp_vt_p(UliFileInStream);
	if (!p || !p->fp) { *size = 0; return SZ_ERROR_READ; }
	size_t origSize = *size;
	if (origSize == 0) return SZ_OK;
	size_t readSize = std::fread(buf, 1, origSize, p->fp);
	*size = readSize;
	if (readSize == origSize) return SZ_OK;
	return std::ferror(p->fp) ? SZ_ERROR_READ : SZ_OK;
}

static SRes uliFileSeek(ISeekInStreamPtr pp, Int64* pos, ESzSeek origin)
{
	Z7_CONTAINER_FROM_VTBL_TO_DECL_VAR_pp_vt_p(UliFileInStream);
	if (!p || !p->fp) return SZ_ERROR_READ;
	int whence = SEEK_SET;
	switch (origin)
	{
		case SZ_SEEK_SET: whence = SEEK_SET; break;
		case SZ_SEEK_CUR: whence = SEEK_CUR; break;
		case SZ_SEEK_END: whence = SEEK_END; break;
		default: return SZ_ERROR_PARAM;
	}
#ifdef _WIN32
	if (_fseeki64(p->fp, static_cast<__int64>(*pos), whence) != 0)
		return SZ_ERROR_READ;
	__int64 cur = _ftelli64(p->fp);
	if (cur < 0) return SZ_ERROR_READ;
	*pos = static_cast<Int64>(cur);
#else
	if (fseeko(p->fp, static_cast<off_t>(*pos), whence) != 0)
		return SZ_ERROR_READ;
	off_t cur = ftello(p->fp);
	if (cur < 0) return SZ_ERROR_READ;
	*pos = static_cast<Int64>(cur);
#endif
	return SZ_OK;
}

static bool openSevenZ(const char* archivePath, UliFileInStream& fileStream, CLookToRead2& lookStream, CSzArEx& db, std::string& outErr)
{
	fileStream.vt.Read = uliFileRead;
	fileStream.vt.Seek = uliFileSeek;
	fileStream.fp = openUtf8File(archivePath ? archivePath : "", "rb");
	if (!fileStream.fp)
	{
		outErr = "Failed to open 7z archive.";
		return false;
	}

	LookToRead2_CreateVTable(&lookStream, False);
	lookStream.buf = static_cast<Byte*>(ISzAlloc_Alloc(&g_alloc, kInputBufSize));
	if (!lookStream.buf)
	{
		std::fclose(fileStream.fp);
		fileStream.fp = nullptr;
		outErr = "Out of memory opening 7z archive.";
		return false;
	}
	lookStream.bufSize = kInputBufSize;
	lookStream.realStream = &fileStream.vt;
	LookToRead2_INIT(&lookStream);

	ensureCrcReady();
	SzArEx_Init(&db);

	SRes res = SzArEx_Open(&db, &lookStream.vt, &g_alloc, &g_alloc);
	if (res != SZ_OK)
	{
		SzArEx_Free(&db, &g_alloc);
		ISzAlloc_Free(&g_alloc, lookStream.buf);
		lookStream.buf = nullptr;
		std::fclose(fileStream.fp);
		fileStream.fp = nullptr;
		outErr = sresMessage(res, "Failed to open 7z");
		return false;
	}
	return true;
}

static void closeSevenZ(UliFileInStream& fileStream, CLookToRead2& lookStream, CSzArEx& db)
{
	SzArEx_Free(&db, &g_alloc);
	if (lookStream.buf)
	{
		ISzAlloc_Free(&g_alloc, lookStream.buf);
		lookStream.buf = nullptr;
	}
	if (fileStream.fp)
	{
		std::fclose(fileStream.fp);
		fileStream.fp = nullptr;
	}
}

extern "C" char* ulisegas_7z_list_json(const char* archivePath)
{
	if (!archivePath || !*archivePath)
		return dupCStr("{\"error\":\"Archive path is empty.\"}");

	UliFileInStream fileStream;
	CLookToRead2 lookStream;
	CSzArEx db;
	std::string err;
	if (!openSevenZ(archivePath, fileStream, lookStream, db, err))
		return dupCStr("{\"error\":\"" + jsonEscape(err) + "\"}");

	std::string out = "{\"entries\":[";
	std::vector<UInt16> nameBuf;
	bool first = true;
	for (UInt32 i = 0; i < db.NumFiles; ++i)
	{
		size_t len = SzArEx_GetFileNameUtf16(&db, i, nullptr);
		if (len == 0) continue;
		if (nameBuf.size() < len) nameBuf.resize(len);
		SzArEx_GetFileNameUtf16(&db, i, nameBuf.data());
		std::string nameUtf8 = utf16ToUtf8(nameBuf.data(), len);
		if (nameUtf8.empty()) continue;

		bool isDir = (SzArEx_IsDir(&db, i) != 0);
		UInt64 size = isDir ? 0 : SzArEx_GetFileSize(&db, i);
		if (!first) out.push_back(',');
		first = false;
		out += "{\"p\":\"" + jsonEscape(nameUtf8) + "\",\"s\":" + std::to_string(size) + ",\"d\":" + (isDir ? "true" : "false") + "}";
	}
	out += "]}";

	closeSevenZ(fileStream, lookStream, db);
	return dupCStr(out);
}

extern "C" char* ulisegas_7z_extract(const char* archivePath, const char* stripPrefix, const char* destDir, const char* onlyRelPathsJson)
{
	if (!archivePath || !*archivePath) return dupCStr("Archive path is empty.");
	if (!destDir || !*destDir) return dupCStr("Destination directory is empty.");

	std::string normDest = destDir;
	for (char& c : normDest)
		if (c == '\\') c = '/';
	while (normDest.size() > 1 && normDest.back() == '/')
		normDest.pop_back();
	if (!ensureDirRecursive(normDest))
		return dupCStr("Failed to create extraction directory.");

	bool stripSafe = true;
	std::string normStrip = stripPrefix ? normalizeRelPath(stripPrefix, stripSafe) : std::string();
	if (!stripSafe) return dupCStr("Invalid strip prefix.");
	if (!normStrip.empty() && normStrip.back() != '/')
		normStrip.push_back('/');

	std::unordered_set<std::string> wantedLower;
	bool hasWantedFilter = parseJsonStringArrayLower(onlyRelPathsJson, wantedLower);

	UliFileInStream fileStream;
	CLookToRead2 lookStream;
	CSzArEx db;
	std::string err;
	if (!openSevenZ(archivePath, fileStream, lookStream, db, err))
		return dupCStr(err);

	UInt32 blockIndex = 0xFFFFFFFF;
	Byte* outBuffer = nullptr;
	size_t outBufferSize = 0;
	std::vector<UInt16> nameBuf;
	std::string result = "OK";
	size_t extractedCount = 0;

	for (UInt32 i = 0; i < db.NumFiles; ++i)
	{
		if (SzArEx_IsDir(&db, i) != 0) continue;

		size_t len = SzArEx_GetFileNameUtf16(&db, i, nullptr);
		if (len == 0) continue;
		if (nameBuf.size() < len) nameBuf.resize(len);
		SzArEx_GetFileNameUtf16(&db, i, nameBuf.data());
		std::string rawName = utf16ToUtf8(nameBuf.data(), len);
		if (rawName.empty()) continue;

		bool safe = true;
		std::string rel = normalizeRelPath(rawName, safe);
		if (!safe || rel.empty()) continue;

		if (!normStrip.empty())
		{
			if (rel.size() <= normStrip.size() || rel.compare(0, normStrip.size(), normStrip) != 0)
				continue;
			rel.erase(0, normStrip.size());
			if (rel.empty()) continue;
		}

		if (hasWantedFilter)
		{
			if (wantedLower.find(toLowerAscii(rel)) == wantedLower.end())
				continue;
		}

		size_t offset = 0;
		size_t outSizeProcessed = 0;
		SRes res = SzArEx_Extract(
			&db, &lookStream.vt, i,
			&blockIndex, &outBuffer, &outBufferSize,
			&offset, &outSizeProcessed,
			&g_alloc, &g_alloc
		);
		if (res != SZ_OK)
		{
			result = sresMessage(res, "Failed to extract 7z entry");
			break;
		}

		std::string targetPath = normDest + "/" + rel;
		size_t lastSlash = targetPath.rfind('/');
		if (lastSlash != std::string::npos)
		{
			std::string parentDir = targetPath.substr(0, lastSlash);
			if (!ensureDirRecursive(parentDir))
			{
				result = "Failed to create directory: " + parentDir;
				break;
			}
		}

		FILE* outFp = openUtf8File(targetPath, "wb");
		if (!outFp)
		{
			result = "Failed to write file: " + rel;
			break;
		}
		if (outSizeProcessed > 0)
		{
			size_t written = std::fwrite(outBuffer + offset, 1, outSizeProcessed, outFp);
			if (written != outSizeProcessed)
			{
				std::fclose(outFp);
				result = "Incomplete write for file: " + rel;
				break;
			}
		}
		if (std::fclose(outFp) != 0)
		{
			result = "Failed to flush file: " + rel;
			break;
		}
		++extractedCount;

		if (hasWantedFilter && extractedCount >= wantedLower.size())
			break;
	}

	ISzAlloc_Free(&g_alloc, outBuffer);
	closeSevenZ(fileStream, lookStream, db);

	if (result == "OK" && extractedCount == 0 && !hasWantedFilter)
		result = "No matching files found in 7z archive.";
	return dupCStr(result);
}

extern "C" void ulisegas_7z_free_str(char* p)
{
	if (p) std::free(p);
}
