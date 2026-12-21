package states.editors.content;

import backend.Mods;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixSegmented;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import sys.FileSystem;

using StringTools;

typedef StageCatalogEntry = {
	var name:String;
	var sourceMod:String; // '' for base game or root mods/
	var isBase:Bool;
	var diskPath:String; // null for embedded base stage
}

class StagePickerSubState extends MusicBeatSubstate
{
	var hudCam:FlxCamera;
	var currentTargetMod:String;
	var onPickStage:StageCatalogEntry->Void;
	var onImportExternalJson:Void->Void;

	var allEntries:Array<StageCatalogEntry> = [];
	var filteredEntries:Array<StageCatalogEntry> = [];
	var filterTab:Int = 0; // 0=All, 1=Base game, 2=Current mod, 3=Other Mods

	var listGroup:FlxSpriteGroup;
	var emptyTxt:FlxText;
	var scrollY:Float = 0;
	var maxScroll:Float = 0;
	var panelX:Float = 0;
	var panelY:Float = 0;
	var panelW:Int = 780;
	var panelH:Int = 560;
	var listTopY:Float = 0;
	var listH:Float = 0;

	var swipeActive:Bool = false;
	var swipeLastY:Float = 0;

	public function new(hudCam:FlxCamera, currentTargetMod:String, onPickStage:StageCatalogEntry->Void, onImportExternalJson:Void->Void)
	{
		super();
		this.hudCam = hudCam;
		this.currentTargetMod = currentTargetMod != null ? currentTargetMod : '';
		this.onPickStage = onPickStage;
		this.onImportExternalJson = onImportExternalJson;
	}

	override public function create()
	{
		super.create();

		#if mobile
		if (touchPad != null)
		{
			touchPad.deactivate();
			remove(touchPad, true);
			touchPad.destroy();
			touchPad = null;
		}
		#end

		panelW = Std.int(Math.min(FlxG.width - 80, 820));
		panelH = Std.int(Math.min(FlxG.height - 80, 560));
		panelX = Math.round((FlxG.width - panelW) * 0.5);
		panelY = Math.round((FlxG.height - panelH) * 0.5);

		var dim = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, 0xAA06070B);
		dim.scrollFactor.set();
		dim.cameras = [hudCam];
		add(dim);

		var card = MiuixUI.makeRoundedSprite(panelX, panelY, panelW, panelH, MiuixUI.COL_PANEL, 20, MiuixUI.COL_DIVIDER, 1.5, hudCam);
		add(card);

		add(MiuixUI.makeText(panelX + 22, panelY + 18, 360, 'Load / Import Stage', 22, MiuixUI.COL_ON_SURFACE, true, LEFT, hudCam));
		add(MiuixUI.makeText(panelX + 22, panelY + 46, 460, 'Pick a base-game stage, a stage from any mod, or an external .JSON file.', 12, MiuixUI.COL_SUMMARY, false, LEFT, hudCam));

		add(new MiuixButton(panelX + panelW - 252, panelY + 18, 152, 34, '+ Import .JSON', function() {
			close();
			if (onImportExternalJson != null) onImportExternalJson();
		}, MiuixUI.COL_TERTIARY, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_TERTIARY, 10, 12, hudCam));

		add(new MiuixButton(panelX + panelW - 90, panelY + 18, 70, 34, 'Close', function() close(), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_ERROR, MiuixUI.COL_ON_SURFACE, 10, 12, hudCam));

		var seg = new MiuixSegmented(panelX + 20, panelY + 74, panelW - 40, 34, ['All', 'Base Game', 'Target Mod', 'Other Mods'], 0, function(idx:Int) {
			filterTab = idx;
			scrollY = 0;
			rebuildList();
		}, 12, hudCam);
		add(seg);

		listTopY = panelY + 120;
		listH = panelH - 138;

		listGroup = new FlxSpriteGroup();
		listGroup.scrollFactor.set();
		listGroup.cameras = [hudCam];
		add(listGroup);

		emptyTxt = MiuixUI.makeText(panelX + 30, listTopY + 120, panelW - 60, 'No stages found in this category.', 15, MiuixUI.COL_SUMMARY, false, CENTER, hudCam);
		emptyTxt.visible = false;
		add(emptyTxt);

		collectCatalog();
		rebuildList();
	}

	function collectCatalog()
	{
		allEntries = [];
		var seenKeys:Map<String, Bool> = new Map();

		// base game stages (always available with live-editable templates)
		for (baseName in StageBaseTemplates.BASE_STAGES)
		{
			var k = 'base::$baseName';
			if (!seenKeys.exists(k))
			{
				seenKeys.set(k, true);
				allEntries.push({name: baseName, sourceMod: '', isBase: true, diskPath: null});
			}
		}

		// also include any other base stage JSONs in assets/shared/stages/
		for (baseDir in ['assets/shared/stages', 'assets/base_game/shared/stages'])
		{
			if (FileSystem.exists(baseDir) && FileSystem.isDirectory(baseDir))
			{
				for (f in FileSystem.readDirectory(baseDir))
				{
					if (!f.toLowerCase().endsWith('.json')) continue;
					var nm = f.substr(0, f.length - 5);
					var k = 'base::$nm';
					if (!seenKeys.exists(k))
					{
						seenKeys.set(k, true);
						allEntries.push({name: nm, sourceMod: '', isBase: true, diskPath: '$baseDir/$f'});
					}
				}
			}
		}

		#if MODS_ALLOWED
		// root mods/stages/
		var rootStages:String = Paths.mods('stages');
		if (FileSystem.exists(rootStages) && FileSystem.isDirectory(rootStages))
		{
			for (f in FileSystem.readDirectory(rootStages))
			{
				if (!f.toLowerCase().endsWith('.json')) continue;
				var nm = f.substr(0, f.length - 5);
				allEntries.push({name: nm, sourceMod: '', isBase: false, diskPath: '$rootStages/$f'});
			}
		}

		// every installed mod folder in mods/*/stages/
		for (modFolder in Mods.getModDirectories())
		{
			for (sub in ['stages', 'shared/stages', 'data/stages'])
			{
				var stDir:String = Paths.mods('$modFolder/$sub');
				if (!FileSystem.exists(stDir) || !FileSystem.isDirectory(stDir)) continue;
				for (f in FileSystem.readDirectory(stDir))
				{
					if (!f.toLowerCase().endsWith('.json')) continue;
					var nm = f.substr(0, f.length - 5);
					var k = 'mod::$modFolder::$nm';
					if (!seenKeys.exists(k))
					{
						seenKeys.set(k, true);
						allEntries.push({name: nm, sourceMod: modFolder, isBase: false, diskPath: '$stDir/$f'});
					}
				}
			}
		}
		#end
	}

	function rebuildList()
	{
		while (listGroup.members.length > 0)
		{
			var m = listGroup.members[0];
			listGroup.remove(m, true);
			if (m != null) m.destroy();
		}

		filteredEntries = [];
		for (e in allEntries)
		{
			var keep:Bool = switch (filterTab)
			{
				case 1: e.isBase;
				case 2: !e.isBase && e.sourceMod == currentTargetMod;
				case 3: !e.isBase && e.sourceMod != currentTargetMod;
				default: true;
			};
			if (keep) filteredEntries.push(e);
		}

		emptyTxt.visible = (filteredEntries.length == 0);
		var rowH:Float = 44;
		maxScroll = Math.max(0, filteredEntries.length * rowH - listH);
		scrollY = FlxMath.bound(scrollY, 0, maxScroll);

		var cols = 2;
		var gap:Float = 10;
		var cellW = Std.int((panelW - 40 - gap) / cols);
		var rowsCount = Math.ceil(filteredEntries.length / cols);
		maxScroll = Math.max(0, rowsCount * rowH - listH);
		scrollY = FlxMath.bound(scrollY, 0, maxScroll);

		for (i => entry in filteredEntries)
		{
			var row = Std.int(i / cols);
			var col:Int = i % cols;
			var rx:Float = panelX + 20 + col * (cellW + gap);
			var ry:Float = listTopY + row * rowH - scrollY;
			if (ry + 38 < listTopY || ry > listTopY + listH) continue;

			var tag:String = entry.isBase ? '[Base]' : (entry.sourceMod.length > 0 ? '[${entry.sourceMod}]' : '[mods/]');
			if (tag.length > 20) tag = tag.substr(0, 17) + '...]';
			var label = '${entry.name}   $tag';
			var colBg:Int = entry.isBase ? MiuixUI.COL_CARD : (entry.sourceMod == currentTargetMod ? MiuixUI.COL_TERTIARY : MiuixUI.COL_CARD_HIGH);
			var colTxt:Int = entry.isBase ? MiuixUI.COL_ON_SURFACE : (entry.sourceMod == currentTargetMod ? MiuixUI.COL_ON_TERTIARY : 0xFFE6C8FF);

			var captured = entry;
			var btn = new MiuixButton(rx, ry, cellW, 38, label, function() {
				close();
				if (onPickStage != null) onPickStage(captured);
			}, colBg, MiuixUI.COL_PRIMARY, colTxt, 10, 12, hudCam);
			listGroup.add(btn);
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);

		if (FlxG.keys.justPressed.ESCAPE || controls.BACK #if android || FlxG.android.justReleased.BACK #end)
		{
			close();
			return;
		}

		if (FlxG.mouse.wheel != 0 && maxScroll > 0)
		{
			scrollY = FlxMath.bound(scrollY - FlxG.mouse.wheel * 44, 0, maxScroll);
			rebuildList();
		}

		var p = MiuixUI.getPointerPos(hudCam);
		if (FlxG.mouse.justPressed && MiuixUI.pointInRect(p.x, p.y, panelX + 16, listTopY, panelW - 32, listH))
		{
			swipeActive = true;
			swipeLastY = p.y;
		}
		else if (swipeActive && FlxG.mouse.pressed)
		{
			var dy:Float = p.y - swipeLastY;
			if (Math.abs(dy) > 4 && maxScroll > 0)
			{
				swipeLastY = p.y;
				scrollY = FlxMath.bound(scrollY - dy, 0, maxScroll);
				rebuildList();
			}
		}
		else if (swipeActive && !FlxG.mouse.pressed)
		{
			swipeActive = false;
		}
	}
}
