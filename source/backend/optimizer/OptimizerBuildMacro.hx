package backend.optimizer;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;
import sys.FileSystem;

using StringTools;

class OptimizerBuildMacro
{
	static var _attached:Bool = false;

	public static function attachNativeXml():Array<Field>
	{
		if (!_attached)
		{
			_attached = true;
			var cls = Context.getLocalClass().get();
			var cwd = Sys.getCwd().replace('\\', '/');
			if (cwd.endsWith('/')) cwd = cwd.substr(0, cwd.length - 1);
			var xmlPath = cwd + '/source/native/optimizer/Build.xml';
			if (FileSystem.exists(xmlPath))
			{
				cls.meta.add(':buildXml', [macro $v{'<include name="$xmlPath" />'}], Context.currentPos());
			}
		}
		return Context.getBuildFields();
	}
}
#end
