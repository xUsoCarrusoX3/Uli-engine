package substates;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.addons.transition.FlxTransitionableState;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.math.FlxMath;
import flixel.util.FlxTimer;
import flixel.util.FlxTimer.FlxTimerManager;
import backend.MusicBeatState;
import backend.MusicBeatSubstate;

typedef PendingStickerData = {
	path:String,
	?diskPath:String,
	x:Float,
	y:Float,
	angle:Float,
	scale:Float,
	timing:Float
};

typedef StickerEntry = {
	key:String,
	diskPath:String
};

class StickerTransitionSubState extends MusicBeatSubstate
{
	public static var pendingOutStickers:Array<PendingStickerData> = null;

	var camStickers:FlxCamera = null;
	var grpStickers:FlxTypedGroup<FlxSprite> = null;
	var stickerTimerMgr:FlxTimerManager = null;
	var activeTimers:Array<FlxTimer> = [];
	var targetFactory:Void->FlxState = null;
	var _initEntries:Array<StickerEntry> = null;
	var _initOutStickers:Array<PendingStickerData> = null;
	var _diskGfxCache:Map<String, flixel.graphics.FlxGraphic> = new Map();
	var _ownedDiskGraphics:Array<flixel.graphics.FlxGraphic> = [];
	var switchingState:Bool = false;
	var _destroyed:Bool = false;

	public static function tryStartTransition(parentState:FlxState, targetStateFactory:Void->FlxState):Bool
	{
		if (parentState == null || targetStateFactory == null) return false;
		if (!backend.VSliceModCompat.isActive()) return false;
		if (Std.isOfType(parentState, states.PlayState) && !cast(parentState, states.PlayState).isVSliceSession())
			return false;
		var entries:Array<StickerEntry> = backend.VSliceModCompat.getActiveStickerEntries();
		if (entries == null || entries.length == 0) return false;

		parentState.openSubState(new StickerTransitionSubState(entries, targetStateFactory, null));
		return true;
	}

	public static function tryPlayExitOn(state:FlxState)
	{
		if (state == null || pendingOutStickers == null || pendingOutStickers.length == 0)
			return;
		var data:Array<PendingStickerData> = pendingOutStickers;
		pendingOutStickers = null;
		state.openSubState(new StickerTransitionSubState(null, null, data));
	}

	public function new(?stickerEntries:Array<StickerEntry>, ?targetStateFactory:Void->FlxState, ?outStickers:Array<PendingStickerData>)
	{
		super();
		this.targetFactory = targetStateFactory;
		this._initEntries = stickerEntries;
		this._initOutStickers = outStickers;
		this.stickerTimerMgr = new FlxTimerManager();
	}

	override public function create()
	{
		super.create();

		camStickers = new FlxCamera();
		camStickers.bgColor = 0x00000000;
		FlxG.cameras.add(camStickers, false);

		grpStickers = new FlxTypedGroup<FlxSprite>();
		grpStickers.cameras = [camStickers];
		add(grpStickers);

		if (_initOutStickers != null && _initOutStickers.length > 0)
			degenStickers(_initOutStickers);
		else if (_initEntries != null && _initEntries.length > 0)
			regenStickers(_initEntries);
		else
			close();
	}

	function loadStickerGraphic(key:String, ?diskPath:String):flixel.graphics.FlxGraphic
	{
		#if sys
		if (diskPath != null && diskPath.length > 0)
		{
			if (_diskGfxCache.exists(diskPath))
			{
				var cached = _diskGfxCache.get(diskPath);
				if (cached != null && !cached.isDestroyed) return cached;
			}
			if (sys.FileSystem.exists(diskPath))
			{
				try
				{
					var bmp = openfl.display.BitmapData.fromFile(diskPath);
					if (bmp != null)
					{
						var gfx = flixel.graphics.FlxGraphic.fromBitmapData(bmp, false, 'vslice_sticker::' + diskPath, false);
						if (gfx != null)
						{
							gfx.persist = false;
							gfx.destroyOnNoUse = false;
							_diskGfxCache.set(diskPath, gfx);
							_ownedDiskGraphics.push(gfx);
							return gfx;
						}
						bmp.dispose();
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		if (key != null && key.length > 0)
			return Paths.image(key);
		return null;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!_destroyed && stickerTimerMgr != null)
			stickerTimerMgr.update(elapsed);
	}

	static final VSLICE_STICKER_SOUNDS:Array<String> = [
		'stickersounds/keys/keyClick1',
		'stickersounds/keys/keyClick2',
		'stickersounds/keys/keyClick3',
		'stickersounds/keys/keyClick4',
		'stickersounds/keys/keyClick5',
		'stickersounds/keys/keyClick7',
		'stickersounds/keys/keyClick8',
		'stickersounds/keys/keyClick9'
	];

	function playStickerPopSound()
	{
		try
		{
			var key:String = VSLICE_STICKER_SOUNDS[FlxG.random.int(0, VSLICE_STICKER_SOUNDS.length - 1)];
			var snd = Paths.sound(key);
			if (snd == null) snd = Paths.sound('scrollMenu');
			if (snd != null) FlxG.sound.play(snd, 0.85);
		}
		catch (_:Dynamic) {}
	}

	function regenStickers(pool:Array<StickerEntry>)
	{
		var entries:Array<{spr:FlxSprite, path:String, diskPath:String, timing:Float}> = [];
		var xPos:Float = -100;
		var yPos:Float = -100;
		var guard = 0;

		while (xPos <= FlxG.width && guard < 180)
		{
			guard++;
			var p:StickerEntry = pool[FlxG.random.int(0, pool.length - 1)];
			var gfx = loadStickerGraphic(p.key, p.diskPath);
			if (gfx == null) continue;
			var sticky = new FlxSprite(xPos, yPos).loadGraphic(gfx);
			sticky.antialiasing = backend.ClientPrefs.data.antialiasing;
			sticky.scrollFactor.set();
			sticky.cameras = [camStickers];
			sticky.visible = false;
			sticky.angle = FlxG.random.int(-60, 70);
			entries.push({spr: sticky, path: p.key, diskPath: p.diskPath, timing: 0});

			var stepX = Math.max(80, sticky.frameWidth * 0.5);
			xPos += stepX;
			if (xPos >= FlxG.width)
			{
				if (yPos <= FlxG.height)
				{
					xPos = -100;
					yPos += FlxG.random.float(70, 120);
				}
			}
		}

		FlxG.random.shuffle(entries);

		var lastEntry:StickerEntry = pool[FlxG.random.int(0, pool.length - 1)];
		var lastGfx = loadStickerGraphic(lastEntry.key, lastEntry.diskPath);
		if (lastGfx != null)
		{
			var lastSticker = new FlxSprite().loadGraphic(lastGfx);
			lastSticker.antialiasing = backend.ClientPrefs.data.antialiasing;
			lastSticker.scrollFactor.set();
			lastSticker.cameras = [camStickers];
			lastSticker.visible = false;
			lastSticker.updateHitbox();
			lastSticker.angle = 0;
			lastSticker.x = (FlxG.width - lastSticker.width) * 0.5;
			lastSticker.y = (FlxG.height - lastSticker.height) * 0.5;
			entries.push({spr: lastSticker, path: lastEntry.key, diskPath: lastEntry.diskPath, timing: 0});
		}

		// add to grpStickers after shuffle so draw z-order matches pop-in order 1:1 (exact V-Slice behavior)
		for (e in entries)
			grpStickers.add(e.spr);

		if (entries.length == 0)
		{
			switchToTarget();
			return;
		}

		var savedOut:Array<PendingStickerData> = [];
		for (ind in 0...entries.length)
		{
			var e = entries[ind];
			e.timing = FlxMath.remapToRange(ind, 0, entries.length, 0, 0.85);
			var targetScale:Float = FlxG.random.float(0.97, 1.02);
			savedOut.push({
				path: e.path,
				diskPath: e.diskPath,
				x: e.spr.x,
				y: e.spr.y,
				angle: e.spr.angle,
				scale: targetScale,
				timing: e.timing
			});

			var isLast = (ind == entries.length - 1);
			var t1 = new FlxTimer(stickerTimerMgr).start(e.timing, function(_)
			{
				if (_destroyed || e.spr == null || !e.spr.exists) return;
				e.spr.visible = true;
				playStickerPopSound();

				var frameDelay:Int = isLast ? 2 : FlxG.random.int(0, 2);
				var t2 = new FlxTimer(stickerTimerMgr).start((1.0 / 24.0) * frameDelay, function(_)
				{
					if (_destroyed) return;
					if (e.spr != null && e.spr.exists && e.spr.scale != null)
						e.spr.scale.set(targetScale, targetScale);
					if (isLast)
					{
						pendingOutStickers = savedOut;
						switchToTarget();
					}
				});
				if (activeTimers != null) activeTimers.push(t2);
			});
			activeTimers.push(t1);
		}
	}

	function degenStickers(outList:Array<PendingStickerData>)
	{
		var sprites:Array<FlxSprite> = [];
		for (item in outList)
		{
			var gfx = loadStickerGraphic(item.path, item.diskPath);
			if (gfx == null) continue;
			var spr = new FlxSprite(item.x, item.y).loadGraphic(gfx);
			spr.antialiasing = backend.ClientPrefs.data.antialiasing;
			spr.scrollFactor.set();
			spr.cameras = [camStickers];
			spr.angle = item.angle;
			spr.scale.set(item.scale, item.scale);
			spr.visible = true;
			grpStickers.add(spr);
			sprites.push(spr);
		}

		if (sprites.length == 0)
		{
			close();
			return;
		}

		for (ind in 0...sprites.length)
		{
			var spr:FlxSprite = sprites[ind];
			var timing:Float = (ind < outList.length) ? outList[ind].timing : (ind / sprites.length) * 0.75;
			var isLast = (ind == sprites.length - 1);
			var t = new FlxTimer(stickerTimerMgr).start(timing, function(_)
			{
				if (_destroyed) return;
				if (spr != null && spr.exists) spr.visible = false;
				playStickerPopSound();
				if (isLast)
					close();
			});
			activeTimers.push(t);
		}
	}

	function switchToTarget()
	{
		if (switchingState || _destroyed) return;
		switchingState = true;
		for (t in activeTimers)
			if (t != null) t.cancel();
		activeTimers = [];
		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		if (targetFactory != null)
		{
			var nextState:FlxState = targetFactory();
			if (nextState != null)
				MusicBeatState.switchState(nextState);
		}
	}

	override public function destroy()
	{
		if (_destroyed) return;
		_destroyed = true;
		if (activeTimers != null)
		{
			for (t in activeTimers)
				if (t != null) t.cancel();
			activeTimers = [];
		}
		if (stickerTimerMgr != null)
		{
			try { stickerTimerMgr.clear(); stickerTimerMgr.destroy(); } catch (_:Dynamic) {}
			stickerTimerMgr = null;
		}

		var camToRemove:FlxCamera = camStickers;
		camStickers = null;
		super.destroy();
		if (camToRemove != null && FlxG.cameras != null)
		{
			try { FlxG.cameras.remove(camToRemove, true); } catch (_:Dynamic) {}
		}
		for (g in _ownedDiskGraphics)
		{
			if (g != null && !g.isDestroyed)
				try { Paths.destroyGraphic(g); } catch (_:Dynamic) {}
		}
		_ownedDiskGraphics = [];
		_diskGfxCache.clear();
	}
}
