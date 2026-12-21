package backend;

import haxe.io.Bytes;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.PixelFormat;
import lime.utils.UInt8Array;
import openfl.display.BitmapData;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

#if cpp
@:build(backend.optimizer.OptimizerBuildMacro.attachNativeXml())
@:headerCode('
extern "C" int ulisegas_astc_parse_header(
	const unsigned char* srcData, int srcLen,
	int* outWidth, int* outHeight,
	int* outBlockW, int* outBlockH
);
extern "C" int ulisegas_astc_decode_rgba(
	const unsigned char* srcData, int srcLen,
	unsigned char* dstRgba, int dstLen,
	int flipY
);
')
#end
class AstcDecoder
{
	public static function decodeBytesToBitmapData(bytes:Bytes):BitmapData
	{
		if (bytes == null || bytes.length < 16) return null;
		#if cpp
		var w = 0;
		var h = 0;
		var bw = 0;
		var bh = 0;
		var srcData:haxe.io.BytesData = bytes.getData();
		var srcLen:Int = bytes.length;
		var okHeader:Int = untyped __cpp__(
			'ulisegas_astc_parse_header((const unsigned char*){0}->GetBase(), {1}, &{2}, &{3}, &{4}, &{5})',
			srcData, srcLen, w, h, bw, bh
		);
		if (okHeader == 0 || w <= 0 || h <= 0) return null;

		var dstLen:Int = w * h * 4;
		if (dstLen <= 0) return null;
		var rgba:Bytes = Bytes.alloc(dstLen);
		var dstData:haxe.io.BytesData = rgba.getData();
		var okDecode:Int = untyped __cpp__(
			'ulisegas_astc_decode_rgba((const unsigned char*){0}->GetBase(), {1}, (unsigned char*){2}->GetBase(), {3}, 0)',
			srcData, srcLen, dstData, dstLen
		);
		if (okDecode == 0) return null;

		var buf = new ImageBuffer(UInt8Array.fromBytes(rgba), w, h, 32, PixelFormat.RGBA32);
		var img = new Image(buf);
		return BitmapData.fromImage(img);
		#else
		return null;
		#end
	}

	public static function decodeFileToBitmapData(path:String):BitmapData
	{
		#if sys
		if (path == null || path.length == 0 || !FileSystem.exists(path) || FileSystem.isDirectory(path))
			return null;
		try
		{
			var raw:Bytes = File.getBytes(path);
			return decodeBytesToBitmapData(raw);
		}
		catch (e:Dynamic)
		{
			trace('[AstcDecoder] Failed to decode $path: $e');
			return null;
		}
		#else
		return null;
		#end
	}
}
