package online;

import backend.MusicBeatSubstate;
import flixel.FlxCamera;
import flixel.group.FlxGroup;

class OnlineServerExt
{
	public static function computeClientSig(ver:String, commitShort:String, srcHash:String, plat:String):String
	{
		return '';
	}

	public static inline function hasRoomRowExtra():Bool
	{
		return false;
	}

	public static function resetSession(notify:Bool = false) {}

	public static function handleServerMessage(t:String, msg:Dynamic):Bool
	{
		return false;
	}

	public static function setOnExtUpdated(cb:Void->Void):Void->Void
	{
		return null;
	}

	public static function restoreOnExtUpdated(prev:Void->Void) {}

	public static function attachAuthHeaderControls(
		openSub:MusicBeatSubstate->Void,
		pauseUpdate:Void->Void,
		grp:FlxGroup,
		mx:Float,
		mw:Float,
		my:Float,
		cam:FlxCamera
	) {}

	public static function attachAccountSettingRows(
		grp:FlxGroup,
		mx:Float,
		mw:Float,
		curY:Float,
		innerW:Int,
		cam:FlxCamera
	):Float
	{
		return curY;
	}

	public static function attachRoomListExtraButton(
		openSub:MusicBeatSubstate->Void,
		pauseUpdate:Void->Void,
		notify:String->Int->Void,
		hasOpenSub:Void->Bool,
		grp:FlxGroup,
		roomId:String,
		roomTitle:String,
		hostName:String,
		playersLbl:String,
		btnX:Float,
		ry:Float,
		btnW:Int,
		cam:FlxCamera
	) {}

	public static function getExtraEditorLabel():String
	{
		return null;
	}

	public static function tryOpenExtraEditor(selectedLabel:String, openSub:MusicBeatSubstate->Void, pauseUpdate:Void->Void):Bool
	{
		return false;
	}

	public static function resolveAvatarPath(u:String, h:String, pending:Bool):String
	{
		return '/api/avatar/' + StringTools.urlEncode(u) + '?v=' + StringTools.urlEncode(h);
	}

	public static function onNetMetric(ev:String, ?opts:Dynamic) {}

	public static function onTransferDiag(kind:String, summary:String, details:String) {}

	public static function onEngineDiag(kind:String, summary:String, details:String) {}

	public static function onLobbyKeyChar(ch:String, notify:String->Int->Void, onUpdated:Void->Void):Bool
	{
		return false;
	}
}
