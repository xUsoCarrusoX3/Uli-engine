package backend;

import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxGradient;
import flixel.util.FlxTimer;
#if HSCRIPT_ALLOWED
import crowplexus.iris.Iris;
import crowplexus.iris.IrisConfig;
#end
#if sys
import sys.FileSystem;
import sys.io.File;
#end

class CustomFadeTransition extends MusicBeatSubstate {
	public static var finishCallback:Void->Void;
	var isTransIn:Bool = false;
	var transBlack:FlxSprite;
	var transGradient:FlxSprite;
	var duration:Float;
	var _scriptedMode:Bool = false;
	var _safetyTimer:Float = 0;
	var _closed:Bool = false;
	#if HSCRIPT_ALLOWED
	var _script:Iris = null;
	#end

	public function new(duration:Float, isTransIn:Bool)
	{
		this.duration = duration;
		this.isTransIn = isTransIn;
		super();
	}

	static function resolveTransitionScriptPath():String
	{
		#if (sys && MODS_ALLOWED && HSCRIPT_ALLOWED)
		var baseMods = mobile.StorageUtil.getModsDirectory();
		var cands:Array<String> = [];
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
			cands.push(baseMods + Mods.currentModDirectory + '/scripts/customFadeTransition.hx');
		cands.push(baseMods + 'scripts/customFadeTransition.hx');
		for (p in cands)
		{
			try
			{
				if (FileSystem.exists(p) && !FileSystem.isDirectory(p))
					return p;
			}
			catch (_:Dynamic) {}
		}
		#end
		return '';
	}

	function tryStartTransitionScript():Bool
	{
		#if (sys && MODS_ALLOWED && HSCRIPT_ALLOWED)
		var scriptPath = resolveTransitionScriptPath();
		if (scriptPath.length == 0) return false;
		var code = '';
		try { code = File.getContent(scriptPath); } catch (_:Dynamic) { return false; }
		if (code == null || code.trim().length == 0) return false;

		try
		{
			var cfg = new IrisConfig(scriptPath, false, false, []);
			var iris = new Iris(code, cfg);
			iris.set('trans', this);
			iris.set('isTransIn', isTransIn);
			iris.set('duration', duration);
			iris.set('width', FlxG.width);
			iris.set('height', FlxG.height);
			iris.set('FlxG', FlxG);
			iris.set('FlxSprite', FlxSprite);
			iris.set('FlxCamera', flixel.FlxCamera);
			iris.set('FlxTween', FlxTween);
			iris.set('FlxEase', FlxEase);
			iris.set('FlxTimer', FlxTimer);
			iris.set('FlxColor', {
				BLACK: FlxColor.BLACK,
				WHITE: FlxColor.WHITE,
				TRANSPARENT: FlxColor.TRANSPARENT,
				RED: FlxColor.RED,
				BLUE: FlxColor.BLUE,
				GREEN: FlxColor.GREEN,
				fromRGB: FlxColor.fromRGB,
				fromString: FlxColor.fromString
			});
			iris.set('Paths', Paths);
			iris.set('Math', Math);
			iris.set('Std', Std);
			iris.set('StringTools', StringTools);
			iris.set('add', function(obj:flixel.FlxBasic) return add(obj));
			iris.set('remove', function(obj:flixel.FlxBasic, ?splice:Bool = false) return remove(obj, splice));
			iris.set('close', function() close());
			iris.execute();

			var handled:Dynamic = null;
			if (iris.exists('onCreate'))
				handled = iris.call('onCreate', [isTransIn, duration]);
			else if (iris.exists('create'))
				handled = iris.call('create', []);

			if (handled == true || handled == 'stop')
			{
				_script = iris;
				_scriptedMode = true;
				_safetyTimer = Math.max(duration + 1.5, 2.0);
				return true;
			}
			try { iris.destroy(); } catch (_:Dynamic) {}
		}
		catch (e:Dynamic)
		{
			trace('[CustomFadeTransition] Script error in $scriptPath: $e');
		}
		#end
		return false;
	}

	override function create()
	{
		if (FlxG.cameras != null && FlxG.cameras.list != null && FlxG.cameras.list.length > 0)
			cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];

		if (tryStartTransitionScript())
		{
			super.create();
			return;
		}

		var zoom = (camera != null) ? Math.max(camera.zoom, 0.001) : 1.0;
		var width = Std.int(FlxG.width / zoom);
		var height = Std.int(FlxG.height / zoom);
		transGradient = FlxGradient.createGradientFlxSprite(1, height, (isTransIn ? [0x0, FlxColor.BLACK] : [FlxColor.BLACK, 0x0]));
		transGradient.scale.x = width;
		transGradient.updateHitbox();
		transGradient.scrollFactor.set();
		transGradient.screenCenter(X);
		add(transGradient);

		transBlack = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		transBlack.scale.set(width, height + 400);
		transBlack.updateHitbox();
		transBlack.scrollFactor.set();
		transBlack.screenCenter(X);
		add(transBlack);

		if(isTransIn)
			transGradient.y = transBlack.y - transGradient.height;
		else
			transGradient.y = -transGradient.height;

		super.create();
	}

	override function update(elapsed:Float) {
		super.update(elapsed);

		if (_scriptedMode)
		{
			#if HSCRIPT_ALLOWED
			if (_script != null)
			{
				try
				{
					if (_script.exists('onUpdate'))
						_script.call('onUpdate', [elapsed]);
					else if (_script.exists('update'))
						_script.call('update', [elapsed]);
				}
				catch (e:Dynamic)
				{
					trace('[CustomFadeTransition] Script update error: $e');
					close();
					return;
				}
			}
			#end
			_safetyTimer -= elapsed;
			if (_safetyTimer <= 0)
				close();
			return;
		}

		if (transGradient == null || transBlack == null)
		{
			close();
			return;
		}

		var zoom = (camera != null) ? Math.max(camera.zoom, 0.001) : 1.0;
		var height:Float = FlxG.height * zoom;
		var targetPos:Float = transGradient.height + 50 * zoom;
		if(duration > 0)
			transGradient.y += (height + targetPos) * elapsed / duration;
		else
			transGradient.y = (targetPos) * elapsed;

		if(isTransIn)
			transBlack.y = transGradient.y + transGradient.height;
		else
			transBlack.y = transGradient.y - transBlack.height;

		if(transGradient.y >= targetPos)
		{
			close();
		}
	}

	function cleanupScript()
	{
		#if HSCRIPT_ALLOWED
		if (_script != null)
		{
			try
			{
				if (_script.exists('onClose')) _script.call('onClose', []);
				else if (_script.exists('onDestroy')) _script.call('onDestroy', []);
			}
			catch (_:Dynamic) {}
			try { _script.destroy(); } catch (_:Dynamic) {}
			_script = null;
		}
		#end
		if (members != null)
		{
			for (m in members)
			{
				if (m != null)
				{
					try { FlxTween.cancelTweensOf(m); } catch (_:Dynamic) {}
				}
			}
		}
	}

	// Don't delete this
	override function close()
	{
		if (_closed) return;
		_closed = true;
		cleanupScript();
		super.close();

		if(finishCallback != null)
		{
			finishCallback();
			finishCallback = null;
		}
	}

	override function destroy()
	{
		cleanupScript();
		super.destroy();
	}
}
