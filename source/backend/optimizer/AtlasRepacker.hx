package backend.optimizer;

import backend.optimizer.ModAssetScanner.CharDefRef;
import backend.optimizer.ModAssetScanner.PngAssetEntry;
import haxe.Json;
import haxe.io.Bytes;
import lime.graphics.Image;
import sys.FileSystem;
import sys.io.File;

using StringTools;

typedef RepackResult = {
	var ok:Bool;
	var origBytes:Int;
	var newBytes:Int;
	var replaced:Bool;
	var repacked:Bool;
	var rescaled:Bool;
	var origW:Int;
	var origH:Int;
	var newW:Int;
	var newH:Int;
	var dupesMerged:Int;
	var prunedFrames:Int;
	var error:String;
}

private typedef FrameInfo = {
	var node:Xml;
	var name:String;
	var sx:Int;
	var sy:Int;
	var sw:Int;
	var sh:Int;
	var cropX:Int;
	var cropY:Int;
	var tw:Int;
	var th:Int;
	var isEmpty:Bool;
	var needsFrameAttrs:Bool;
	var newFrameX:Int;
	var newFrameY:Int;
	var newFrameW:Int;
	var newFrameH:Int;
	var uniqueId:Int;
}

private typedef UniqueRect = {
	var id:Int;
	var cropX:Int;
	var cropY:Int;
	var w:Int;
	var h:Int;
	var rw:Int;
	var rh:Int;
	var isEmpty:Bool;
	var outX:Int;
	var outY:Int;
}

class AtlasRepacker
{
	private static inline final GUTTER:Int = 2;
	private static inline final TARGET_SHEET_PX:Float = 1664.0 * 1664.0; // ~11 MB RGBA budget per sheet in extreme mode
	private static inline final MIN_EXTREME_SCALE_K:Float = 0.36;        // keeps characters sharp at 720p/1080p
	private static inline final MAX_FRAME_RENDER_PX:Float = 680.0;       // caps 4K-drawn frames (e.g. 1200x1200)

	static inline function getMaxInputAtlasDim():Int
	{
		#if mobile
		if (mobile.StorageUtil.isUltraLowRamDevice()) return 2048;
		return mobile.StorageUtil.isLowRamDevice() ? 4096 : 8192;
		#else
		return 16384;
		#end
	}

	public static function canSafelyRepack(entry:PngAssetEntry):Bool
	{
		if (entry == null || !entry.hasSparrowXml || entry.sparrowXmlPath == null) return false;
		if (entry.isAnimateAtlas || entry.role == PROTECTED) return false;
		var maxIn:Int = getMaxInputAtlasDim();
		if (entry.width <= 0 || entry.height <= 0 || entry.width > maxIn || entry.height > maxIn) return false;
		if ((1.0 * entry.width * entry.height) > 134217728.0) return false;
		if ((1.0 * entry.width * entry.height) < 262144.0) return false;
		var relLow:String = (entry.relPath != null) ? entry.relPath.toLowerCase() : '';
		if (ModAssetScanner.isNoteOrUiSpriteRel(relLow)) return false;
		if (relLow.contains('fonts/') || relLow.contains('icons/') || relLow.contains('alphabet')) return false;
		return FileSystem.exists(entry.path) && FileSystem.exists(entry.sparrowXmlPath);
	}

	static function hasSiblingXmlSharingPng(pngPath:String, xmlPath:String):Bool
	{
		try
		{
			var normPng = pngPath.replace('\\', '/');
			var normXml = xmlPath.replace('\\', '/');
			var slash:Int = normPng.lastIndexOf('/');
			if (slash <= 0) return false;
			var dir = normPng.substr(0, slash);
			var pngBase = normPng.substr(slash + 1).toLowerCase();
			var xmlBase = normXml.substr(normXml.lastIndexOf('/') + 1).toLowerCase();

			for (name in FileSystem.readDirectory(dir))
			{
				var low = name.toLowerCase();
				if (!low.endsWith('.xml') || low == xmlBase) continue;
				var full = '$dir/$name';
				if (FileSystem.isDirectory(full)) continue;
				try
				{
					var inp = File.read(full, false);
					var head:String = inp.readString(Std.int(Math.min(512, FileSystem.stat(full).size)));
					inp.close();
					if (head.toLowerCase().indexOf(pngBase) >= 0)
						return true;
				}
				catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		return false;
	}

	static inline function parseIntAttr(node:Xml, attr:String, defVal:Int = 0):Int
	{
		if (!node.exists(attr)) return defVal;
		var f:Float = Std.parseFloat(node.get(attr));
		return Math.isNaN(f) ? defVal : Math.round(f);
	}

	static inline function ceilAlign(v:Int, align:Int = 16):Int
	{
		return ((v + align - 1) & ~(align - 1));
	}

	static inline function round4(v:Float):Float
		return Math.round(v * 10000.0) / 10000.0;

	static function stripDigitsSuffix(name:String):String
	{
		if (name == null) return '';
		var i:Int = name.length;
		while (i > 0)
		{
			var c:Int = name.fastCodeAt(i - 1);
			if (c >= '0'.code && c <= '9'.code) i--;
			else break;
		}
		return name.substr(0, i);
	}

	public static function repackSparrowAtlas(
		entry:PngAssetEntry,
		maxColors:Int = 256,
		maxMeanErr:Float = 6.2,
		zlibLevel:Int = 7,
		allowExtremeRam:Bool = false
	):RepackResult
	{
		var origBytes:Int = FileSystem.exists(entry.path) ? FileSystem.stat(entry.path).size : entry.sizeBytes;
		var noop = function(?err:String):RepackResult return {
			ok: err == null,
			origBytes: origBytes,
			newBytes: origBytes,
			replaced: false,
			repacked: false,
			rescaled: false,
			origW: entry.width,
			origH: entry.height,
			newW: entry.width,
			newH: entry.height,
			dupesMerged: 0,
			prunedFrames: 0,
			error: err
		};

		if (!canSafelyRepack(entry))
			return noop();

		if (hasSiblingXmlSharingPng(entry.path, entry.sparrowXmlPath))
			return noop();

		var xmlText:String;
		var xmlDoc:Xml;
		try
		{
			xmlText = File.getContent(entry.sparrowXmlPath);
			xmlDoc = Xml.parse(xmlText);
		}
		catch (_:Dynamic)
		{
			return noop();
		}

		var root:Xml = xmlDoc.firstElement();
		if (root == null || root.nodeName != 'TextureAtlas')
			return noop();

		var allSubNodes:Array<Xml> = [];
		var hasRotated = false;
		for (child in root.elementsNamed('SubTexture'))
		{
			allSubNodes.push(child);
			if (!hasRotated && child.exists('rotated') && child.get('rotated').toLowerCase() == 'true')
				hasRotated = true;
		}
		if (allSubNodes.length == 0)
			return noop();

		var allPsychChars:Bool = (entry.role == CHARACTER && entry.charRefs != null && entry.charRefs.length > 0 && !entry.scriptReferenced && !hasRotated);
		var isPixelChar = false;
		var usedPrefixes:Array<String> = [];
		var maxCharScale = 1.0;
		var parsedCharDefs:Array<{ref:CharDefRef, obj:Dynamic}> = [];

		if (allPsychChars)
		{
			for (cr in entry.charRefs)
			{
				if (cr.kind != 'psych_json') { allPsychChars = false; break; }
				if (cr.isPixel) isPixelChar = true;
				try
				{
					if (!FileSystem.exists(cr.defPath)) { allPsychChars = false; break; }
					var obj:Dynamic = tjson.TJSON.parse(File.getContent(cr.defPath));
					if (obj == null) { allPsychChars = false; break; }
					parsedCharDefs.push({ref: cr, obj: obj});
					var sc:Float = (obj.scale != null) ? cast obj.scale : 1.0;
					if (sc > maxCharScale) maxCharScale = sc;
					if (obj.animations != null && Std.isOfType(obj.animations, Array))
					{
						var anims:Array<Dynamic> = cast obj.animations;
						for (a in anims)
						{
							if (a != null && a.name != null)
							{
								var pref = Std.string(a.name);
								if (pref.length > 0 && !usedPrefixes.contains(pref))
									usedPrefixes.push(pref);
							}
						}
					}
				}
				catch (_:Dynamic)
				{
					allPsychChars = false;
					break;
				}
			}
		}

		var firstSub:Xml = allSubNodes[0];
		var origF0W = Std.int(Math.max(1, firstSub.exists('frameWidth') ? parseIntAttr(firstSub, 'frameWidth', parseIntAttr(firstSub, 'width', 1)) : parseIntAttr(firstSub, 'width', 1)));
		var origF0H = Std.int(Math.max(1, firstSub.exists('frameHeight') ? parseIntAttr(firstSub, 'frameHeight', parseIntAttr(firstSub, 'height', 1)) : parseIntAttr(firstSub, 'height', 1)));

		// unused animation pruning (lossless - only drops prefixes never referenced by any char JSON)
		var keptSubNodes:Array<Xml> = [];
		var removedSubNodes:Array<Xml> = [];
		var firstSubKept = true;
		if (allPsychChars && usedPrefixes.length > 0)
		{
			for (idx in 0...allSubNodes.length)
			{
				var node = allSubNodes[idx];
				var nm:String = node.exists('name') ? node.get('name') : '';
				var isUsed = false;
				for (pref in usedPrefixes)
				{
					if (nm.startsWith(pref)) { isUsed = true; break; }
				}
				if (isUsed)
					keptSubNodes.push(node);
				else
				{
					if (idx == 0) firstSubKept = false;
					removedSubNodes.push(node);
				}
			}
			if (keptSubNodes.length == 0)
			{
				keptSubNodes = allSubNodes;
				removedSubNodes = [];
				firstSubKept = true;
			}
		}
		else
		{
			keptSubNodes = allSubNodes;
		}

		var img:Image = null;
		try
		{
			img = NativePngOptimizer.loadLimeImageFromFile(entry.path);
		}
		catch (_:Dynamic)
		{
			return noop();
		}
		if (img == null || img.buffer == null || img.buffer.data == null || img.width <= 0 || img.height <= 0)
			return noop();
		if (img.format != lime.graphics.PixelFormat.RGBA32)
			img.format = lime.graphics.PixelFormat.RGBA32;

		var srcW:Int = img.width;
		var srcH:Int = img.height;
		var maxInDim:Int = getMaxInputAtlasDim();
		if (srcW > maxInDim || srcH > maxInDim || (1.0 * srcW * srcH) > 134217728.0)
		{
			img = null;
			return noop();
		}
		var srcBytes:Bytes = img.buffer.data.buffer;
		if (srcBytes == null || (1.0 * srcBytes.length) < (4.0 * srcW * srcH))
		{
			img = null;
			return noop();
		}

		// OOB tight alpha trimming + exact & (Extreme) perceptual hold deduplication
		var frames:Array<FrameInfo> = [];
		var uniques:Array<UniqueRect> = [];
		var hashBuckets:Map<String, Array<Int>> = new Map();
		var nearBuckets:Map<String, Array<Int>> = new Map();
		var emptyUniqueId = -1;
		var allowNearDedupe = allowExtremeRam && allPsychChars && !isPixelChar;

		inline function getEmptyUniqueId():Int
		{
			if (emptyUniqueId < 0)
			{
				emptyUniqueId = uniques.length;
				uniques.push({id: emptyUniqueId, cropX: 0, cropY: 0, w: 1, h: 1, rw: 1, rh: 1, isEmpty: true, outX: 0, outY: 0});
			}
			return emptyUniqueId;
		}

		for (node in keptSubNodes)
		{
			var sx:Int = parseIntAttr(node, 'x', 0);
			var sy:Int = parseIntAttr(node, 'y', 0);
			var sw:Int = parseIntAttr(node, 'width', 0);
			var sh:Int = parseIntAttr(node, 'height', 0);
			var nm:String = node.exists('name') ? node.get('name') : '';

			var hasFrameX:Bool = node.exists('frameX');
			var origFrameX:Int = hasFrameX ? parseIntAttr(node, 'frameX', 0) : 0;
			var origFrameY:Int = hasFrameX ? parseIntAttr(node, 'frameY', 0) : 0;
			var origFrameW = Std.int(Math.max(1, node.exists('frameWidth') ? parseIntAttr(node, 'frameWidth', sw) : sw));
			var origFrameH = Std.int(Math.max(1, node.exists('frameHeight') ? parseIntAttr(node, 'frameHeight', sh) : sh));

			// clamp OOB XML rects into [0, srcW] x [0, srcH] instead of aborting the whole sheet
			var cx0:Int = sx < 0 ? 0 : sx;
			var cy0:Int = sy < 0 ? 0 : sy;
			var cx1:Int = (sx + sw > srcW) ? srcW : (sx + sw);
			var cy1:Int = (sy + sh > srcH) ? srcH : (sy + sh);

			if (sw <= 0 || sh <= 0 || cx1 <= cx0 || cy1 <= cy0)
			{
				var eUid:Int = getEmptyUniqueId();
				frames.push({
					node: node, name: nm, sx: sx, sy: sy, sw: sw, sh: sh,
					cropX: 0, cropY: 0, tw: 1, th: 1, isEmpty: true,
					needsFrameAttrs: true, newFrameX: 0, newFrameY: 0,
					newFrameW: origFrameW, newFrameH: origFrameH, uniqueId: eUid
				});
				continue;
			}

			var oobShiftX:Int = cx0 - sx;
			var oobShiftY:Int = cy0 - sy;
			var clW:Int = cx1 - cx0;
			var clH:Int = cy1 - cy0;

			var rotated = (node.exists('rotated') && node.get('rotated').toLowerCase() == 'true');
			var flipX = (node.exists('flipX') && node.get('flipX').toLowerCase() == 'true');
			var flipY = (node.exists('flipY') && node.get('flipY').toLowerCase() == 'true');

			var cropX:Int = cx0;
			var cropY:Int = cy0;
			var tw:Int = clW;
			var th:Int = clH;
			var isEmpty = false;
			var newFrameX:Int = origFrameX;
			var newFrameY:Int = origFrameY;
			var newFrameW:Int = origFrameW;
			var newFrameH:Int = origFrameH;
			var needsFrameAttrs:Bool = hasFrameX;

			if (!rotated && !flipX && !flipY)
			{
				var minX:Int = cx1;
				var minY:Int = cy1;
				var maxX = -1;
				var maxY = -1;

				for (py in cy0...cy1)
				{
					var rowBase:Int = (py * srcW + cx0) * 4;
					for (dx in 0...clW)
					{
						if (srcBytes.get(rowBase + dx * 4 + 3) != 0)
						{
							var px:Int = cx0 + dx;
							if (px < minX) minX = px;
							if (px > maxX) maxX = px;
							if (py < minY) minY = py;
							if (py > maxY) maxY = py;
						}
					}
				}

				if (maxX < minX || maxY < minY)
				{
					isEmpty = true;
					cropX = 0;
					cropY = 0;
					tw = 1;
					th = 1;
					newFrameX = 0;
					newFrameY = 0;
					needsFrameAttrs = true;
				}
				else
				{
					var trimL:Int = oobShiftX + (minX - cx0);
					var trimT:Int = oobShiftY + (minY - cy0);
					cropX = minX;
					cropY = minY;
					tw = maxX - minX + 1;
					th = maxY - minY + 1;
					if (trimL != 0 || trimT != 0 || tw != sw || th != sh)
					{
						newFrameX = origFrameX - trimL;
						newFrameY = origFrameY - trimT;
						needsFrameAttrs = true;
					}
				}
			}

			var uid = -1;
			if (isEmpty)
			{
				uid = getEmptyUniqueId();
			}
			else
			{
				var key:String = hashSubRect(srcBytes, srcW, cropX, cropY, tw, th);
				var bucket = hashBuckets.get(key);
				if (bucket != null)
				{
					for (candId in bucket)
					{
						var u = uniques[candId];
						if (!u.isEmpty && u.w == tw && u.h == th && rectsPixelsEqual(srcBytes, srcW, u.cropX, u.cropY, cropX, cropY, tw, th))
						{
							uid = candId;
							break;
						}
					}
				}
				if (uid < 0 && allowNearDedupe)
				{
					var nKey = stripDigitsSuffix(nm) + ':' + tw + 'x' + th;
					var nBucket = nearBuckets.get(nKey);
					if (nBucket != null)
					{
						for (candId in nBucket)
						{
							var u = uniques[candId];
							if (!u.isEmpty && rectsPixelsNearEqual(srcBytes, srcW, u.cropX, u.cropY, cropX, cropY, tw, th))
							{
								uid = candId;
								break;
							}
						}
					}
				}
				if (uid < 0)
				{
					uid = uniques.length;
					uniques.push({id: uid, cropX: cropX, cropY: cropY, w: tw, h: th, rw: tw, rh: th, isEmpty: false, outX: 0, outY: 0});
					if (bucket == null) hashBuckets.set(key, [uid]);
					else bucket.push(uid);
					if (allowNearDedupe)
					{
						var nKey = stripDigitsSuffix(nm) + ':' + tw + 'x' + th;
						var nBucket = nearBuckets.get(nKey);
						if (nBucket == null) nearBuckets.set(nKey, [uid]);
						else nBucket.push(uid);
					}
				}
			}

			frames.push({
				node: node, name: nm, sx: sx, sy: sy, sw: sw, sh: sh,
				cropX: cropX, cropY: cropY, tw: tw, th: th, isEmpty: isEmpty,
				needsFrameAttrs: needsFrameAttrs, newFrameX: newFrameX, newFrameY: newFrameY,
				newFrameW: newFrameW, newFrameH: newFrameH, uniqueId: uid
			});
		}

		var sumArea:Float = 0;
		var maxFrameDim = 1;
		for (u in uniques)
		{
			sumArea += 1.0 * (u.w + GUTTER) * (u.h + GUTTER);
			if (!u.isEmpty)
			{
				if (u.w > maxFrameDim) maxFrameDim = u.w;
				if (u.h > maxFrameDim) maxFrameDim = u.h;
			}
		}

		var k = 1.0;
		if (allowExtremeRam && allPsychChars && !isPixelChar)
		{
			if (sumArea * 1.10 > TARGET_SHEET_PX)
			{
				var kArea = Math.sqrt(TARGET_SHEET_PX / (sumArea * 1.10));
				if (kArea < k) k = kArea;
			}
			var effFrameDim:Float = maxFrameDim * Math.min(1.0, maxCharScale);
			if (maxFrameDim > 760 && effFrameDim > MAX_FRAME_RENDER_PX)
			{
				var kFrame = MAX_FRAME_RENDER_PX / maxFrameDim;
				if (kFrame < k) k = kFrame;
			}
			if (k < MIN_EXTREME_SCALE_K) k = MIN_EXTREME_SCALE_K;
			if (k > 0.90) k = 1.0;
			else k = Math.round(k * 1000.0) / 1000.0;
		}

		// if original frames[0] was pruned, prepend a 1x1 transparent anchor frame preserving exact frame0W x frame0H
		var anchorNode:Xml = null;
		if (!firstSubKept)
		{
			var eUid:Int = getEmptyUniqueId();
			anchorNode = Xml.createElement('SubTexture');
			anchorNode.set('name', '__uli_anchor0000');
			frames.insert(0, {
				node: anchorNode, name: '__uli_anchor0000', sx: 0, sy: 0, sw: 1, sh: 1,
				cropX: 0, cropY: 0, tw: 1, th: 1, isEmpty: true,
				needsFrameAttrs: true, newFrameX: 0, newFrameY: 0,
				newFrameW: origF0W, newFrameH: origF0H, uniqueId: eUid
			});
		}

		// apply target scale k to unique rect dimensions before Skyline packing
		var minW = 16;
		var rescaledSumArea:Float = 0;
		for (u in uniques)
		{
			if (u.isEmpty)
			{
				u.rw = 1;
				u.rh = 1;
			}
			else if (k < 1.0)
			{
				u.rw = Std.int(Math.max(1, Math.round(u.w * k)));
				u.rh = Std.int(Math.max(1, Math.round(u.h * k)));
			}
			else
			{
				u.rw = u.w;
				u.rh = u.h;
			}
			var pw:Int = u.rw + GUTTER;
			var ph:Int = u.rh + GUTTER;
			if (pw > minW) minW = pw;
			rescaledSumArea += 1.0 * pw * ph;
		}

		// 2-Pass GPU Skyline bottom-Left packing (<= 4096 first, 8192 fallback)
		var order:Array<Int> = [for (i in 0...uniques.length) i];
		order.sort(function(a:Int, b:Int):Int {
			var ra = uniques[a];
			var rb = uniques[b];
			var ma:Int = ra.rh > ra.rw ? ra.rh : ra.rw;
			var mb:Int = rb.rh > rb.rw ? rb.rh : rb.rw;
			if (mb != ma) return mb - ma;
			var areaDiff:Int = (rb.rw * rb.rh) - (ra.rw * ra.rh);
			return areaDiff != 0 ? areaDiff : (rb.rh - ra.rh);
		});

		var candidateWidths:Array<Int> = [256, 384, 512, 768, 1024, 1280, 1536, 1792, 2048, 2560, 3072, 3584, 4096, 5120, 6144, 7168, 8192];
		var idealSq:Int = ceilAlign(Std.int(Math.ceil(Math.sqrt(rescaledSumArea * 1.08))), 64);
		if (idealSq >= minW && idealSq <= 8192 && !candidateWidths.contains(idealSq))
			candidateWidths.push(idealSq);
		var alignedMinW:Int = ceilAlign(minW, 16);
		if (alignedMinW <= 8192 && !candidateWidths.contains(alignedMinW))
			candidateWidths.push(alignedMinW);

		var bestW = 0;
		var bestH = 0;
		var bestScore = 1e30;
		var bestPosX:Array<Int> = null;
		var bestPosY:Array<Int> = null;

		for (capDim in [4096, 8192])
		{
			if (minW > capDim) continue;
			for (binW in candidateWidths)
			{
				if (binW < minW || binW > capDim) continue;
				var pack = packSkyline(uniques, order, binW, capDim);
				if (pack == null) continue;
				var outW:Int = ceilAlign(Std.int(Math.max(4, pack.usedW)), 4);
				var outH:Int = ceilAlign(Std.int(Math.max(4, pack.usedH)), 4);
				if (outW <= 0 || outH <= 0 || outW > capDim || outH > capDim) continue;

				var area = 1.0 * outW * outH;
				var aspect:Float = (outW > outH) ? (outW / Math.max(1.0, outH)) : (outH / Math.max(1.0, outW));
				var aspectPen = 1.0 + Math.max(0.0, aspect - 2.0) * 0.04;
				var tierMult:Float = (outW <= 2048 && outH <= 2048) ? 0.88 : 1.0;
				var score:Float = area * tierMult * aspectPen;
				if (score < bestScore)
				{
					bestScore = score;
					bestW = outW;
					bestH = outH;
					bestPosX = pack.posX;
					bestPosY = pack.posY;
				}
			}
			if (bestPosX != null) break;
		}

		if (bestPosX == null || bestW <= 0 || bestH <= 0)
		{
			img = null;
			return noop();
		}

		var origArea = 1.0 * srcW * srcH;
		var newArea = 1.0 * bestW * bestH;
		var droppedUnder4K = (Math.max(srcW, srcH) > 4096 && bestW <= 4096 && bestH <= 4096);
		if (k == 1.0 && !droppedUnder4K && newArea > origArea * 0.96 && uniques.length >= frames.length && removedSubNodes.length == 0)
		{
			img = null;
			return noop();
		}

		for (i in 0...uniques.length)
		{
			uniques[i].outX = bestPosX[i];
			uniques[i].outY = bestPosY[i];
		}

		// pre-prepare all referencing character JSON updates in memory before touching disk
		var pendingCharWrites:Array<{path:String, content:String}> = [];
		if (k < 1.0 && parsedCharDefs.length > 0)
		{
			var dx = Math.round(0.5 * origF0W * (1.0 - k));
			var dy = Math.round(0.5 * origF0H * (1.0 - k));
			for (cd in parsedCharDefs)
			{
				var obj = cd.obj;
				var oldScale:Float = (obj.scale != null) ? cast obj.scale : 1.0;
				obj.scale = round4(oldScale / k);
				if (obj.animations != null && Std.isOfType(obj.animations, Array))
				{
					var anims:Array<Dynamic> = cast obj.animations;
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
				pendingCharWrites.push({path: cd.ref.defPath, content: Json.stringify(obj, '\t')});
			}
		}

		// single-Pass native C++ per-Rect premultiplied Resample/Blit + FastOctree encode
		var rectPairs:Array<Int> = [];
		for (u in uniques)
		{
			if (u.isEmpty) continue;
			rectPairs.push(u.cropX);
			rectPairs.push(u.cropY);
			rectPairs.push(u.w);
			rectPairs.push(u.h);
			rectPairs.push(u.outX);
			rectPairs.push(u.outY);
			rectPairs.push(u.rw);
			rectPairs.push(u.rh);
		}

		var pngBytes:Bytes = null;
		if (rectPairs.length >= 8)
		{
			pngBytes = NativePngOptimizer.encodeRepackedRectsToPngBytes(
				srcBytes, srcW, srcH, bestW, bestH, rectPairs, maxColors, maxMeanErr, zlibLevel
			);
		}
		else
		{
			var emptyBuf:Bytes = Bytes.alloc(bestW * bestH * 4);
			pngBytes = NativePngOptimizer.encodeRgbaToPngBytes(emptyBuf, bestW, bestH, maxColors, maxMeanErr, zlibLevel);
		}
		img = null; // release source RGBA immediately
		if (pngBytes == null || pngBytes.length < 32)
			return noop('Repack PNG encode failed');

		// guard against disk bloat when PNG encoding is larger than the original file
		// only keep a slightly larger PNG if repacking/rescaling saves substantial VRAM
		var vramRatio:Float = (srcW > 0 && srcH > 0) ? ((bestW * 1.0 * bestH) / (srcW * 1.0 * srcH)) : 1.0;
		if (pngBytes.length >= origBytes && k >= 1.0 && vramRatio > 0.75)
			return noop('Repack did not reduce disk size or >=25% VRAM');

		for (rem in removedSubNodes)
			root.removeChild(rem);
		if (anchorNode != null)
			root.insertChild(anchorNode, 0);

		for (f in frames)
		{
			var u = uniques[f.uniqueId];
			f.node.set('x', Std.string(u.outX));
			f.node.set('y', Std.string(u.outY));
			f.node.set('width', Std.string(u.rw));
			f.node.set('height', Std.string(u.rh));
			if (f.needsFrameAttrs || k < 1.0)
			{
				f.node.set('frameX', Std.string(Math.round(f.newFrameX * k)));
				f.node.set('frameY', Std.string(Math.round(f.newFrameY * k)));
				f.node.set('frameWidth', Std.string(Std.int(Math.max(1, Math.round(f.newFrameW * k)))));
				f.node.set('frameHeight', Std.string(Std.int(Math.max(1, Math.round(f.newFrameH * k)))));
			}
		}

		// atomic verified write of PNG + XML + referencing character JSONs
		var tmpPng = entry.path + '.opt';
		var tmpXml = entry.sparrowXmlPath + '.opt';
		try
		{
			File.saveBytes(tmpPng, pngBytes);
			var verify = NativePngOptimizer.readPngDimensions(tmpPng);
			if (verify == null || verify.w != bestW || verify.h != bestH)
			{
				try FileSystem.deleteFile(tmpPng) catch (_:Dynamic) {}
				return noop('Repack verification failed');
			}
			File.saveContent(tmpXml, xmlDoc.toString());

			FileSystem.deleteFile(entry.path);
			FileSystem.rename(tmpPng, entry.path);
			FileSystem.deleteFile(entry.sparrowXmlPath);
			FileSystem.rename(tmpXml, entry.sparrowXmlPath);

			for (w in pendingCharWrites)
				File.saveContent(w.path, w.content);

			return {
				ok: true,
				origBytes: origBytes,
				newBytes: pngBytes.length,
				replaced: true,
				repacked: true,
				rescaled: (k < 1.0),
				origW: srcW,
				origH: srcH,
				newW: bestW,
				newH: bestH,
				dupesMerged: frames.length - uniques.length,
				prunedFrames: removedSubNodes.length,
				error: null
			};
		}
		catch (e:Dynamic)
		{
			try if (FileSystem.exists(tmpPng)) FileSystem.deleteFile(tmpPng) catch (_:Dynamic) {}
			try if (FileSystem.exists(tmpXml)) FileSystem.deleteFile(tmpXml) catch (_:Dynamic) {}
			return noop('Repack write failed: $e');
		}
	}

	static function hashSubRect(src:Bytes, srcW:Int, cx:Int, cy:Int, w:Int, h:Int):String
	{
		var h1:Int = 0x811c9dc5;
		var h2:Int = 0x01000193;
		for (row in 0...h)
		{
			var off:Int = ((cy + row) * srcW + cx) * 4;
			for (col in 0...w)
			{
				var idx:Int = off + col * 4;
				var a:Int = src.get(idx + 3);
				var px:Int = (a == 0) ? 0 : (src.get(idx) | (src.get(idx + 1) << 8) | (src.get(idx + 2) << 16) | (a << 24));
				h1 = (h1 ^ px) * 16777619;
				h2 = (h2 ^ ((px >>> 16) | (px << 16))) * 0x45d9f3b;
			}
		}
		return '$w:$h:$h1:$h2';
	}

	static function rectsPixelsEqual(src:Bytes, srcW:Int, ax:Int, ay:Int, bx:Int, by:Int, w:Int, h:Int):Bool
	{
		for (row in 0...h)
		{
			var offA:Int = ((ay + row) * srcW + ax) * 4;
			var offB:Int = ((by + row) * srcW + bx) * 4;
			for (col in 0...w)
			{
				var ia:Int = offA + col * 4;
				var ib:Int = offB + col * 4;
				var aa:Int = src.get(ia + 3);
				var ab:Int = src.get(ib + 3);
				if (aa != ab) return false;
				if (aa == 0) continue;
				if (src.get(ia) != src.get(ib) || src.get(ia + 1) != src.get(ib + 1) || src.get(ia + 2) != src.get(ib + 2))
					return false;
			}
		}
		return true;
	}

	static function rectsPixelsNearEqual(src:Bytes, srcW:Int, ax:Int, ay:Int, bx:Int, by:Int, w:Int, h:Int):Bool
	{
		var maxPeak = 20;
		var totalDiff = 0;
		var pixCount:Int = w * h;
		if (pixCount <= 0) return true;

		// coarse stride pre-reject for large frames
		var stepY:Int = (h > 64) ? 4 : 1;
		var stepX:Int = (w > 64) ? 4 : 1;
		if (stepX > 1 || stepY > 1)
		{
			var cSum = 0;
			var cCnt = 0;
			var r = 0;
			while (r < h)
			{
				var offA:Int = ((ay + r) * srcW + ax) * 4;
				var offB:Int = ((by + r) * srcW + bx) * 4;
				var c = 0;
				while (c < w)
				{
					var ia:Int = offA + c * 4;
					var ib:Int = offB + c * 4;
					var aa:Int = src.get(ia + 3);
					var ab:Int = src.get(ib + 3);
					var da:Int = aa > ab ? (aa - ab) : (ab - aa);
					if (da > maxPeak) return false;
					if (aa != 0 || ab != 0)
					{
						var dr:Int = src.get(ia) - src.get(ib); if (dr < 0) dr = -dr;
						var dg:Int = src.get(ia + 1) - src.get(ib + 1); if (dg < 0) dg = -dg;
						var db:Int = src.get(ia + 2) - src.get(ib + 2); if (db < 0) db = -db;
						if (dr > maxPeak || dg > maxPeak || db > maxPeak) return false;
						cSum += dr + dg + db + da;
					}
					cCnt += 4;
					c += stepX;
				}
				r += stepY;
			}
			if (cCnt > 0 && (cSum / cCnt) > 2.2) return false;
		}

		// full verification pass
		for (row in 0...h)
		{
			var offA:Int = ((ay + row) * srcW + ax) * 4;
			var offB:Int = ((by + row) * srcW + bx) * 4;
			for (col in 0...w)
			{
				var ia:Int = offA + col * 4;
				var ib:Int = offB + col * 4;
				var aa:Int = src.get(ia + 3);
				var ab:Int = src.get(ib + 3);
				var da:Int = aa > ab ? (aa - ab) : (ab - aa);
				if (da > maxPeak) return false;
				if (aa == 0 && ab == 0) continue;
				var dr:Int = src.get(ia) - src.get(ib); if (dr < 0) dr = -dr;
				var dg:Int = src.get(ia + 1) - src.get(ib + 1); if (dg < 0) dg = -dg;
				var db:Int = src.get(ia + 2) - src.get(ib + 2); if (db < 0) db = -db;
				if (dr > maxPeak || dg > maxPeak || db > maxPeak) return false;
				totalDiff += dr + dg + db + da;
			}
		}
		return (totalDiff / (4.0 * pixCount)) <= 2.2;
	}

	static function packSkyline(
		uniques:Array<UniqueRect>,
		order:Array<Int>,
		binW:Int,
		maxH:Int
	):Null<{usedW:Int, usedH:Int, posX:Array<Int>, posY:Array<Int>}>
	{
		var skyX:Array<Int> = [0];
		var skyY:Array<Int> = [0];
		var skyW:Array<Int> = [binW];

		var posX:Array<Int> = [for (_ in 0...uniques.length) 0];
		var posY:Array<Int> = [for (_ in 0...uniques.length) 0];
		var usedW = 0;
		var usedH = 0;

		for (idx in order)
		{
			var u = uniques[idx];
			var rw:Int = u.rw + GUTTER;
			var rh:Int = u.rh + GUTTER;

			var bestY:Int = maxH + 1;
			var bestW:Int = binW + 1;
			var bestIdx = -1;
			var bestX = 0;

			for (i in 0...skyX.length)
			{
				var x:Int = skyX[i];
				if (x + rw > binW) continue;

				var widthLeft:Int = rw;
				var j:Int = i;
				var y:Int = skyY[i];
				while (widthLeft > 0 && j < skyX.length)
				{
					if (skyY[j] > y) y = skyY[j];
					if (y + rh > maxH) { y = maxH + 1; break; }
					widthLeft -= skyW[j];
					j++;
				}
				if (widthLeft > 0 || y + rh > maxH) continue;

				if (y < bestY || (y == bestY && skyW[i] < bestW))
				{
					bestY = y;
					bestW = skyW[i];
					bestIdx = i;
					bestX = x;
				}
			}

			if (bestIdx < 0)
				return null;

			posX[idx] = bestX;
			posY[idx] = bestY;
			if (bestX + u.rw > usedW) usedW = bestX + u.rw;
			if (bestY + u.rh > usedH) usedH = bestY + u.rh;

			skyX.insert(bestIdx, bestX);
			skyY.insert(bestIdx, bestY + rh);
			skyW.insert(bestIdx, rw);

			var k:Int = bestIdx + 1;
			while (k < skyX.length)
			{
				var prevRight:Int = skyX[k - 1] + skyW[k - 1];
				if (skyX[k] < prevRight)
				{
					var shrink:Int = prevRight - skyX[k];
					skyX[k] += shrink;
					skyW[k] -= shrink;
					if (skyW[k] <= 0)
					{
						skyX.splice(k, 1);
						skyY.splice(k, 1);
						skyW.splice(k, 1);
						continue;
					}
					else
					{
						break;
					}
				}
				else
				{
					break;
				}
			}

			var m = 0;
			while (m < skyX.length - 1)
			{
				if (skyY[m] == skyY[m + 1])
				{
					skyW[m] += skyW[m + 1];
					skyX.splice(m + 1, 1);
					skyY.splice(m + 1, 1);
					skyW.splice(m + 1, 1);
				}
				else
				{
					m++;
				}
			}
		}

		return {usedW: usedW, usedH: usedH, posX: posX, posY: posY};
	}
}
