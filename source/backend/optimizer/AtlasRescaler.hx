package backend.optimizer;

import backend.optimizer.ModAssetScanner.CharDefRef;
import backend.optimizer.ModAssetScanner.PngAssetEntry;
import backend.optimizer.ModAssetScanner.StageObjRef;
import haxe.Json;
import sys.FileSystem;
import sys.io.File;

using StringTools;

class AtlasRescaler
{
	static inline function parseIntAttr(node:Xml, attr:String, defVal:Int = 0):Int
	{
		if (!node.exists(attr)) return defVal;
		var f:Float = Std.parseFloat(node.get(attr));
		return Math.isNaN(f) ? defVal : Math.round(f);
	}

	static inline function round4(v:Float):Float
		return Math.round(v * 10000.0) / 10000.0;

	public static function rescaleCharacterAtlas(
		entry:PngAssetEntry,
		scaleFactor:Float,
		maxColors:Int,
		maxMeanErr:Float = 6.2
	):{ok:Bool, origBytes:Int, newBytes:Int, replaced:Bool, rescaled:Bool, error:String}
	{
		if (entry == null || !entry.hasSparrowXml || entry.sparrowXmlPath == null || !FileSystem.exists(entry.sparrowXmlPath) || entry.charRefs.length == 0)
		{
			var r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, maxColors, null, false, maxMeanErr);
			return {ok: r.ok, origBytes: r.origBytes, newBytes: r.newBytes, replaced: r.replaced, rescaled: false, error: r.error};
		}

		var origXmlText:String = null;
		var xmlDoc:Xml = null;
		try
		{
			origXmlText = File.getContent(entry.sparrowXmlPath);
			xmlDoc = Xml.parse(origXmlText);
		}
		catch (e:Dynamic)
		{
			var r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, maxColors, null, false, maxMeanErr);
			return {ok: r.ok, origBytes: r.origBytes, newBytes: r.newBytes, replaced: r.replaced, rescaled: false, error: r.error};
		}

		var root:Xml = xmlDoc.firstElement();
		if (root == null)
		{
			var r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, maxColors, null, false, maxMeanErr);
			return {ok: r.ok, origBytes: r.origBytes, newBytes: r.newBytes, replaced: r.replaced, rescaled: false, error: r.error};
		}

		// safety guard: never rescale rotated Sparrow atlases
		for (node in root.elementsNamed('SubTexture'))
		{
			if (node.exists('rotated') && node.get('rotated').toLowerCase() == 'true')
			{
				var r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, maxColors, null, false, maxMeanErr);
				return {ok: r.ok, origBytes: r.origBytes, newBytes: r.newBytes, replaced: r.replaced, rescaled: false, error: r.error};
			}
		}

		var dstW = Std.int(Math.max(4, Math.round(entry.width * scaleFactor)));
		var dstH = Std.int(Math.max(4, Math.round(entry.height * scaleFactor)));
		var rectPairs:Array<Int> = [];
		var frameDimsByName:Array<{name:String, fw:Int, fh:Int}> = [];

		for (node in root.elementsNamed('SubTexture'))
		{
			var sx:Int = parseIntAttr(node, 'x', 0);
			var sy:Int = parseIntAttr(node, 'y', 0);
			var sw:Int = parseIntAttr(node, 'width', 0);
			var sh:Int = parseIntAttr(node, 'height', 0);
			if (sw <= 0 || sh <= 0) continue;

			var origFW:Int = node.exists('frameWidth') ? parseIntAttr(node, 'frameWidth', sw) : sw;
			var origFH:Int = node.exists('frameHeight') ? parseIntAttr(node, 'frameHeight', sh) : sh;
			var subName:String = node.exists('name') ? node.get('name') : '';
			if (subName.length > 0)
				frameDimsByName.push({name: subName, fw: origFW, fh: origFH});

			var dx = Std.int(Math.max(0, Math.min(dstW - 1, Math.floor(sx * scaleFactor))));
			var dy = Std.int(Math.max(0, Math.min(dstH - 1, Math.floor(sy * scaleFactor))));
			var dw = Std.int(Math.max(1, Math.min(dstW - dx, Math.round(sw * scaleFactor))));
			var dh = Std.int(Math.max(1, Math.min(dstH - dy, Math.round(sh * scaleFactor))));

			rectPairs.push(sx);
			rectPairs.push(sy);
			rectPairs.push(sw);
			rectPairs.push(sh);
			rectPairs.push(dx);
			rectPairs.push(dy);
			rectPairs.push(dw);
			rectPairs.push(dh);

			node.set('x', Std.string(dx));
			node.set('y', Std.string(dy));
			node.set('width', Std.string(dw));
			node.set('height', Std.string(dh));
			if (node.exists('frameX'))
				node.set('frameX', Std.string(Math.round(parseIntAttr(node, 'frameX', 0) * scaleFactor)));
			if (node.exists('frameY'))
				node.set('frameY', Std.string(Math.round(parseIntAttr(node, 'frameY', 0) * scaleFactor)));
			if (node.exists('frameWidth'))
				node.set('frameWidth', Std.string(Std.int(Math.max(1, Math.round(origFW * scaleFactor)))));
			if (node.exists('frameHeight'))
				node.set('frameHeight', Std.string(Std.int(Math.max(1, Math.round(origFH * scaleFactor)))));
		}

		if (rectPairs.length == 0)
		{
			var r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, maxColors, null, false, maxMeanErr);
			return {ok: r.ok, origBytes: r.origBytes, newBytes: r.newBytes, replaced: r.replaced, rescaled: false, error: r.error};
		}

		// pre-prepare all referencing character definition updates in memory before touching disk
		var pendingDefWrites:Array<{path:String, content:String}> = [];
		for (ref in entry.charRefs)
		{
			var updated:String = buildUpdatedCharDef(ref, scaleFactor, frameDimsByName);
			if (updated == null)
			{
				// any malformed/unsupported referencing def -> fall back to quantize-only
				var r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, maxColors, null, false, maxMeanErr);
				return {ok: r.ok, origBytes: r.origBytes, newBytes: r.newBytes, replaced: r.replaced, rescaled: false, error: r.error};
			}
			pendingDefWrites.push({path: ref.defPath, content: updated});
		}

		// execute native PNG per-rect downscale + indexed FastOctree quantization
		var pngRes = NativePngOptimizer.optimizePngFile(entry.path, dstW, dstH, maxColors, rectPairs, true, maxMeanErr);
		if (!pngRes.ok || !pngRes.replaced)
		{
			return {ok: pngRes.ok, origBytes: pngRes.origBytes, newBytes: pngRes.newBytes, replaced: false, rescaled: false, error: pngRes.error};
		}

		// commit paired XML + Character defs
		try
		{
			var newXml:String = xmlDoc.toString();
			File.saveContent(entry.sparrowXmlPath, newXml);
			for (w in pendingDefWrites)
				File.saveContent(w.path, w.content);
			return {ok: true, origBytes: pngRes.origBytes, newBytes: pngRes.newBytes, replaced: true, rescaled: true, error: null};
		}
		catch (e:Dynamic)
		{
			return {ok: false, origBytes: pngRes.origBytes, newBytes: pngRes.newBytes, replaced: true, rescaled: false, error: 'Metadata sync failed: $e'};
		}
	}

	static function lookupFrameDims(prefix:String, frameDims:Array<{name:String, fw:Int, fh:Int}>):Null<{fw:Int, fh:Int}>
	{
		if (prefix == null || prefix.length == 0) return null;
		for (fd in frameDims)
			if (fd.name.startsWith(prefix))
				return {fw: fd.fw, fh: fd.fh};
		return null;
	}

	static function buildUpdatedCharDef(ref:CharDefRef, k:Float, frameDims:Array<{name:String, fw:Int, fh:Int}>):Null<String>
	{
		try
		{
			if (!FileSystem.exists(ref.defPath)) return null;
			var raw = File.getContent(ref.defPath);
			if (ref.kind == 'psych_json')
			{
				var obj:Dynamic = tjson.TJSON.parse(raw);
				if (obj == null) return null;
				var oldScale:Float = (obj.scale != null) ? cast obj.scale : 1.0;
				obj.scale = round4(oldScale / k);

				// exact FlxSprite.drawComplex invariant for Psych Character.hx
				if (obj.animations != null && Std.isOfType(obj.animations, Array))
				{
					var anims:Array<Dynamic> = cast obj.animations;
					var frame0W:Int = frameDims.length > 0 ? frameDims[0].fw : 0;
					var frame0H:Int = frameDims.length > 0 ? frameDims[0].fh : 0;
					if (frame0W <= 0 || frame0H <= 0) return null;
					var dx = Math.round(0.5 * frame0W * (1.0 - k));
					var dy = Math.round(0.5 * frame0H * (1.0 - k));
					for (a in anims)
					{
						if (a == null) continue;
						if (a.offsets == null || !Std.isOfType(a.offsets, Array))
							a.offsets = [-dx, -dy];
						else
						{
							var offs:Array<Dynamic> = cast a.offsets;
							var ox:Float = offs.length > 0 ? cast offs[0] : 0;
							var oy:Float = offs.length > 1 ? cast offs[1] : 0;
							a.offsets = [Math.round(ox - dx), Math.round(oy - dy)];
						}
					}
				}
				return Json.stringify(obj, '\t');
			}
			// V-Slice JSON and Codename XML use different origin/scale offsets, fall back to 8-bit quantization
			return null;
		}
		catch (_:Dynamic) {}
		return null;
	}

	public static function rescaleStageJsonImage(
		entry:PngAssetEntry,
		scaleFactor:Float,
		maxColors:Int,
		maxMeanErr:Float = 6.2
	):{ok:Bool, origBytes:Int, newBytes:Int, replaced:Bool, rescaled:Bool, error:String}
	{
		if (entry == null || entry.stageRefs.length == 0 || entry.hasSparrowXml)
		{
			var r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, maxColors, null, false, maxMeanErr);
			return {ok: r.ok, origBytes: r.origBytes, newBytes: r.newBytes, replaced: r.replaced, rescaled: false, error: r.error};
		}

		// group refs by stage JSON file so each JSON is rewritten once
		var byStageFile:Map<String, Array<String>> = new Map();
		for (sr in entry.stageRefs)
		{
			if (!byStageFile.exists(sr.defPath)) byStageFile.set(sr.defPath, []);
			if (!byStageFile.get(sr.defPath).contains(sr.imageKey))
				byStageFile.get(sr.defPath).push(sr.imageKey);
		}

		var pendingWrites:Array<{path:String, content:String}> = [];
		for (stagePath => keys in byStageFile)
		{
			try
			{
				var obj:Dynamic = tjson.TJSON.parse(File.getContent(stagePath));
				if (obj == null || obj.objects == null || !Std.isOfType(obj.objects, Array))
					return fallbackQuantize(entry, maxColors, maxMeanErr);
				var objs:Array<Dynamic> = cast obj.objects;
				for (stObj in objs)
				{
					if (stObj == null || stObj.image == null || !keys.contains(Std.string(stObj.image))) continue;
					var sx = 1.0;
					var sy = 1.0;
					if (stObj.scale != null && Std.isOfType(stObj.scale, Array))
					{
						var sc:Array<Dynamic> = cast stObj.scale;
						if (sc.length >= 2) { sx = cast sc[0]; sy = cast sc[1]; }
					}
					stObj.scale = [round4(sx / scaleFactor), round4(sy / scaleFactor)];
				}
				pendingWrites.push({path: stagePath, content: Json.stringify(obj, '\t')});
			}
			catch (_:Dynamic)
			{
				return fallbackQuantize(entry, maxColors, maxMeanErr);
			}
		}

		var dstW = Std.int(Math.max(4, Math.round(entry.width * scaleFactor)));
		var dstH = Std.int(Math.max(4, Math.round(entry.height * scaleFactor)));
		var pngRes = NativePngOptimizer.optimizePngFile(entry.path, dstW, dstH, maxColors, null, true, maxMeanErr);
		if (!pngRes.ok || !pngRes.replaced)
			return {ok: pngRes.ok, origBytes: pngRes.origBytes, newBytes: pngRes.newBytes, replaced: false, rescaled: false, error: pngRes.error};

		for (w in pendingWrites)
			File.saveContent(w.path, w.content);

		return {ok: true, origBytes: pngRes.origBytes, newBytes: pngRes.newBytes, replaced: true, rescaled: true, error: null};
	}

	static function fallbackQuantize(entry:PngAssetEntry, maxColors:Int, maxMeanErr:Float = 6.2)
	{
		var r = NativePngOptimizer.optimizePngFile(entry.path, 0, 0, maxColors, null, false, maxMeanErr);
		return {ok: r.ok, origBytes: r.origBytes, newBytes: r.newBytes, replaced: r.replaced, rescaled: false, error: r.error};
	}
}
