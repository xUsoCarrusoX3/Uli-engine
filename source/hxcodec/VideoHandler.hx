package hxcodec;

/** Legacy hxCodec 2.5/2.6 `hxcodec.VideoHandler` compatibility alias. */
@:keep
class VideoHandler extends hxcodec.flixel.FlxVideo
{
	public function new(smoothing:Bool = true)
	{
		super(smoothing);
	}
}
