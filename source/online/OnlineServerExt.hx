package online;

import flixel.group.FlxGroup.FlxTypedGroup;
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
		cardGroup:FlxTypedGroup<FlxBasic>,
		mx:Float,
		my:Float,
		mw:Float,
		cam:FlxCamera,
		openSub:MusicBeatSubstate->Void,
		closeParent:Void->Void
	):Void {}

	public static function attachAccountSettingRows(
		bodyGroup:FlxTypedGroup<FlxBasic>,
		mx:Float,
		mw:Float,
		curY:Float,
		innerW:Float,
		cam:FlxCamera
	):Float
	{
		return curY;
	}

	public static function attachRoomListExtraButton(
		listGroup:FlxTypedGroup<FlxSprite>,
		rx:Float,
		ry:Float,
		rowW:Float,
		rowH:Float,
		joinW:Float,
		roomId:String,
		clip:FlxRect,
		cam:FlxCamera,
		openSub:MusicBeatSubstate->Void,
		?btnList:Array<Dynamic> = null
	):Float
	{
		return 0;
	}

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
		return null;
	}

	public static function onNetMetric(ev:String, ?opts:Dynamic) {}

	public static function onTransferDiag(kind:String, summary:String, details:String) {}

	public static function onEngineDiag(kind:String, summary:String, details:String) {}
}
