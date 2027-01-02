package online;

import flixel.group.FlxGroup;
import flixel.FlxCamera;
import flixel.FlxBasic;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.math.FlxRect;

typedef OnlineUiCfgItem = {
	var id:String;
	var label:String;
	var desc:String;
	var val:Bool;
}

typedef OnlineUiSlot = {
	var id:String;
	var label:String;
	var btnLabel:String;
	var title:String;
}

typedef OnlineUiRowAction = {
	var id:String;
	var label:String;
	var confirm:String;
}

/**
 * Neutral public stub for server-driven extension UI hooks.
 * Self-hosted servers can extend this class locally if desired.
 */
class OnlineServerExt
{
	public static var srvCfg(default, null):Array<OnlineUiCfgItem> = [];
	public static var srvSlot(default, null):Null<OnlineUiSlot> = null;
	public static var srvRowAction(default, null):Null<OnlineUiRowAction> = null;
	public static var srvViewData(default, null):Dynamic = null;
	public static var onUiSyncUpdated:Void->Void = null;
	public static var onUiViewUpdated:Dynamic->Void = null;

	public static function computeClientSig(ver:String, commitShort:String, srcHash:String, plat:String):String
	{
		return '';
	}

	public static inline function hasRoomRowExtra():Bool
	{
		return false;
	}

	public static function resetSession(notify:Bool = false)
	{
		srvCfg = [];
		srvSlot = null;
		srvRowAction = null;
		srvViewData = null;
		if (notify && onUiSyncUpdated != null) onUiSyncUpdated();
	}

	public static function sendUiCfg(id:String, val:Bool) {}

	public static function requestUiView(tab:String = '', query:String = '') {}

	public static function sendUiAct(act:String, ref:String = '', input:String = '', tab:String = '', query:String = '') {}

	public static function openServerView(tab:String = '', ?openSub:MusicBeatSubstate->Void = null) {}

	public static function handleServerMessage(t:String, msg:Dynamic):Bool
	{
		return false;
	}

	public static function setOnExtUpdated(cb:Void->Void):Void->Void
	{
		var prev = onUiSyncUpdated;
		onUiSyncUpdated = cb;
		return prev;
	}

	public static function restoreOnExtUpdated(prev:Void->Void)
	{
		onUiSyncUpdated = prev;
	}

	public static function attachAuthHeaderControls(
		openSub:MusicBeatSubstate->Void,
		pauseUpdate:Void->Void,
		grp:FlxGroup,
		mx:Float,
		mw:Float,
		my:Float,
		cam:FlxCamera
	):Void {}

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
	):Void {}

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
		if (pending)
			return '/api/avatar/' + StringTools.urlEncode(u) + '?pending=1&token=' + StringTools.urlEncode(backend.ClientPrefs.data.onlineAuthToken != null ? backend.ClientPrefs.data.onlineAuthToken : '') + '&v=' + StringTools.urlEncode(h);
		return '/api/avatar/' + StringTools.urlEncode(u) + '?v=' + StringTools.urlEncode(h);
	}

	public static function onNetMetric(ev:String, ?opts:Dynamic) {}

	public static function onTransferDiag(kind:String, summary:String, details:String) {}

	public static function onEngineDiag(kind:String, summary:String, details:String) {}
}
