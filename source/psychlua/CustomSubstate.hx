package psychlua;

import flixel.FlxObject;

class CustomSubstate extends MusicBeatSubstate
{
	public static var name:String = 'unnamed';
	public static var instance:CustomSubstate;

	#if LUA_ALLOWED
	public static function implement(funk:FunkinLua)
	{
		var lua = funk.lua;
		Lua_helper.add_callback(lua, "openCustomSubstate", openCustomSubstate);
		Lua_helper.add_callback(lua, "closeCustomSubstate", closeCustomSubstate);
		Lua_helper.add_callback(lua, "insertToCustomSubstate", insertToCustomSubstate);
	}
	#end
	
	public static function openCustomSubstate(name:String, ?pauseGame:Bool = false)
	{
		if (PlayState.instance != null && PlayState.instance.isOnlineMatch())
		{
			var lowName:String = name != null ? name.toLowerCase() : '';
			var isBlockedOnlineSubstate = pauseGame
				|| lowName.indexOf('pause') >= 0
				|| lowName.indexOf('gameover') >= 0
				|| lowName.indexOf('game_over') >= 0
				|| lowName.indexOf('death') >= 0
				|| lowName.indexOf('dead') >= 0
				|| lowName.indexOf('fail') >= 0
				|| lowName.indexOf('lose') >= 0
				|| lowName.indexOf('retry') >= 0
				|| lowName.indexOf('exit') >= 0
				|| lowName.indexOf('quit') >= 0;
			if (isBlockedOnlineSubstate)
			{
				trace('[Online] Blocked mod custom substate during match: $name');
				return;
			}
		}
		if(pauseGame)
		{
			FlxG.camera.followLerp = 0;
			PlayState.instance.persistentUpdate = false;
			PlayState.instance.persistentDraw = true;
			PlayState.instance.paused = true;
			if(FlxG.sound.music != null) {
				FlxG.sound.music.pause();
				PlayState.instance.vocals.pause();
			}
		}
		PlayState.instance.openSubState(new CustomSubstate(name));
	}

	public static function closeCustomSubstate()
	{
		if(instance != null)
		{
			#if mobile
			if (instance.touchPad != null)
				instance.touchPad.deactivate();
			#end
			PlayState.instance.closeSubState();
			return true;
		}
		return false;
	}

	public static function insertToCustomSubstate(tag:String, ?pos:Int = -1)
	{
		if(instance != null)
		{
			var tagObject:FlxObject = cast (MusicBeatState.getVariables().get(tag), FlxObject);

			if(tagObject != null)
			{
				// bind sprites without an explicit camera to CustomSubstate's camera
				// so screenCenter, hit-testing, and FullscreenEdgeMirrors resolve camOther instead of default camGame
				@:privateAccess
				if ((tagObject._cameras == null || tagObject._cameras.length == 0)
					&& instance.cameras != null && instance.cameras.length > 0)
				{
					tagObject.cameras = instance.cameras.copy();
				}
				if(pos < 0) instance.add(tagObject);
				else instance.insert(pos, tagObject);
				return true;
			}
		}
		return false;
	}

	override function create()
	{
		instance = this;
		PlayState.instance.setOnHScript('customSubstate', instance);

PlayState.instance.callOnScripts('onCustomSubstateCreate', [name]);
		super.create();
		PlayState.instance.callOnScripts('onCustomSubstateCreatePost', [name]);

		#if mobile
		if (touchPad != null)
		{
			if (PlayState.instance != null && PlayState.instance.camMobile != null)
				touchPad.cameras = [PlayState.instance.camMobile];
			remove(touchPad, true);
			add(touchPad);
		}
		#end
		if (PlayState.instance != null)
			PlayState.instance.syncEdgeMirrorsForSubState(this.members);
	}
	
	public function new(name:String)
	{
		CustomSubstate.name = name;
		PlayState.instance.setOnHScript('customSubstateName', name);
		super();
		// Render Lua custom substates (e.g. wii pause menu) on centered 1280x720 camOther when available
		// so hardcoded 1280x720 coordinates, FlxG.mouse.overlaps(..., camOther), and FullscreenEdgeMirrors align on 20:9
		if (PlayState.instance != null && PlayState.instance.camOther != null)
			cameras = [PlayState.instance.camOther];
		else
			cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];
	}
	
	override function update(elapsed:Float)
	{
		#if mobile
		if (touchPad != null)
			touchPad.pollTouch(true);
		#end
		PlayState.instance.callOnScripts('onCustomSubstateUpdate', [name, elapsed]);
		super.update(elapsed);
		PlayState.instance.callOnScripts('onCustomSubstateUpdatePost', [name, elapsed]);
		if (PlayState.instance != null)
		{
			if (Std.isOfType(PlayState.instance.camOther, backend.WidescreenUtil.WideHudCamera))
				cast(PlayState.instance.camOther, backend.WidescreenUtil.WideHudCamera).ensureWideCentered();
			PlayState.instance.syncEdgeMirrorsForSubState(this.members);
		}
	}

	override function destroy()
	{
		#if mobile
		if (touchPad != null)
			touchPad.deactivate();
		#end
		PlayState.instance.callOnScripts('onCustomSubstateDestroy', [name]);
		if (PlayState.instance != null)
			PlayState.instance.syncEdgeMirrorsForSubState(null);
		instance = null;
		name = 'unnamed';

		PlayState.instance.setOnHScript('customSubstate', null);
		PlayState.instance.setOnHScript('customSubstateName', name);
		super.destroy();
	}
}
