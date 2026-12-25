package online.competitive;

import backend.Conductor;
import flixel.FlxG;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.competitive.CompetitiveClient.CompetitiveComment;

/**
 * Psych Online-style scrolling mid-song comments (NicommentsView).
 * Displays timestamped comments flying horizontally across PlayState at their `at` song time.
 */
class NicommentsView extends FlxTypedGroup<Nicomment>
{
	var _comments:Array<CompetitiveComment> = [];
	var _rows:Array<Int> = [for (i in 0...14) i];
	public var alpha:Float = 0.9;
	public var offsetY:Float = 56;

	public function new(chartHash:String)
	{
		super();
		if (!CompetitiveClient.areCommentsEnabled() || chartHash == null || chartHash.length == 0)
			return;
		FlxG.random.shuffle(_rows);
		CompetitiveClient.fetchCommentsAsync('chart', chartHash, 1, function(list, err) {
			if (err != null || list == null) return;
			var copy = list.copy();
			copy.sort(function(a, b) return a.at < b.at ? -1 : (a.at > b.at ? 1 : 0));
			_comments = copy;
		});
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		CompetitiveClient.pollMainCallbacks();
		if (!CompetitiveClient.areCommentsEnabled() || _comments.length == 0) return;

		while (_comments.length > 0 && _comments[0].at <= Conductor.songPosition)
		{
			var c = _comments.shift();
			if (c == null || c.text == null || c.text.length == 0) continue;
			var row = _rows.shift();
			var insertAt = _rows.length >= 3 ? FlxG.random.int(_rows.length - 3, _rows.length - 1) : _rows.length;
			_rows.insert(insertAt, row);

			var txt = recycle(Nicomment);
			txt.init(c.text + ' - ' + c.author, this, row);
			add(txt);
		}
	}
}

class Nicomment extends FlxText
{
	var _speed:Float = 1.0;

	public function new()
	{
		super(0, 0, 0, '');
		setFormat(Paths.font('vcr.ttf'), 22, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
		borderSize = 1.5;
		scrollFactor.set(0, 0);
	}

	public function init(content:String, nico:NicommentsView, row:Int)
	{
		var camW:Float = (nico.camera != null && nico.camera.zoom > 0) ? (FlxG.width / nico.camera.zoom) : FlxG.width;
		setPosition(camW, nico.offsetY + row * 28);
		text = content;
		_speed = FlxG.random.float(1.0, 1.85);
		alpha = nico.alpha;
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		x -= elapsed * 200 * _speed;
		if (x + width < -40)
			kill();
	}
}
