package online;

import haxe.io.Bytes;

#if cpp
@:cppFileCode('
#include <cstdint>
#include <cstring>
#include <vector>

namespace uli_fast_codec {
#if defined(__ANDROID__) || defined(ANDROID) || defined(IPHONE) || defined(HX_ANDROID)
	static const uint32_t HASH_LOG = 12; // 16 KB stack on mobile
#else
	static const uint32_t HASH_LOG = 14; // 64 KB stack on desktop (better ratio on 320 KB bundles)
#endif
	static const uint32_t HASH_SIZE = (1u << HASH_LOG);
	static const uint32_t MAX_DIST = 65535u;
	static const size_t MIN_MATCH = 4u;
	static const size_t LAST_LITERALS = 5u;
	static const size_t MF_LIMIT = 12u;

	static inline uint64_t read64(const uint8_t* p) {
		uint64_t v;
		std::memcpy(&v, p, 8);
		return v;
	}
	static inline uint32_t read32(const uint8_t* p) {
		uint32_t v;
		std::memcpy(&v, p, 4);
		return v;
	}
	static inline uint16_t read16(const uint8_t* p) {
		uint16_t v;
		std::memcpy(&v, p, 2);
		return v;
	}
	static inline void write16(uint8_t* p, uint16_t v) {
		std::memcpy(p, &v, 2);
	}
	static inline uint32_t hash4(uint32_t v) {
		return (v * 2654435761u) >> (32u - HASH_LOG);
	}

	// Standard LZ4 block encoder with 8-byte ULZ4 + u32le rawLen header.
	// Stack-local hash table: zero global mutable state, zero atomics, safe on Android 32-bit.
	static int compressBlock(const uint8_t* src, int srcLen, uint8_t* dst, int dstCap) {
		if (!src || !dst || srcLen < 64 || dstCap < 8 + srcLen) return 0;

		dst[0] = 0x55; // U
		dst[1] = 0x4C; // L
		dst[2] = 0x5A; // Z
		dst[3] = 0x34; // 4
		uint32_t uLen = (uint32_t)srcLen;
		dst[4] = (uint8_t)(uLen & 0xFFu);
		dst[5] = (uint8_t)((uLen >> 8) & 0xFFu);
		dst[6] = (uint8_t)((uLen >> 16) & 0xFFu);
		dst[7] = (uint8_t)((uLen >> 24) & 0xFFu);

		uint32_t table[HASH_SIZE];
		std::memset(table, 0, sizeof(table));

		const uint8_t* ip = src;
		const uint8_t* anchor = src;
		const uint8_t* iend = src + srcLen;
		const uint8_t* mflimit = iend - MF_LIMIT;
		const uint8_t* matchlimit = iend - LAST_LITERALS;

		uint8_t* op = dst + 8;
		uint8_t* olimit = dst + srcLen; // fail early if output cannot beat raw size

		uint32_t searchMatchNb = 1u << 6;
		ip++;
		while (ip < mflimit) {
			uint32_t h = hash4(read32(ip));
			uint32_t refIdx = table[h];
			uint32_t curIdx = (uint32_t)(ip - src);
			table[h] = curIdx;

			const uint8_t* ref = src + refIdx;
			if (curIdx <= refIdx || (curIdx - refIdx) > MAX_DIST || read32(ref) != read32(ip)) {
				uint32_t step = searchMatchNb++ >> 6;
				if ((size_t)(mflimit - ip) <= (size_t)step) break;
				ip += step;
				continue;
			}
			searchMatchNb = 1u << 6;

			// Emit literal run
			size_t litLen = (size_t)(ip - anchor);
			if (op + 1 + litLen + (litLen / 255) + 3 >= olimit) return 0;
			uint8_t* token = op++;
			if (litLen >= 15u) {
				*token = 0xF0u;
				size_t rem = litLen - 15u;
				while (rem >= 255u) {
					*op++ = 255u;
					rem -= 255u;
				}
				*op++ = (uint8_t)rem;
			} else {
				*token = (uint8_t)(litLen << 4);
			}
			if (litLen > 0) {
				std::memcpy(op, anchor, litLen);
				op += litLen;
			}

			// Emit offset (little-endian u16)
			uint16_t dist = (uint16_t)(ip - ref);
			write16(op, dist);
			op += 2;

			// Extend match (8 bytes per step, then trailing bytes)
			const uint8_t* mStart = ip + MIN_MATCH;
			const uint8_t* rCur = ref + MIN_MATCH;
			while ((size_t)(matchlimit - mStart) >= 8u && read64(mStart) == read64(rCur)) {
				mStart += 8;
				rCur += 8;
			}
			while (mStart < matchlimit && *mStart == *rCur) {
				mStart++;
				rCur++;
			}
			size_t matchLen = (size_t)(mStart - (ip + MIN_MATCH));
			if (op + 1 + (matchLen / 255) >= olimit) return 0;
			if (matchLen >= 15u) {
				*token |= 0x0Fu;
				size_t rem = matchLen - 15u;
				while (rem >= 255u) {
					*op++ = 255u;
					rem -= 255u;
				}
				*op++ = (uint8_t)rem;
			} else {
				*token |= (uint8_t)matchLen;
			}

			ip = mStart;
			anchor = ip;
			if (ip < mflimit) {
				table[hash4(read32(ip - 2))] = (uint32_t)((ip - 2) - src);
			}
		}

		// Trailing literals
		size_t lastLen = (size_t)(iend - anchor);
		if (op + 1 + lastLen + (lastLen / 255) >= olimit) return 0;
		if (lastLen >= 15u) {
			*op++ = 0xF0u;
			size_t rem = lastLen - 15u;
			while (rem >= 255u) {
				*op++ = 255u;
				rem -= 255u;
			}
			*op++ = (uint8_t)rem;
		} else {
			*op++ = (uint8_t)(lastLen << 4);
		}
		if (lastLen > 0) {
			std::memcpy(op, anchor, lastLen);
			op += lastLen;
		}

		int outSize = (int)(op - dst);
		return (outSize > 0 && outSize < srcLen) ? outSize : 0;
	}

	static uint32_t peekRawLen(const uint8_t* src, int srcLen) {
		if (!src || srcLen < 8) return 0;
		if (src[0] != 0x55 || src[1] != 0x4C || src[2] != 0x5A || src[3] != 0x34) return 0;
		return (uint32_t)src[4]
			| ((uint32_t)src[5] << 8)
			| ((uint32_t)src[6] << 16)
			| ((uint32_t)src[7] << 24);
	}

	static int decompressBlock(const uint8_t* src, int srcLen, uint8_t* dst, int dstLen) {
		if (!src || !dst || srcLen < 8 || dstLen <= 0) return -1;
		uint32_t rawLen = peekRawLen(src, srcLen);
		if (rawLen != (uint32_t)dstLen) return -1;

		const uint8_t* ip = src + 8;
		const uint8_t* iend = src + srcLen;
		uint8_t* op = dst;
		uint8_t* oend = dst + dstLen;

		while (ip < iend) {
			uint8_t token = *ip++;
			size_t litLen = (size_t)(token >> 4);
			if (litLen == 15u) {
				uint8_t s;
				do {
					if (ip >= iend) return -1;
					s = *ip++;
					if (litLen > (size_t)(oend - op)) return -1;
					litLen += s;
				} while (s == 255u);
			}
			if (litLen > (size_t)(iend - ip) || litLen > (size_t)(oend - op)) return -1;
			if (litLen > 0) {
				std::memcpy(op, ip, litLen);
				ip += litLen;
				op += litLen;
			}
			if (ip >= iend) break;

			if (iend - ip < 2) return -1;
			uint16_t dist = read16(ip);
			ip += 2;
			if (dist == 0 || (size_t)dist > (size_t)(op - dst)) return -1;

			size_t matchLen = (size_t)(token & 0x0Fu);
			if (matchLen == 15u) {
				uint8_t s;
				do {
					if (ip >= iend) return -1;
					s = *ip++;
					if (matchLen > (size_t)(oend - op)) return -1;
					matchLen += s;
				} while (s == 255u);
			}
			matchLen += MIN_MATCH;
			if (matchLen > (size_t)(oend - op)) return -1;

			const uint8_t* match = op - dist;
			if (dist >= 8u) {
				while (matchLen >= 8u) {
					std::memcpy(op, match, 8u);
					op += 8u;
					match += 8u;
					matchLen -= 8u;
				}
			}
			while (matchLen-- > 0) {
				*op++ = *match++;
			}
		}

		return (op == oend) ? dstLen : -1;
	}
}
')
#end

/**
 * Zero-dependency cross-platform (Windows / Linux / Android 32+64-bit) native LZ4 block codec.
 * Compiles inline with hxcpp (no external libraries, no threads, no std::atomic).
 */
class FastCodec
{
	public static inline final HEADER_BYTES:Int = 8;

	/**
	 * Compresses src directly into caller-owned dst (must be >= HEADER_BYTES + src.length bytes).
	 * Returns bytes written (> 0 && < src.length), or 0 if incompressible / invalid.
	 */
	public static function compressInto(src:Bytes, dst:Bytes):Int
	{
		if (src == null || dst == null || src.length < 64) return 0;
		var cap:Int = HEADER_BYTES + src.length;
		if (dst.length < cap) return 0;
		#if cpp
		var written:Int = untyped __cpp__(
			'uli_fast_codec::compressBlock((const uint8_t*){0}->b->getBase(), {1}, (uint8_t*){2}->b->getBase(), {3})',
			src, src.length, dst, dst.length
		);
		return (written > 0 && written < src.length) ? written : 0;
		#else
		return 0;
		#end
	}

	public static function compress(src:Bytes):Bytes
	{
		if (src == null || src.length < 64) return null;
		#if cpp
		var cap:Int = HEADER_BYTES + src.length;
		var tmp:Bytes = Bytes.alloc(cap);
		var written:Int = compressInto(src, tmp);
		if (written <= 0 || written >= src.length) return null;
		return tmp.sub(0, written);
		#else
		return null;
		#end
	}

	public static function decompress(src:Bytes, maxOut:Int = 524288):Bytes
	{
		if (src == null || src.length < HEADER_BYTES || maxOut <= 0) return null;
		#if cpp
		var rawLen:Int = untyped __cpp__(
			'(int)uli_fast_codec::peekRawLen((const uint8_t*){0}->b->getBase(), {1})',
			src, src.length
		);
		if (rawLen <= 0 || rawLen > maxOut) return null;
		var out:Bytes = Bytes.alloc(rawLen);
		var got:Int = untyped __cpp__(
			'uli_fast_codec::decompressBlock((const uint8_t*){0}->b->getBase(), {1}, (uint8_t*){2}->b->getBase(), {3})',
			src, src.length, out, rawLen
		);
		return (got == rawLen) ? out : null;
		#else
		return null;
		#end
	}
}
