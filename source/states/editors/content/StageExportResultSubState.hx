package states.editors.content;

import backend.StageAssetPicker.StageExportReport;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;

using StringTools;

class StageExportResultSubState extends MusicBeatSubstate
{
	var hudCam:FlxCamera;
	var report:StageExportReport;
	var onSaveJsonCopy:Void->Void;

	public function new(hudCam:FlxCamera, report:StageExportReport, ?onSaveJsonCopy:Void->Void)
	{
		super();
		this.hudCam = hudCam;
		this.report = report;
		this.onSaveJsonCopy = onSaveJsonCopy;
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

		var panelW = Std.int(Math.min(FlxG.width - 80, 680));
		var hasMissing:Bool = (report != null && report.missingImages != null && report.missingImages.length > 0);
		var panelH:Int = hasMissing ? 420 : 352;
		var panelX:Float = Math.round((FlxG.width - panelW) * 0.5);
		var panelY:Float = Math.round((FlxG.height - panelH) * 0.5);

		var dim = new FlxSprite(0, 0).makeGraphic(FlxG.width, FlxG.height, 0xB806070B);
		dim.scrollFactor.set();
		dim.cameras = [hudCam];
		add(dim);

		var ok:Bool = (report != null && report.ok);
		var accentCol:Int = !ok ? MiuixUI.COL_ERROR : (hasMissing ? 0xFFF59E0B : MiuixUI.COL_SUCCESS);
		var card = MiuixUI.makeRoundedSprite(panelX, panelY, panelW, panelH, MiuixUI.COL_PANEL, 20, accentCol, 1.8, hudCam);
		add(card);

		var titleStr:String = !ok
			? 'Export Failed'
			: (hasMissing ? 'Stage Exported (With Warnings)' : 'Stage Exported Successfully!');
		add(MiuixUI.makeText(panelX + 24, panelY + 20, panelW - 48, titleStr, 22, accentCol, true, LEFT, hudCam));

		if (!ok)
		{
			var errMsg:String = (report != null && report.error != null && report.error.length > 0)
				? report.error
				: 'Could not write stage files to storage.';
			add(MiuixUI.makeText(panelX + 24, panelY + 72, panelW - 48, errMsg, 14, MiuixUI.COL_ON_SURFACE, false, LEFT, hudCam));
		}
		else
		{
			var subStr = 'Self-contained mod "${report.modFolder}" is auto-enabled and ready in Chart Editor, Stage Picker & PlayState.';
			add(MiuixUI.makeText(panelX + 24, panelY + 52, panelW - 48, subStr, 12, MiuixUI.COL_SUMMARY, false, LEFT, hudCam));

			// path box
			var boxY:Float = panelY + 96;
			var pathCard = MiuixUI.makeRoundedSprite(panelX + 22, boxY, panelW - 44, 86, MiuixUI.COL_CARD, 12, MiuixUI.COL_DIVIDER, 1, hudCam);
			add(pathCard);

			add(MiuixUI.makeText(panelX + 36, boxY + 10, panelW - 72, 'MOD FOLDER & STAGE FILE', 10, MiuixUI.COL_SUMMARY, true, LEFT, hudCam));
			add(MiuixUI.makeText(panelX + 36, boxY + 28, panelW - 72, report.displayPath, 13, 0xFF7DD3FC, true, LEFT, hudCam));
			add(MiuixUI.makeText(panelX + 36, boxY + 54, panelW - 72, 'Mod Root: ${report.modDisplayRoot}', 12, MiuixUI.COL_ON_SURFACE, false, LEFT, hudCam));

			// bundled stats box
			var statY:Float = boxY + 98;
			var statCard = MiuixUI.makeRoundedSprite(panelX + 22, statY, panelW - 44, 62, MiuixUI.COL_CARD, 12, MiuixUI.COL_DIVIDER, 1, hudCam);
			add(statCard);

			var bakedTxt = (report.liveBitmapsBaked > 0) ? '  •  Baked PNGs: ${report.liveBitmapsBaked}' : '';
			var statLine1 = 'Objects: ${report.totalSprites}   •   Images Bundled: ${report.imagesCopied}   •   Atlases: ${report.atlasesCopied}$bakedTxt';
			var statLine2 = 'Images saved inside: ${report.modDisplayRoot}images/stages/${report.stageName}/';
			add(MiuixUI.makeText(panelX + 36, statY + 12, panelW - 72, statLine1, 13, MiuixUI.COL_ON_SURFACE, true, LEFT, hudCam));
			add(MiuixUI.makeText(panelX + 36, statY + 36, panelW - 72, statLine2, 11, MiuixUI.COL_SUMMARY, false, LEFT, hudCam));

			if (hasMissing)
			{
				var warnY:Float = statY + 72;
				var missList = report.missingImages.slice(0, 4).join(', ');
				if (report.missingImages.length > 4)
					missList += ' (+${report.missingImages.length - 4} more)';
				add(MiuixUI.makeText(panelX + 24, warnY, panelW - 48, 'Warning — Could not copy ${report.missingImages.length} asset(s): $missList', 12, 0xFFFBBF24, false, LEFT, hudCam));
			}
		}

		// bottom buttons
		var btnY:Float = panelY + panelH - 58;
		var okW:Int = (onSaveJsonCopy != null && ok) ? 180 : 220;
		var okX:Float = (onSaveJsonCopy != null && ok)
			? (panelX + panelW - 24 - okW)
			: (panelX + Math.round((panelW - okW) * 0.5));

		add(new MiuixButton(okX, btnY, okW, 40, 'OK / Done', function() close(),
			ok ? MiuixUI.COL_SUCCESS : MiuixUI.COL_PRIMARY,
			ok ? 0xFF2DC76D : MiuixUI.COL_PRIMARY_HOVER,
			0xFFFFFFFF, 12, 14, hudCam));

		if (onSaveJsonCopy != null && ok)
		{
			add(new MiuixButton(panelX + 24, btnY, 210, 40, 'Save .JSON Copy...', function() {
				var cb = onSaveJsonCopy;
				close();
				if (cb != null) cb();
			}, MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 12, 13, hudCam));
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.ENTER || controls.BACK || controls.ACCEPT #if android || FlxG.android.justReleased.BACK #end)
		{
			close();
		}
	}
}
