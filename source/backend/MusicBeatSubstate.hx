package backend;

import flixel.FlxSubState;

class MusicBeatSubstate extends FlxSubState
{
	#if mobile
	public var touchPad:mobile.TouchPad;
	#end

	public function new()
	{
		super();
	}

	override public function create()
	{
		backend.ui.SystemTheme.sync();
		super.create();
		#if mobile
		if (!Std.isOfType(this, backend.CustomFadeTransition)
			&& !Std.isOfType(this, substates.OutdatedSubState)
			&& !Std.isOfType(this, substates.ResultsSubState)
			&& !Std.isOfType(this, online.substates.OnlineCharacterSelectSubState)
			&& !Std.isOfType(this, online.substates.OnlineErrorSubState))
		{
			touchPad = new mobile.TouchPad();
			var bestCam:FlxCamera = null;
			var i:Int = FlxG.cameras.list.length - 1;
			while (i >= 0)
			{
				var c = FlxG.cameras.list[i];
				if (c != null && c.visible && c.alpha > 0.01
					&& !Std.isOfType(c, backend.WidescreenUtil.WideHudCamera)
					&& c.width >= FlxG.width && Math.abs(c.x) < 1 && Math.abs(c.y) < 1
					&& Math.abs(c.zoom - 1) < 0.001 && Math.abs(c.scroll.x) < 1 && Math.abs(c.scroll.y) < 1
					&& (c.filters == null || c.filters.length == 0))
				{
					bestCam = c;
					break;
				}
				i--;
			}
			if (bestCam == null && FlxG.cameras.list.length > 0)
				bestCam = FlxG.cameras.list[FlxG.cameras.list.length - 1];
			if (bestCam != null)
				touchPad.cameras = [bestCam];
			add(touchPad);
		}
		#end
	}

	private var curSection:Int = 0;
	private var stepsToDo:Int = 0;

	private var lastBeat:Float = 0;
	private var lastStep:Float = 0;

	private var curStep:Int = 0;
	private var curBeat:Int = 0;

	private var curDecStep:Float = 0;
	private var curDecBeat:Float = 0;
	private var controls(get, never):Controls;

	inline function get_controls():Controls
		return Controls.instance;

	override function update(elapsed:Float)
	{
		online.OnlineManager.poll();
		if (Std.isOfType(_parentState, MusicBeatState))
			cast(_parentState, MusicBeatState).updateGlobalInviteFromSubstate(elapsed);
		#if mobile
		if (touchPad != null)
			touchPad.pollTouch(true);
		#end
		//everyStep();
		if(!persistentUpdate) MusicBeatState.timePassedOnState += elapsed;
		var oldStep:Int = curStep;

		updateCurStep();
		updateBeat();

		if (oldStep != curStep)
		{
			if(curStep > 0)
				stepHit();

			if(PlayState.SONG != null)
			{
				if (oldStep < curStep)
					updateSection();
				else
					rollbackSection();
			}
		}

		super.update(elapsed);
	}

	override public function close()
	{
		Controls.suppressBack(0.28);
		#if mobile
		if (touchPad != null)
			touchPad.deactivate();
		#end
		super.close();
	}

	private function updateSection()
	{
		if(stepsToDo < 1) stepsToDo = Math.round(getBeatsOnSection() * 4);
		while(curStep >= stepsToDo)
		{
			curSection++;
			var beats:Float = getBeatsOnSection();
			stepsToDo += Math.round(beats * 4);
			sectionHit();
		}
	}

	private function rollbackSection()
	{
		if(curStep < 0) return;

		var lastSection:Int = curSection;
		curSection = 0;
		stepsToDo = 0;
		for (i in 0...PlayState.SONG.notes.length)
		{
			if (PlayState.SONG.notes[i] != null)
			{
				stepsToDo += Math.round(getBeatsOnSection() * 4);
				if(stepsToDo > curStep) break;
				
				curSection++;
			}
		}

		if(curSection > lastSection) sectionHit();
	}

	private function updateBeat()
	{
		curBeat = Math.floor(curStep / 4);
		curDecBeat = curDecStep/4;
	}

	private function updateCurStep()
	{
		var lastChange = Conductor.getBPMFromSeconds(Conductor.songPosition);

		var shit = ((Conductor.songPosition - ClientPrefs.data.noteOffset) - lastChange.songTime) / lastChange.stepCrochet;
		curDecStep = lastChange.stepTime + shit;
		curStep = lastChange.stepTime + Math.floor(shit);
	}

	public function stepHit()
	{
		if (curStep % 4 == 0)
			beatHit();
	}

	public function beatHit()
	{
		//do literally nothing dumbass
	}
	
	public function sectionHit()
	{
		//yep, you guessed it, nothing again, dumbass
	}
	
	function getBeatsOnSection()
	{
		var val:Null<Float> = 4;
		if(PlayState.SONG != null && PlayState.SONG.notes[curSection] != null) val = PlayState.SONG.notes[curSection].sectionBeats;
		return val == null ? 4 : val;
	}
}
