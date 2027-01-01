package lime._internal.backend.native;

import haxe.Int64;
import haxe.Timer;
import lime.math.Vector4;
import lime.media.openal.AL;
import lime.media.openal.ALBuffer;
import lime.media.openal.ALSource;
import lime.media.vorbis.VorbisFile;
import lime.media.AudioManager;
import lime.media.AudioSource;
import lime.utils.UInt8Array;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.media.AudioBuffer)
class NativeAudioSource
{
	private static var STREAM_BUFFER_SIZE = 96000;
	#if (native_audio_buffers && !macro)
	private static var STREAM_NUM_BUFFERS = Std.parseInt(haxe.macro.Compiler.getDefine("native_audio_buffers"));
	#else
	private static var STREAM_NUM_BUFFERS = 4;
	#end
	private static var STREAM_TIMER_FREQUENCY = 80;

	private var buffers:Array<ALBuffer>;
	private var bufferTimeBlocks:Array<Float>;
	private var bytesPerSample:Int = 4;
	private var completed:Bool;
	private var dataLength:Int;
	private var format:Int;
	private var handle:ALSource;
	private var lastStreamTimeMs:Int = 0;
	private var length:Null<Int>;
	private var loops:Int;
	private var parent:AudioSource;
	private var playing:Bool;
	private var position:Vector4;
	private var samples:Int;
	private var stream:Bool;
	private var streamScratch:UInt8Array;
	private var streamTimer:Timer;
	private var timer:Timer;

	public function new(parent:AudioSource)
	{
		this.parent = parent;
		position = new Vector4();
	}

	public function dispose():Void
	{
		if (handle != null)
		{
			playing = false;
			if (streamTimer != null)
			{
				streamTimer.stop();
				streamTimer = null;
			}
			if (timer != null)
			{
				timer.stop();
				timer = null;
			}
			AL.sourceStop(handle);
			if (stream)
			{
				var queued:Int = AL.getSourcei(handle, AL.BUFFERS_QUEUED);
				if (queued > 0) AL.sourceUnqueueBuffers(handle, queued);
				if (bufferTimeBlocks != null) bufferTimeBlocks.resize(0);
			}
			AL.sourcei(handle, AL.BUFFER, null);
			AL.deleteSource(handle);
			if (buffers != null)
			{
				for (buffer in buffers)
				{
					if (buffer != null) AL.deleteBuffer(buffer);
				}
				buffers = null;
			}
			streamScratch = null;
			handle = null;
		}
	}

	public function init():Void
	{
		dataLength = 0;
		format = 0;

		if (parent.buffer.channels == 1)
		{
			if (parent.buffer.bitsPerSample == 8) format = AL.FORMAT_MONO8;
			else if (parent.buffer.bitsPerSample == 16) format = AL.FORMAT_MONO16;
		}
		else if (parent.buffer.channels == 2)
		{
			if (parent.buffer.bitsPerSample == 8) format = AL.FORMAT_STEREO8;
			else if (parent.buffer.bitsPerSample == 16) format = AL.FORMAT_STEREO16;
		}

		bytesPerSample = Std.int(parent.buffer.channels * (parent.buffer.bitsPerSample / 8));
		if (bytesPerSample < 1) bytesPerSample = 1;

		if (parent.buffer.__srcVorbisFile != null)
		{
			stream = true;

			var vorbisFile = parent.buffer.__srcVorbisFile;
			#if (lime_vorbis && sys && !macro)
			backend.Paths._vorbisMutex.acquire();
			#end
			var totalPcm:Int = 0;
			try { totalPcm = Int64.toInt(vorbisFile.pcmTotal()); } catch (_:Dynamic) { totalPcm = 0; }
			#if (lime_vorbis && sys && !macro)
			backend.Paths._vorbisMutex.release();
			#end
			dataLength = totalPcm * bytesPerSample;

			buffers = new Array();
			bufferTimeBlocks = new Array();

			for (_ in 0...STREAM_NUM_BUFFERS)
			{
				buffers.push(AL.createBuffer());
			}

			handle = AL.createSource();
		}
		else
		{
			if (parent.buffer.__srcBuffer == null)
			{
				parent.buffer.__srcBuffer = AL.createBuffer();

				if (parent.buffer.__srcBuffer != null)
				{
					AL.bufferData(parent.buffer.__srcBuffer, format, parent.buffer.data, parent.buffer.data.length, parent.buffer.sampleRate);
				}
			}

			dataLength = parent.buffer.data.length;

			handle = AL.createSource();

			if (handle != null)
			{
				AL.sourcei(handle, AL.BUFFER, parent.buffer.__srcBuffer);
			}
		}

		samples = Std.int((dataLength * 8.0) / (parent.buffer.channels * parent.buffer.bitsPerSample));
	}

	public function play():Void
	{
		if (playing || handle == null)
		{
			return;
		}

		playing = true;

		if (stream)
		{
			var time = completed ? 0 : getCurrentTime();
			setCurrentTime(time);

			if (streamTimer != null) streamTimer.stop();
			streamTimer = new Timer(STREAM_TIMER_FREQUENCY);
			streamTimer.run = streamTimer_onRun;
		}
		else
		{
			var time = completed ? 0 : getCurrentTime();
			setCurrentTime(time);
		}
	}

	public function pause():Void
	{
		playing = false;

		if (handle == null) return;
		AL.sourcePause(handle);

		if (streamTimer != null)
		{
			streamTimer.stop();
			streamTimer = null;
		}

		if (timer != null)
		{
			timer.stop();
			timer = null;
		}
	}

	private function readVorbisFileBuffer(vorbisFile:VorbisFile, length:Int):UInt8Array
	{
		#if lime_vorbis
		if (vorbisFile == null || length <= 0) return null;
		if (streamScratch == null || streamScratch.length < length)
			streamScratch = new UInt8Array(length);
		var read = 0;
		var total = 0;
		var readMax = 0;

		while (total < length)
		{
			readMax = 4096;
			if (readMax > length - total)
				readMax = length - total;

			read = vorbisFile.read(streamScratch.buffer, total, readMax);
			if (read > 0)
				total += read;
			else if (read == 0)
				break;
			else
				break; // stop on OV_HOLE / error instead of spinning or queuing silence
		}

		if (total <= 0) return null;
		return (total < streamScratch.length) ? streamScratch.subarray(0, total) : streamScratch;
		#else
		return null;
		#end
	}

	private function refillBuffers(targetBuffers:Array<ALBuffer> = null):Void
	{
		#if lime_vorbis
		if (handle == null || parent == null || parent.buffer == null) return;
		var vorbisFile = parent.buffer.__srcVorbisFile;
		if (vorbisFile == null) return;

		var useBuffers:Array<ALBuffer> = targetBuffers;
		if (useBuffers == null)
		{
			var buffersProcessed:Int = AL.getSourcei(handle, AL.BUFFERS_PROCESSED);
			if (buffersProcessed <= 0) return;

			useBuffers = AL.sourceUnqueueBuffers(handle, buffersProcessed);
			if (useBuffers == null || useBuffers.length == 0) return;

			// Keep bufferTimeBlocks strictly aligned 1:1 with OpenAL's frontmost queued buffer
			if (bufferTimeBlocks != null && bufferTimeBlocks.length > 0)
			{
				var toDrop:Int = useBuffers.length;
				if (toDrop > bufferTimeBlocks.length) toDrop = bufferTimeBlocks.length;
				bufferTimeBlocks.splice(0, toDrop);
			}
		}

		if (useBuffers == null || useBuffers.length == 0) return;

		#if (sys && !macro)
		backend.Paths._vorbisMutex.acquire();
		#end
		var queuedList:Array<ALBuffer> = [];
		try
		{
			// Compare bytes against bytes (pcmTell() returns samples, while dataLength is bytes).
			var posBytes:Int = Int64.toInt(vorbisFile.pcmTell()) * bytesPerSample;
			for (buffer in useBuffers)
			{
				if (buffer == null) continue;
				if (posBytes >= dataLength) break;

				var wantBytes:Int = dataLength - posBytes;
				if (wantBytes > STREAM_BUFFER_SIZE) wantBytes = STREAM_BUFFER_SIZE;
				var chunkStartSec:Float = vorbisFile.timeTell();
				var data:UInt8Array = readVorbisFileBuffer(vorbisFile, wantBytes);
				if (data == null || data.length <= 0) break;

				AL.bufferData(buffer, format, data, data.length, parent.buffer.sampleRate);
				queuedList.push(buffer);
				posBytes += data.length;

				if (bufferTimeBlocks != null)
					bufferTimeBlocks.push(chunkStartSec);
			}
		}
		catch (_:Dynamic) {}
		#if (sys && !macro)
		backend.Paths._vorbisMutex.release();
		#end

		if (queuedList.length > 0)
		{
			AL.sourceQueueBuffers(handle, queuedList.length, queuedList);
			if (playing && handle != null && AL.getSourcei(handle, AL.SOURCE_STATE) == AL.STOPPED)
			{
				#if !macro
				backend.DebugTrace.code('SND:STREAM_UNDERRUN', 'queued=${queuedList.length}');
				#end
				AL.sourcePlay(handle);
			}
		}
		#end
	}

	public function stop():Void
	{
		if (playing && handle != null && AL.getSourcei(handle, AL.SOURCE_STATE) == AL.PLAYING)
		{
			AL.sourceStop(handle);
		}

		playing = false;

		if (streamTimer != null)
		{
			streamTimer.stop();
			streamTimer = null;
		}

		if (timer != null)
		{
			timer.stop();
			timer = null;
		}

		setCurrentTime(0);
	}

	private function streamTimer_onRun():Void
	{
		refillBuffers();
	}

	private function timer_onRun():Void
	{
		if (loops > 0)
		{
			playing = false;
			loops--;
			setCurrentTime(0);
			play();
			return;
		}
		else
		{
			stop();
		}

		completed = true;
		parent.onComplete.dispatch();
	}

	public function getCurrentTime():Int
	{
		if (completed)
		{
			return getLength();
		}
		else if (handle != null)
		{
			if (stream)
			{
				if (bufferTimeBlocks != null && bufferTimeBlocks.length > 0)
				{
					var time = (Std.int(bufferTimeBlocks[0] * 1000) + Std.int(AL.getSourcef(handle, AL.SEC_OFFSET) * 1000)) - parent.offset;
					if (time < 0) time = 0;
					lastStreamTimeMs = time;
					return time;
				}
				return lastStreamTimeMs;
			}
			else
			{
				var offset = AL.getSourcei(handle, AL.BYTE_OFFSET);
				var ratio = (dataLength > 0) ? (offset / dataLength) : 0.0;
				var totalSeconds = (parent.buffer.sampleRate > 0) ? (samples / parent.buffer.sampleRate) : 0.0;
				var time = Std.int(totalSeconds * ratio * 1000) - parent.offset;
				if (time < 0) return 0;
				return time;
			}
		}

		return 0;
	}

	public function setCurrentTime(value:Int):Int
	{
		if (handle != null)
		{
			if (stream)
			{
				AL.sourceStop(handle);

				var seekSec:Float = (value + parent.offset) / 1000.0;
				if (seekSec < 0) seekSec = 0;
				lastStreamTimeMs = (value > 0) ? value : 0;

				var vf = (parent != null && parent.buffer != null) ? parent.buffer.__srcVorbisFile : null;
				if (vf != null)
				{
					#if (lime_vorbis && sys && !macro)
					backend.Paths._vorbisMutex.acquire();
					#end
					try { vf.timeSeek(seekSec); } catch (_:Dynamic) {}
					#if (lime_vorbis && sys && !macro)
					backend.Paths._vorbisMutex.release();
					#end
				}

				// Unqueue every queued buffer first, clear FIFO timestamps, then refill ALL buffers
				var queued:Int = AL.getSourcei(handle, AL.BUFFERS_QUEUED);
				if (queued > 0)
				{
					AL.sourceUnqueueBuffers(handle, queued);
				}
				if (bufferTimeBlocks != null) bufferTimeBlocks.resize(0);
				else bufferTimeBlocks = new Array();

				refillBuffers(buffers);

				if (playing) AL.sourcePlay(handle);
			}
			else if (parent.buffer != null)
			{
				AL.sourceRewind(handle);

				var secondOffset = (value + parent.offset) / 1000;
				var totalSeconds = samples / parent.buffer.sampleRate;

				if (secondOffset < 0) secondOffset = 0;
				if (secondOffset > totalSeconds) secondOffset = totalSeconds;

				var ratio = (totalSeconds > 0) ? (secondOffset / totalSeconds) : 0.0;
				var totalOffset = Std.int(dataLength * ratio);

				AL.sourcei(handle, AL.BYTE_OFFSET, totalOffset);
				if (playing) AL.sourcePlay(handle);
			}
		}

		if (playing)
		{
			if (timer != null)
			{
				timer.stop();
				timer = null;
			}

			var timeRemaining = Std.int((getLength() - value) / getPitch());

			if (timeRemaining > 0)
			{
				completed = false;
				timer = new Timer(timeRemaining);
				timer.run = timer_onRun;
			}
			else
			{
				playing = false;
				completed = true;
			}
		}

		return value;
	}

	public function getGain():Float
	{
		if (handle != null) return AL.getSourcef(handle, AL.GAIN);
		return 1;
	}

	public function setGain(value:Float):Float
	{
		if (handle != null) AL.sourcef(handle, AL.GAIN, value);
		return value;
	}

	public function getLength():Int
	{
		if (length != null) return length;
		return Std.int(samples / parent.buffer.sampleRate * 1000) - parent.offset;
	}

	public function setLength(value:Int):Int
	{
		if (playing && length != value)
		{
			if (timer != null)
			{
				timer.stop();
				timer = null;
			}

			var timeRemaining = Std.int((value - getCurrentTime()) / getPitch());
			if (timeRemaining > 0)
			{
				timer = new Timer(timeRemaining);
				timer.run = timer_onRun;
			}
		}

		return length = value;
	}

	public function getLoops():Int
	{
		return loops;
	}

	public function setLoops(value:Int):Int
	{
		return loops = value;
	}

	public function getPitch():Float
	{
		if (handle != null) return AL.getSourcef(handle, AL.PITCH);
		return 1;
	}

	public function setPitch(value:Float):Float
	{
		if (playing && value != getPitch())
		{
			if (timer != null)
			{
				timer.stop();
				timer = null;
			}

			var timeRemaining = Std.int((getLength() - getCurrentTime()) / value);
			if (timeRemaining > 0)
			{
				timer = new Timer(timeRemaining);
				timer.run = timer_onRun;
			}
		}

		if (handle != null) AL.sourcef(handle, AL.PITCH, value);
		return value;
	}

	public function getPosition():Vector4
	{
		if (handle != null)
		{
			#if !webassembly
			var value = AL.getSource3f(handle, AL.POSITION);
			position.x = value[0];
			position.y = value[1];
			position.z = value[2];
			#end
		}

		return position;
	}

	public function setPosition(value:Vector4):Vector4
	{
		position.x = value.x;
		position.y = value.y;
		position.z = value.z;
		position.w = value.w;

		if (handle != null)
		{
			AL.distanceModel(AL.NONE);
			AL.source3f(handle, AL.POSITION, position.x, position.y, position.z);
		}

		return position;
	}
}
