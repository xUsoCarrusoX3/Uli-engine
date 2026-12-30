package backend;

#if cpp
@:build(backend.optimizer.OptimizerBuildMacro.attachNativeXml())
@:headerCode('
#include <cstring>
extern "C" {
	char* ulisegas_7z_list_json(const char* archivePath);
	char* ulisegas_7z_extract(const char* archivePath, const char* stripPrefix, const char* destDir, const char* onlyRelPathsJson);
	void ulisegas_7z_free_str(char* p);
}
')
#end
@:keep
class NativeSevenZ
{
	public static inline function isSupported():Bool
	{
		#if cpp
		return true;
		#else
		return false;
		#end
	}

	public static function listEntriesJson(archivePath:String):String
	{
		#if cpp
		if (archivePath == null || archivePath.length == 0)
			return '{"error":"Archive path is empty."}';
		var out:String = null;
		untyped __cpp__('
			char* res = nullptr;
			{
				::hx::AutoGCFreeZone _gcfz;
				res = ulisegas_7z_list_json({0}.c_str());
			}
			if (res) {
				{1} = ::String::create(res, (int)::strlen(res));
				ulisegas_7z_free_str(res);
			}
		', archivePath, out);
		return (out != null && out.length > 0) ? out : '{"error":"Failed to inspect 7z archive."}';
		#else
		return '{"error":"7z is not available on this target."}';
		#end
	}

	public static function extractEntries(archivePath:String, stripPrefix:String, destDir:String, ?onlyRelPathsJson:String = ''):String
	{
		#if cpp
		if (archivePath == null || archivePath.length == 0)
			return 'Archive path is empty.';
		if (destDir == null || destDir.length == 0)
			return 'Destination directory is empty.';
		var sp:String = (stripPrefix != null) ? stripPrefix : '';
		var filt:String = (onlyRelPathsJson != null) ? onlyRelPathsJson : '';
		var out:String = null;
		untyped __cpp__('
			char* res = nullptr;
			{
				::hx::AutoGCFreeZone _gcfz;
				res = ulisegas_7z_extract({0}.c_str(), {1}.c_str(), {2}.c_str(), {3}.c_str());
			}
			if (res) {
				{4} = ::String::create(res, (int)::strlen(res));
				ulisegas_7z_free_str(res);
			}
		', archivePath, sp, destDir, filt, out);
		return (out != null && out.length > 0) ? out : '7z extraction failed.';
		#else
		return '7z is not available on this target.';
		#end
	}
}
