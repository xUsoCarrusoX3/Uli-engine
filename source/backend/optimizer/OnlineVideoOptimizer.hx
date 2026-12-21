package backend.optimizer;

import haxe.Json;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;
#end

using StringTools;

typedef VideoOptResult =
{
	var ok:Bool;
	var replaced:Bool;
	var origBytes:Int;
	var newBytes:Int;
	var origW:Int;
	var origH:Int;
	var error:String;
}

class OnlineVideoOptimizer
{
	public static inline final MIN_COMPRESS_BYTES:Int = 2 * 1024 * 1024; // 2 MB
	static final VIDEO_EXTS:Array<String> = ['.mp4', '.mkv', '.webm', '.mov'];

	static var _probedTool:Bool = false;
	static var _ffmpegBin:String = null;

	public static function isVideoRelPath(relPath:String):Bool
	{
		if (relPath == null) return false;
		var low = relPath.toLowerCase();
		for (ext in VIDEO_EXTS)
			if (low.endsWith(ext)) return true;
		return false;
	}

	public static function readSidecarDimensions(videoPath:String):{w:Int, h:Int}
	{
		#if sys
		if (videoPath == null || videoPath.length == 0) return null;
		var sidecar = videoPath + '.vdim';
		if (!FileSystem.exists(sidecar)) return null;
		try
		{
			var parsed:Dynamic = Json.parse(File.getContent(sidecar));
			if (parsed != null && parsed.w != null && parsed.h != null)
			{
				var w = Std.int(parsed.w);
				var h = Std.int(parsed.h);
				if (w > 0 && h > 0) return {w: w, h: h};
			}
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	public static function writeSidecarDimensions(videoPath:String, w:Int, h:Int)
	{
		#if sys
		if (videoPath == null || videoPath.length == 0 || w <= 0 || h <= 0) return;
		try
		{
			File.saveContent(videoPath + '.vdim', Json.stringify({w: w, h: h}));
		}
		catch (_:Dynamic) {}
		#end
	}

	#if sys
	static function findFfmpeg():String
	{
		if (_probedTool) return _ffmpegBin;
		_probedTool = true;
		_ffmpegBin = null;

		#if (windows || linux || mac)
		var candidates:Array<String> = ['ffmpeg'];
		#if windows
		var localApp = Sys.getEnv('LOCALAPPDATA');
		if (localApp != null && localApp.length > 0)
		{
			var wingetLink = localApp + '\\Microsoft\\WinGet\\Links\\ffmpeg.exe';
			if (FileSystem.exists(wingetLink)) candidates.push(wingetLink);
			var wgRoot = localApp + '\\Microsoft\\WinGet\\Packages';
			if (FileSystem.exists(wgRoot) && FileSystem.isDirectory(wgRoot))
			{
				try
				{
					for (pkg in FileSystem.readDirectory(wgRoot))
					{
						if (pkg.toLowerCase().indexOf('ffmpeg') < 0) continue;
						var pkgDir = wgRoot + '\\' + pkg;
						if (!FileSystem.isDirectory(pkgDir)) continue;
						for (sub in FileSystem.readDirectory(pkgDir))
						{
							var cand = pkgDir + '\\' + sub + '\\bin\\ffmpeg.exe';
							if (FileSystem.exists(cand)) candidates.push(cand);
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end

		for (bin in candidates)
		{
			try
			{
				var p = new Process(bin, ['-version']);
				// drain stdout/stderr before exitCode(true) so Windows 4KB pipe buffers never stall
				try { p.stdout.readAll(); } catch (_:Dynamic) {}
				try { p.stderr.readAll(); } catch (_:Dynamic) {}
				var code = p.exitCode(true);
				p.close();
				if (code == 0)
				{
					_ffmpegBin = bin;
					break;
				}
			}
			catch (_:Dynamic) {}
		}
		#end
		return _ffmpegBin;
	}

	static function probeVideoDimensions(ffmpegPath:String, srcPath:String):{w:Int, h:Int}
	{
		try
		{
			var p = new Process(ffmpegPath, ['-hide_banner', '-i', srcPath]);
			var err = '';
			try { err = p.stderr.readAll().toString(); } catch (_:Dynamic) {}
			p.exitCode(true);
			p.close();

			var re = ~/Video:.*,\s*(\d{2,5})x(\d{2,5})(?:[\s,\[])/;
			if (re.match(err))
			{
				var w = Std.parseInt(re.matched(1));
				var h = Std.parseInt(re.matched(2));
				if (w != null && h != null && w > 0 && h > 0)
					return {w: w, h: h};
			}
		}
		catch (_:Dynamic) {}
		return {w: 0, h: 0};
	}

	public static function optimizeVideoFile(srcPath:String, dstPath:String):VideoOptResult
	{
		var origBytes = 0;
		try { origBytes = FileSystem.stat(srcPath).size; } catch (_:Dynamic) {}

		if (origBytes < MIN_COMPRESS_BYTES)
		{
			return {ok: true, replaced: false, origBytes: origBytes, newBytes: origBytes, origW: 0, origH: 0, error: ''};
		}

		#if (windows || linux || mac)
		var ffmpeg = findFfmpeg();
		if (ffmpeg == null)
		{
			return {ok: true, replaced: false, origBytes: origBytes, newBytes: origBytes, origW: 0, origH: 0, error: 'ffmpeg_not_found'};
		}

		var dims = probeVideoDimensions(ffmpeg, srcPath);
		// Preserve native <=720p dimensions 1:1 (so raw FlxVideoSprite scripts using fixed scale stay pixel-identical);
		// only downscale >720p videos and cap bitrate for mobile/network
		var targetMaxH:Int = (origBytes > 90 * 1024 * 1024) ? 540 : 720;
		var crf = (origBytes > 90 * 1024 * 1024) ? '30' : '29';
		var maxRate = (origBytes > 90 * 1024 * 1024) ? '800k' : '950k';
		var bufSize = (origBytes > 90 * 1024 * 1024) ? '1600k' : '1900k';
		var audioBr = '80k';
		var tmpMp4 = dstPath + '.vopt_' + Std.random(999999) + '.mp4';

		try
		{
			var args:Array<String> = [
				'-y', '-hide_banner', '-loglevel', 'error',
				'-i', srcPath
			];
			// avoid unescaped commas in FFmpeg filtergraph (min(720,ih) broke FFmpeg filter parser)
			if (dims.h > targetMaxH)
			{
				args.push('-vf');
				args.push('scale=-2:' + targetMaxH);
			}
			else if (dims.w > 0 && dims.h > 0 && ((dims.w & 1) != 0 || (dims.h & 1) != 0))
			{
				args.push('-vf');
				args.push('scale=trunc(iw/2)*2:trunc(ih/2)*2');
			}
			args = args.concat([
				'-c:v', 'libx264',
				'-preset', 'veryfast',
				'-pix_fmt', 'yuv420p',
				'-crf', crf,
				'-maxrate', maxRate,
				'-bufsize', bufSize,
				'-c:a', 'aac',
				'-b:a', audioBr,
				'-ac', '2',
				'-movflags', '+faststart',
				tmpMp4
			]);
			var proc = new Process(ffmpeg, args);
			try { proc.stdout.readAll(); } catch (_:Dynamic) {}
			try { proc.stderr.readAll(); } catch (_:Dynamic) {}
			var code = proc.exitCode(true);
			proc.close();

			if (code == 0 && FileSystem.exists(tmpMp4))
			{
				var newBytes = FileSystem.stat(tmpMp4).size;
				if (newBytes > 4096 && newBytes < Std.int(origBytes * 0.85))
				{
					try { if (FileSystem.exists(dstPath)) FileSystem.deleteFile(dstPath); } catch (_:Dynamic) {}
					FileSystem.rename(tmpMp4, dstPath);
					if (dims.w > 0 && dims.h > 0)
						writeSidecarDimensions(dstPath, dims.w, dims.h);
					return {ok: true, replaced: true, origBytes: origBytes, newBytes: newBytes, origW: dims.w, origH: dims.h, error: ''};
				}
			}
		}
		catch (e:Dynamic)
		{
			try { if (FileSystem.exists(tmpMp4)) FileSystem.deleteFile(tmpMp4); } catch (_:Dynamic) {}
			return {ok: false, replaced: false, origBytes: origBytes, newBytes: origBytes, origW: dims.w, origH: dims.h, error: Std.string(e)};
		}

		try { if (FileSystem.exists(tmpMp4)) FileSystem.deleteFile(tmpMp4); } catch (_:Dynamic) {}
		return {ok: true, replaced: false, origBytes: origBytes, newBytes: origBytes, origW: dims.w, origH: dims.h, error: ''};
		#else
		// Android / non-desktop graceful pass-through (preserves original file)
		return {ok: true, replaced: false, origBytes: origBytes, newBytes: origBytes, origW: 0, origH: 0, error: ''};
		#end
	}
	#end
}
