package backend;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;
#end

class BuildInfoMacro
{
	public static macro function getBuildUtcEpoch():ExprOf<Float>
	{
		if (Context.defined('dev_skip_epoch'))
			return macro 0.0;
		var epochSec:Float = Math.floor(Sys.time());
		return macro $v{epochSec};
	}

	public static macro function getBuildGitHash():ExprOf<String>
	{
		var envHash:String = Sys.getEnv('ULI_BUILD_GIT_HASH');
		if (envHash != null && StringTools.trim(envHash).length >= 7)
			return macro $v{StringTools.trim(envHash).toLowerCase()};

		var hash = '';
		try
		{
			var proc = new sys.io.Process('git', ['rev-parse', '--short=12', 'HEAD']);
			var out = proc.stdout.readAll().toString();
			var code = proc.exitCode();
			proc.close();
			if (code == 0)
			{
				hash = StringTools.trim(out).toLowerCase();
			}
		}
		catch (_:Dynamic) {}
		return macro $v{hash};
	}

	public static macro function getBuildGitCommitCount():ExprOf<Int>
	{
		var envCount:String = Sys.getEnv('ULI_BUILD_GIT_COMMIT_COUNT');
		if (envCount != null)
		{
			var parsedEnv = Std.parseInt(StringTools.trim(envCount));
			if (parsedEnv != null && parsedEnv > 0)
				return macro $v{parsedEnv};
		}

		var count:Int = 0;
		try
		{
			var proc = new sys.io.Process('git', ['rev-list', '--count', 'HEAD']);
			var out = proc.stdout.readAll().toString();
			var code = proc.exitCode();
			proc.close();
			if (code == 0)
			{
				var parsed = Std.parseInt(StringTools.trim(out));
				if (parsed != null && parsed > 0)
					count = parsed;
			}
		}
		catch (_:Dynamic) {}
		return macro $v{count};
	}

	public static macro function getOnlineIntegrityHash():ExprOf<String>
	{
		var files:Array<String> = [
			'source/states/MainMenuState.hx',
			'source/online/OnlineModSync.hx',
			'source/states/PlayState.hx',
			'source/backend/CNECompact.hx',
			'source/psychlua/HScript.hx'
		];
		var buf = new StringBuf();
		for (f in files)
		{
			try
			{
				if (sys.FileSystem.exists(f))
				{
					var content = StringTools.replace(sys.io.File.getContent(f), '\r\n', '\n');
					buf.add(f);
					buf.add(':');
					buf.add(haxe.crypto.Sha256.encode(content).toLowerCase());
					buf.add('\n');
				}
			}
			catch (_:Dynamic) {}
		}
		var digest = haxe.crypto.Sha256.encode(buf.toString()).toLowerCase();
		return macro $v{digest};
	}

	public static macro function getBuildSigSalt():ExprOf<String>
	{
		var s:String = haxe.macro.Context.definedValue('ULI_BUILD_SIG_SALT');
		if (s == null || s.length == 0)
		{
			try
			{
				var envVal = Sys.getEnv('ULI_BUILD_SIG_SALT');
				if (envVal != null) s = envVal;
			}
			catch (_:Dynamic) {}
		}
		if (s == null) s = '';
		return macro $v{s};
	}
}
