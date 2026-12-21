package com.ulisegas.ulisegasengine;

import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.graphics.SurfaceTexture;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioTrack;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.media.MediaDataSource;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.media.MediaPlayer;
import android.media.PlaybackParams;
import android.opengl.EGL14;
import android.opengl.GLES11Ext;
import android.opengl.GLES20;
import android.os.Build;
import android.util.Log;
import android.view.Surface;

import java.io.File;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Native Android zero-copy GPU video playback engine for Uli Engine (replaces ~42 MB libvlc.so on Android).
 *
 * Architecture:
 *  - Tier 1 (Hardware): android.media.MediaPlayer -> SurfaceTexture (GL_TEXTURE_EXTERNAL_OES) -> GLES2 FBO blit
 *    directly into OpenFL's RectangleTexture (BitmapData). Supports MP4 (H.264/H.265/MPEG-4), WebM (VP8/VP9),
 *    MKV, 3GP, MOV, APK assets, external storage paths, raw byte[] buffers, seek, loop, volume, and PlaybackParams speed.
 *  - Tier 2 (Built-in Software Fallback): If Tier 1 MediaPlayer hits a hardware decoder error (e.g. high-level H.264
 *    or 60fps/4K rejected by budget SoC VPUs), automatically falls back to MediaExtractor + MediaCodec explicitly
 *    selecting Android's built-in software decoder (c2.android.* / OMX.google.*) + AudioTrack PCM playback.
 *  - Tier 3 (Anti-Softlock Safety): Any unreadable/unsupported container cleanly signals error + ended so gameplay
 *    never freezes or crashes.
 */
public final class AndroidVideoPlayer {
	private static final String TAG = "AndroidVideoPlayer";

	// State bitflags packed into pollState() return value
	private static final int FLAG_OPENING   = 1 << 0;
	private static final int FLAG_PREPARED  = 1 << 1;
	private static final int FLAG_PLAYING   = 1 << 2;
	private static final int FLAG_PAUSED    = 1 << 3;
	private static final int FLAG_ENDED     = 1 << 4;
	private static final int FLAG_ERROR     = 1 << 5;
	private static final int FLAG_SIZE_DIRTY = 1 << 6;
	private static final int FLAG_STOPPED   = 1 << 7;

	private static final AtomicInteger NEXT_HANDLE = new AtomicInteger(1);
	private static final ConcurrentHashMap<Integer, VideoInstance> INSTANCES = new ConcurrentHashMap<>();

	// Shared GLES2 blit resources (bound to the active OpenFL/Lime EGL context)
	private static long sGlContextHandle = 0L;
	private static int sBlitProgram = 0;
	private static int sBlitFbo = 0;
	private static int sBlitVbo = 0;
	private static int sPosLoc = -1;
	private static int sTexLoc = -1;
	private static int sStMatrixLoc = -1;
	private static int sSamplerLoc = -1;

	// Reusable GL-thread scratch arrays for zero per-frame allocations in updateTexture()
	private static final int[] sPrevFbo = new int[1];
	private static final int[] sPrevProg = new int[1];
	private static final int[] sPrevViewport = new int[4];
	private static final int[] sPrevActiveTex = new int[1];
	private static final int[] sPrevTex2D = new int[1];
	private static final int[] sPrevArrayBuf = new int[1];
	private static final int[] sPrevElemBuf = new int[1];
	private static final int[] sPrevPosEnabled = new int[1];
	private static final int[] sPrevTexEnabled = new int[1];
	private static final boolean[] sPrevColorMask = new boolean[4];

	private static final String BLIT_VERT_SHADER =
		"attribute vec2 aPos;\n" +
		"attribute vec2 aTex;\n" +
		"uniform mat4 uSTMatrix;\n" +
		"varying vec2 vTex;\n" +
		"void main() {\n" +
		"    gl_Position = vec4(aPos, 0.0, 1.0);\n" +
		"    vTex = (uSTMatrix * vec4(aTex, 0.0, 1.0)).xy;\n" +
		"}\n";

	private static final String BLIT_FRAG_SHADER =
		"#extension GL_OES_EGL_image_external : require\n" +
		"precision mediump float;\n" +
		"uniform samplerExternalOES uTex;\n" +
		"varying vec2 vTex;\n" +
		"void main() {\n" +
		"    gl_FragColor = vec4(texture2D(uTex, vTex).rgb, 1.0);\n" +
		"}\n";

	// Fullscreen triangle strip: (posX, posY, texU, texV)
	// OpenFL RectangleTexture displays GL row 0 (NDC y=-1) at screen TOP, so y=-1 samples stMatrix(u, 1.0) = video TOP.
	private static final float[] QUAD_VERTS = new float[] {
		-1.0f, -1.0f, 0.0f, 1.0f,
		 1.0f, -1.0f, 1.0f, 1.0f,
		-1.0f,  1.0f, 0.0f, 0.0f,
		 1.0f,  1.0f, 1.0f, 0.0f
	};

	private static final class ByteArrayMediaDataSource extends MediaDataSource {
		private final byte[] data;
		ByteArrayMediaDataSource(byte[] data) {
			this.data = data;
		}
		@Override
		public int readAt(long position, byte[] buffer, int offset, int size) {
			if (data == null || position < 0 || position >= data.length) return -1;
			int avail = (int) Math.min(size, data.length - position);
			if (avail <= 0) return -1;
			System.arraycopy(data, (int) position, buffer, offset, avail);
			return avail;
		}
		@Override
		public long getSize() {
			return data != null ? data.length : 0L;
		}
		@Override
		public void close() {}
	}

	private static final class VideoInstance {
		final int id;
		final Object lock = new Object();

		// Source info (kept for Tier 2 software fallback)
		String sourcePath = null;
		boolean sourceIsAsset = false;
		byte[] sourceBytes = null;

		// Playback state
		volatile boolean looping = false;
		volatile float volume = 1.0f;
		volatile float rate = 1.0f;
		float appliedRate = 1.0f;
		volatile boolean playRequested = false;
		volatile boolean paused = false;
		volatile boolean stopped = false;
		volatile boolean prepared = false;
		volatile boolean opening = false;
		volatile boolean ended = false;
		volatile boolean hasError = false;
		volatile String lastError = "";
		volatile boolean disposed = false;

		volatile int videoWidth = 0;
		volatile int videoHeight = 0;
		volatile boolean sizeDirty = false;
		volatile long durationMs = 0L;
		volatile long swPositionMs = 0L;
		volatile long pendingSeekMs = -1L;

		// GL SurfaceTexture state (created & destroyed on GL thread)
		int oesTexId = 0;
		SurfaceTexture surfaceTexture = null;
		Surface surface = null;
		final AtomicBoolean frameAvailable = new AtomicBoolean(false);
		final float[] stMatrix = new float[16];
		// Tracks OpenFL target GL_TEXTURE_2D after converting from GL_BGRA_EXT to FBO-renderable GL_RGBA
		int configuredTexId = 0;
		int configuredTexW = 0;
		int configuredTexH = 0;
		long configuredGlCtx = 0L;
		boolean loggedFirstBlit = false;

		// Tier 1: Hardware MediaPlayer
		MediaPlayer mediaPlayer = null;
		boolean surfaceAttachedToMp = false;

		// Tier 2: Software MediaCodec fallback
		volatile boolean usingSoftwareFallback = false;
		volatile boolean swAbort = false;
		Thread swThread = null;
		volatile long swSeekRequestMs = -1L;

		VideoInstance(int id) {
			this.id = id;
			android.opengl.Matrix.setIdentityM(stMatrix, 0);
		}

		boolean ensureSurfaceOnGlThread() {
			if (disposed) return false;
			if (surfaceTexture != null && surface != null && oesTexId != 0) return true;
			if (EGL14.eglGetCurrentContext() == EGL14.EGL_NO_CONTEXT) return false;

			int[] tex = new int[1];
			GLES20.glGenTextures(1, tex, 0);
			if (tex[0] == 0) return false;

			oesTexId = tex[0];
			GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, oesTexId);
			GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
			GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
			GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
			GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
			GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, 0);

			surfaceTexture = new SurfaceTexture(oesTexId);
			surfaceTexture.setOnFrameAvailableListener(new SurfaceTexture.OnFrameAvailableListener() {
				@Override
				public void onFrameAvailable(SurfaceTexture st) {
					frameAvailable.set(true);
				}
			});
			surface = new Surface(surfaceTexture);

			synchronized (lock) {
				if (mediaPlayer != null && !surfaceAttachedToMp && !usingSoftwareFallback && !disposed) {
					try {
						mediaPlayer.setSurface(surface);
						surfaceAttachedToMp = true;
					} catch (Throwable t) {
						Log.w(TAG, "setSurface deferred warning: " + t.getMessage());
					}
				}
			}
			return true;
		}

		void applyVolumeLocked() {
			float v = Math.max(0.0f, Math.min(1.0f, volume));
			if (mediaPlayer != null && !usingSoftwareFallback) {
				try {
					mediaPlayer.setVolume(v, v);
				} catch (Throwable ignored) {}
			}
		}

		void applyRateLocked() {
			if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return;
			if (mediaPlayer != null && prepared && !usingSoftwareFallback) {
				float spd = Math.max(0.1f, Math.min(4.0f, rate));
				// Never call setPlaybackParams() when speed hasn't changed (especially default 1.0f):
				// on video-only MP4s (no audio clock), Android's NuPlayer resets its media clock anchor
				// on every setPlaybackParams() call, causing runaway fast-forward playback!
				if (Math.abs(spd - appliedRate) < 0.001f) return;
				try {
					PlaybackParams params = mediaPlayer.getPlaybackParams();
					if (params == null) params = new PlaybackParams();
					boolean wasPlaying = mediaPlayer.isPlaying();
					params.setSpeed(spd);
					mediaPlayer.setPlaybackParams(params);
					appliedRate = spd;
					if (!wasPlaying && paused && mediaPlayer.isPlaying()) {
						mediaPlayer.pause();
					}
				} catch (Throwable ignored) {}
			}
		}

		void releaseMediaPlayerLocked() {
			if (mediaPlayer != null) {
				try { mediaPlayer.setOnPreparedListener(null); } catch (Throwable ignored) {}
				try { mediaPlayer.setOnVideoSizeChangedListener(null); } catch (Throwable ignored) {}
				try { mediaPlayer.setOnCompletionListener(null); } catch (Throwable ignored) {}
				try { mediaPlayer.setOnErrorListener(null); } catch (Throwable ignored) {}
				try { mediaPlayer.setSurface(null); } catch (Throwable ignored) {}
				try { mediaPlayer.stop(); } catch (Throwable ignored) {}
				try { mediaPlayer.reset(); } catch (Throwable ignored) {}
				try { mediaPlayer.release(); } catch (Throwable ignored) {}
				mediaPlayer = null;
				surfaceAttachedToMp = false;
			}
		}

		void stopSoftwareThread() {
			swAbort = true;
			Thread t = swThread;
			swThread = null;
			if (t != null && t != Thread.currentThread()) {
				try { t.interrupt(); } catch (Throwable ignored) {}
				try { t.join(350); } catch (Throwable ignored) {}
			}
		}

		void startSoftwareFallback(final String reason) {
			synchronized (lock) {
				if (disposed || usingSoftwareFallback) return;
				usingSoftwareFallback = true;
				swAbort = false;
				releaseMediaPlayerLocked();
			}
			Log.w(TAG, "Tier 1 MediaPlayer failed (" + reason + "); engaging Tier 2 built-in software MediaCodec fallback...");

			swThread = new Thread(new Runnable() {
				@Override
				public void run() {
					runSoftwareDecodeLoop();
				}
			}, "UliVideoSW-" + id);
			swThread.setDaemon(true);
			swThread.start();
		}

		private File extractCompressedAssetToCache(Context ctx, String assetPath) throws IOException {
			File cacheRoot = new File(ctx.getCacheDir(), "uli_video_assets");
			if (!cacheRoot.exists()) cacheRoot.mkdirs();
			String safeName = Integer.toHexString(assetPath.hashCode()) + "_" + new File(assetPath).getName();
			File outFile = new File(cacheRoot, safeName);
			if (outFile.exists() && outFile.length() > 0) return outFile;
			File tmpFile = new File(cacheRoot, safeName + ".tmp");
			java.io.InputStream in = ctx.getAssets().open(assetPath);
			java.io.FileOutputStream out = new java.io.FileOutputStream(tmpFile);
			try {
				byte[] buf = new byte[65536];
				int read;
				while ((read = in.read(buf)) > 0) {
					out.write(buf, 0, read);
				}
				out.flush();
			} finally {
				try { in.close(); } catch (Throwable ignored) {}
				try { out.close(); } catch (Throwable ignored) {}
			}
			if (!tmpFile.renameTo(outFile)) {
				return tmpFile;
			}
			return outFile;
		}

		private boolean configureExtractorDataSource(MediaExtractor extractor) throws IOException {
			if (sourceBytes != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
				extractor.setDataSource(new ByteArrayMediaDataSource(sourceBytes));
				return true;
			}
			if (sourcePath == null || sourcePath.isEmpty()) return false;
			if (sourceIsAsset) {
				Context ctx = MainActivity.getAppContext();
				if (ctx == null) return false;
				try {
					AssetFileDescriptor afd = ctx.getAssets().openFd(sourcePath);
					try {
						extractor.setDataSource(afd.getFileDescriptor(), afd.getStartOffset(), afd.getLength());
					} finally {
						try { afd.close(); } catch (Throwable ignored) {}
					}
					return true;
				} catch (IOException compressedEx) {
					File cached = extractCompressedAssetToCache(ctx, sourcePath);
					extractor.setDataSource(cached.getAbsolutePath());
					return true;
				}
			}
			extractor.setDataSource(sourcePath);
			return true;
		}

		private static String findSoftwareDecoderName(String mime) {
			try {
				MediaCodecList list = new MediaCodecList(MediaCodecList.REGULAR_CODECS);
				MediaCodecInfo[] infos = list.getCodecInfos();
				String googleSw = null;
				String anySw = null;
				for (MediaCodecInfo info : infos) {
					if (info.isEncoder()) continue;
					String name = info.getName();
					if (name == null) continue;
					String low = name.toLowerCase();
					boolean isSw = low.startsWith("c2.android.") || low.startsWith("omx.google.") || low.contains(".sw.");
					if (!isSw) continue;
					for (String t : info.getSupportedTypes()) {
						if (t.equalsIgnoreCase(mime)) {
							if (low.startsWith("c2.android.")) return name;
							if (low.startsWith("omx.google.")) googleSw = name;
							if (anySw == null) anySw = name;
						}
					}
				}
				return googleSw != null ? googleSw : anySw;
			} catch (Throwable ignored) {
				return null;
			}
		}

		private void runSoftwareDecodeLoop() {
			MediaExtractor vExtractor = null;
			MediaCodec vCodec = null;
			MediaExtractor aExtractor = null;
			MediaCodec aCodec = null;
			AudioTrack audioTrack = null;
			Thread audioThread = null;
			final AtomicBoolean audioStop = new AtomicBoolean(false);

			try {
				// Wait briefly for GL surface if not created yet
				for (int tries = 0; tries < 60 && surface == null && !disposed && !swAbort; tries++) {
					try { Thread.sleep(16); } catch (InterruptedException ignored) { break; }
				}
				if (disposed || swAbort || surface == null) {
					failPlayback("No GL surface available for software video fallback");
					return;
				}

				vExtractor = new MediaExtractor();
				if (!configureExtractorDataSource(vExtractor)) {
					failPlayback("Software fallback could not open source");
					return;
				}

				int videoTrackIdx = -1;
				MediaFormat videoFormat = null;
				int audioTrackIdx = -1;
				MediaFormat audioFormat = null;

				int trackCount = vExtractor.getTrackCount();
				for (int i = 0; i < trackCount; i++) {
					MediaFormat fmt = vExtractor.getTrackFormat(i);
					String mime = fmt.getString(MediaFormat.KEY_MIME);
					if (mime == null) continue;
					if (videoTrackIdx < 0 && mime.startsWith("video/")) {
						videoTrackIdx = i;
						videoFormat = fmt;
					} else if (audioTrackIdx < 0 && mime.startsWith("audio/")) {
						audioTrackIdx = i;
						audioFormat = fmt;
					}
				}

				if (videoTrackIdx < 0 || videoFormat == null) {
					failPlayback("No decodable video track found");
					return;
				}

				vExtractor.selectTrack(videoTrackIdx);
				String vMime = videoFormat.getString(MediaFormat.KEY_MIME);
				int vw = videoFormat.containsKey(MediaFormat.KEY_WIDTH) ? videoFormat.getInteger(MediaFormat.KEY_WIDTH) : 0;
				int vh = videoFormat.containsKey(MediaFormat.KEY_HEIGHT) ? videoFormat.getInteger(MediaFormat.KEY_HEIGHT) : 0;
				int rotation = videoFormat.containsKey(MediaFormat.KEY_ROTATION) ? videoFormat.getInteger(MediaFormat.KEY_ROTATION) : 0;
				if (rotation == 90 || rotation == 270) {
					int tmp = vw; vw = vh; vh = tmp;
				}
				if (videoFormat.containsKey(MediaFormat.KEY_DURATION)) {
					durationMs = videoFormat.getLong(MediaFormat.KEY_DURATION) / 1000L;
				}

				String swDecName = findSoftwareDecoderName(vMime);
				vCodec = (swDecName != null) ? MediaCodec.createByCodecName(swDecName) : MediaCodec.createDecoderByType(vMime);
				vCodec.configure(videoFormat, surface, null, 0);
				vCodec.start();

				if (vw > 0 && vh > 0) {
					videoWidth = vw;
					videoHeight = vh;
					sizeDirty = true;
				}
				prepared = true;

				// Optional software audio decoder thread
				if (audioTrackIdx >= 0 && audioFormat != null) {
					try {
						aExtractor = new MediaExtractor();
						if (configureExtractorDataSource(aExtractor)) {
							aExtractor.selectTrack(audioTrackIdx);
							String aMime = audioFormat.getString(MediaFormat.KEY_MIME);
							String aSwName = findSoftwareDecoderName(aMime);
							aCodec = (aSwName != null) ? MediaCodec.createByCodecName(aSwName) : MediaCodec.createDecoderByType(aMime);
							aCodec.configure(audioFormat, null, null, 0);
							aCodec.start();
							int sr = audioFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE) ? audioFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE) : 44100;
							int ch = audioFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT) ? audioFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT) : 2;
							int chMask = (ch <= 1) ? AudioFormat.CHANNEL_OUT_MONO : AudioFormat.CHANNEL_OUT_STEREO;
							int minBuf = Math.max(4096, AudioTrack.getMinBufferSize(sr, chMask, AudioFormat.ENCODING_PCM_16BIT) * 2);
							audioTrack = new AudioTrack(
								new AudioAttributes.Builder()
									.setUsage(AudioAttributes.USAGE_GAME)
									.setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
									.build(),
								new AudioFormat.Builder()
									.setSampleRate(sr)
									.setChannelMask(chMask)
									.setEncoding(AudioFormat.ENCODING_PCM_16BIT)
									.build(),
								minBuf,
								AudioTrack.MODE_STREAM,
								AudioManager.AUDIO_SESSION_ID_GENERATE
							);
							final MediaExtractor fAEx = aExtractor;
							final MediaCodec fACodec = aCodec;
							final AudioTrack fATrack = audioTrack;
							audioThread = new Thread(new Runnable() {
								@Override
								public void run() {
									runSoftwareAudioLoop(fAEx, fACodec, fATrack, audioStop);
								}
							}, "UliVideoAudioSW-" + id);
							audioThread.setDaemon(true);
							audioThread.start();
						}
					} catch (Throwable atErr) {
						Log.w(TAG, "Software audio track skipped: " + atErr.getMessage());
					}
				}

				MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
				boolean inputEos = false;
				boolean outputEos = false;
				long clockBaseNs = -1L;
				long ptsBaseUs = -1L;

				while (!disposed && !swAbort && !stopped) {
					if (!playRequested || paused) {
						clockBaseNs = -1L;
						ptsBaseUs = -1L;
						try { Thread.sleep(12); } catch (InterruptedException ignored) { break; }
						continue;
					}

					long seekReq = swSeekRequestMs;
					if (seekReq >= 0L) {
						swSeekRequestMs = -1L;
						vExtractor.seekTo(seekReq * 1000L, MediaExtractor.SEEK_TO_CLOSEST_SYNC);
						vCodec.flush();
						inputEos = false;
						outputEos = false;
						clockBaseNs = -1L;
						ptsBaseUs = -1L;
						swPositionMs = seekReq;
					}

					if (!inputEos) {
						int inIdx = vCodec.dequeueInputBuffer(5000);
						if (inIdx >= 0) {
							ByteBuffer inBuf = vCodec.getInputBuffer(inIdx);
							if (inBuf != null) {
								int sampleSize = vExtractor.readSampleData(inBuf, 0);
								if (sampleSize < 0) {
									vCodec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
									inputEos = true;
								} else {
									long pts = vExtractor.getSampleTime();
									vCodec.queueInputBuffer(inIdx, 0, sampleSize, pts, 0);
									vExtractor.advance();
								}
							}
						}
					}

					int outIdx = vCodec.dequeueOutputBuffer(info, 8000);
					if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
						MediaFormat outFmt = vCodec.getOutputFormat();
						int ow = outFmt.containsKey(MediaFormat.KEY_WIDTH) ? outFmt.getInteger(MediaFormat.KEY_WIDTH) : videoWidth;
						int oh = outFmt.containsKey(MediaFormat.KEY_HEIGHT) ? outFmt.getInteger(MediaFormat.KEY_HEIGHT) : videoHeight;
						if (outFmt.containsKey("crop-right") && outFmt.containsKey("crop-left")) {
							ow = outFmt.getInteger("crop-right") - outFmt.getInteger("crop-left") + 1;
						}
						if (outFmt.containsKey("crop-bottom") && outFmt.containsKey("crop-top")) {
							oh = outFmt.getInteger("crop-bottom") - outFmt.getInteger("crop-top") + 1;
						}
						if (ow > 0 && oh > 0 && (ow != videoWidth || oh != videoHeight)) {
							videoWidth = ow;
							videoHeight = oh;
							sizeDirty = true;
						}
					} else if (outIdx >= 0) {
						boolean eosFlag = (info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0;
						boolean render = info.size > 0;
						if (render) {
							long ptsUs = info.presentationTimeUs;
							swPositionMs = ptsUs / 1000L;
							long nowNs = System.nanoTime();
							if (clockBaseNs < 0L) {
								clockBaseNs = nowNs;
								ptsBaseUs = ptsUs;
							} else {
								float spd = Math.max(0.1f, Math.min(4.0f, rate));
								long targetNs = clockBaseNs + (long) (((ptsUs - ptsBaseUs) * 1000.0) / spd);
								long waitMs = (targetNs - nowNs) / 1000000L;
								if (waitMs > 2L && waitMs < 2000L) {
									try { Thread.sleep(waitMs); } catch (InterruptedException ignored) { break; }
								} else if (waitMs < -250L) {
									// Resync clock after hiccup
									clockBaseNs = System.nanoTime();
									ptsBaseUs = ptsUs;
								}
							}
						}
						vCodec.releaseOutputBuffer(outIdx, render);
						if (eosFlag) {
							if (looping && !disposed && !swAbort && !stopped) {
								vExtractor.seekTo(0L, MediaExtractor.SEEK_TO_CLOSEST_SYNC);
								vCodec.flush();
								inputEos = false;
								clockBaseNs = -1L;
								ptsBaseUs = -1L;
								swPositionMs = 0L;
							} else {
								outputEos = true;
								break;
							}
						}
					}
				}

				if (outputEos && !disposed && !swAbort && !stopped) {
					ended = true;
				}
			} catch (Throwable t) {
				Log.e(TAG, "Tier 2 software MediaCodec fallback error: " + t.getMessage(), t);
				failPlayback("Software fallback error: " + t.getMessage());
			} finally {
				audioStop.set(true);
				if (audioThread != null) {
					try { audioThread.interrupt(); } catch (Throwable ignored) {}
					try { audioThread.join(250); } catch (Throwable ignored) {}
				}
				if (audioTrack != null) {
					try { audioTrack.stop(); } catch (Throwable ignored) {}
					try { audioTrack.release(); } catch (Throwable ignored) {}
				}
				if (aCodec != null) {
					try { aCodec.stop(); } catch (Throwable ignored) {}
					try { aCodec.release(); } catch (Throwable ignored) {}
				}
				if (aExtractor != null) {
					try { aExtractor.release(); } catch (Throwable ignored) {}
				}
				if (vCodec != null) {
					try { vCodec.stop(); } catch (Throwable ignored) {}
					try { vCodec.release(); } catch (Throwable ignored) {}
				}
				if (vExtractor != null) {
					try { vExtractor.release(); } catch (Throwable ignored) {}
				}
			}
		}

		private void runSoftwareAudioLoop(MediaExtractor aExtractor, MediaCodec aCodec, AudioTrack audioTrack, AtomicBoolean audioStop) {
			MediaCodec.BufferInfo aInfo = new MediaCodec.BufferInfo();
			boolean inEos = false;
			boolean trackPlaying = false;
			float lastVol = -1.0f;
			byte[] pcmScratch = new byte[8192];
			try {
				while (!disposed && !swAbort && !stopped && !audioStop.get()) {
					if (!playRequested || paused) {
						if (trackPlaying) {
							try { audioTrack.pause(); } catch (Throwable ignored) {}
							trackPlaying = false;
						}
						try { Thread.sleep(12); } catch (InterruptedException ignored) { break; }
						continue;
					}
					if (!trackPlaying) {
						try { audioTrack.play(); } catch (Throwable ignored) {}
						trackPlaying = true;
					}
					float curVol = Math.max(0.0f, Math.min(1.0f, volume));
					if (Math.abs(curVol - lastVol) > 0.005f) {
						try { audioTrack.setVolume(curVol); } catch (Throwable ignored) {}
						lastVol = curVol;
					}
					if (!inEos) {
						int inIdx = aCodec.dequeueInputBuffer(5000);
						if (inIdx >= 0) {
							ByteBuffer inBuf = aCodec.getInputBuffer(inIdx);
							if (inBuf != null) {
								int sz = aExtractor.readSampleData(inBuf, 0);
								if (sz < 0) {
									aCodec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
									inEos = true;
								} else {
									aCodec.queueInputBuffer(inIdx, 0, sz, aExtractor.getSampleTime(), 0);
									aExtractor.advance();
								}
							}
						}
					}
					int outIdx = aCodec.dequeueOutputBuffer(aInfo, 5000);
					if (outIdx >= 0) {
						if (aInfo.size > 0) {
							ByteBuffer outBuf = aCodec.getOutputBuffer(outIdx);
							if (outBuf != null) {
								outBuf.position(aInfo.offset);
								outBuf.limit(aInfo.offset + aInfo.size);
								if (pcmScratch.length < aInfo.size) pcmScratch = new byte[aInfo.size];
								outBuf.get(pcmScratch, 0, aInfo.size);
								audioTrack.write(pcmScratch, 0, aInfo.size);
							}
						}
						aCodec.releaseOutputBuffer(outIdx, false);
						if ((aInfo.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
							if (looping && !disposed && !swAbort && !stopped) {
								aExtractor.seekTo(0L, MediaExtractor.SEEK_TO_CLOSEST_SYNC);
								aCodec.flush();
								inEos = false;
							} else {
								break;
							}
						}
					}
				}
			} catch (Throwable ignored) {}
		}

		void failPlayback(String msg) {
			lastError = msg != null ? msg : "Unknown video error";
			hasError = true;
			ended = true;
		}
	}

	// ==================== GLES2 OES -> 2D BLITTER ====================

	private static int compileShader(int type, String src) {
		int shader = GLES20.glCreateShader(type);
		if (shader == 0) return 0;
		GLES20.glShaderSource(shader, src);
		GLES20.glCompileShader(shader);
		int[] status = new int[1];
		GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, status, 0);
		if (status[0] == 0) {
			Log.e(TAG, "Shader compile error: " + GLES20.glGetShaderInfoLog(shader));
			GLES20.glDeleteShader(shader);
			return 0;
		}
		return shader;
	}

	private static boolean ensureBlitProgramOnGlThread() {
		android.opengl.EGLContext ctx = EGL14.eglGetCurrentContext();
		if (ctx == null || ctx == EGL14.EGL_NO_CONTEXT) return false;
		long ctxHandle = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) ? ctx.getNativeHandle() : ctx.hashCode();
		if (sBlitProgram != 0 && sGlContextHandle == ctxHandle) {
			return true;
		}
		// Reset stale IDs if EGL context changed (e.g. app resume)
		sGlContextHandle = ctxHandle;
		sBlitProgram = 0;
		sBlitFbo = 0;
		sBlitVbo = 0;

		int vs = compileShader(GLES20.GL_VERTEX_SHADER, BLIT_VERT_SHADER);
		int fs = compileShader(GLES20.GL_FRAGMENT_SHADER, BLIT_FRAG_SHADER);
		if (vs == 0 || fs == 0) {
			if (vs != 0) GLES20.glDeleteShader(vs);
			if (fs != 0) GLES20.glDeleteShader(fs);
			return false;
		}
		int prog = GLES20.glCreateProgram();
		GLES20.glAttachShader(prog, vs);
		GLES20.glAttachShader(prog, fs);
		GLES20.glLinkProgram(prog);
		int[] linkStatus = new int[1];
		GLES20.glGetProgramiv(prog, GLES20.GL_LINK_STATUS, linkStatus, 0);
		GLES20.glDeleteShader(vs);
		GLES20.glDeleteShader(fs);
		if (linkStatus[0] == 0) {
			Log.e(TAG, "Blit program link error: " + GLES20.glGetProgramInfoLog(prog));
			GLES20.glDeleteProgram(prog);
			return false;
		}

		sBlitProgram = prog;
		sPosLoc = GLES20.glGetAttribLocation(prog, "aPos");
		sTexLoc = GLES20.glGetAttribLocation(prog, "aTex");
		sStMatrixLoc = GLES20.glGetUniformLocation(prog, "uSTMatrix");
		sSamplerLoc = GLES20.glGetUniformLocation(prog, "uTex");

		int[] fboArr = new int[1];
		GLES20.glGenFramebuffers(1, fboArr, 0);
		sBlitFbo = fboArr[0];

		int[] vboArr = new int[1];
		GLES20.glGenBuffers(1, vboArr, 0);
		sBlitVbo = vboArr[0];

		int[] prevBuf = new int[1];
		GLES20.glGetIntegerv(GLES20.GL_ARRAY_BUFFER_BINDING, prevBuf, 0);
		GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, sBlitVbo);
		FloatBuffer fb = ByteBuffer.allocateDirect(QUAD_VERTS.length * 4)
			.order(ByteOrder.nativeOrder())
			.asFloatBuffer();
		fb.put(QUAD_VERTS).position(0);
		GLES20.glBufferData(GLES20.GL_ARRAY_BUFFER, QUAD_VERTS.length * 4, fb, GLES20.GL_STATIC_DRAW);
		GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, prevBuf[0]);

		return sBlitProgram != 0 && sBlitFbo != 0 && sBlitVbo != 0;
	}

	// ==================== JNI ENTRY POINTS ====================

	public static int create() {
		int id = NEXT_HANDLE.getAndIncrement();
		INSTANCES.put(id, new VideoInstance(id));
		return id;
	}

	public static boolean loadFile(int handle, String path, boolean isAsset, boolean loop) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || path == null || path.isEmpty()) return false;
		return startLoad(inst, path, isAsset, null, loop);
	}

	public static boolean loadBytes(int handle, byte[] bytes, boolean loop) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || bytes == null || bytes.length == 0) return false;
		return startLoad(inst, null, false, bytes, loop);
	}

	private static boolean startLoad(final VideoInstance inst, String path, boolean isAsset, byte[] bytes, boolean loop) {
		inst.stopSoftwareThread();
		synchronized (inst.lock) {
			if (inst.disposed) return false;
			inst.releaseMediaPlayerLocked();
			inst.usingSoftwareFallback = false;
			inst.sourcePath = path;
			inst.sourceIsAsset = isAsset;
			inst.sourceBytes = bytes;
			inst.looping = loop;
			inst.appliedRate = 1.0f;
			inst.opening = true;
			inst.prepared = false;
			inst.ended = false;
			inst.stopped = false;
			inst.paused = false;
			inst.hasError = false;
			inst.lastError = "";
			inst.videoWidth = 0;
			inst.videoHeight = 0;
			inst.sizeDirty = false;
			inst.durationMs = 0L;
			inst.swPositionMs = 0L;
			inst.pendingSeekMs = -1L;
			inst.frameAvailable.set(false);
			inst.configuredTexId = 0;
			inst.configuredTexW = 0;
			inst.configuredTexH = 0;
			inst.configuredGlCtx = 0L;
			inst.loggedFirstBlit = false;
		}
		Log.i(TAG, "startLoad handle=" + inst.id + " path=" + path + " isAsset=" + isAsset + " loop=" + loop);

		// Create SurfaceTexture now if EGL is current (otherwise lazily on first updateTexture call)
		inst.ensureSurfaceOnGlThread();

		try {
			final MediaPlayer mp = new MediaPlayer();
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
				mp.setAudioAttributes(new AudioAttributes.Builder()
					.setUsage(AudioAttributes.USAGE_GAME)
					.setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
					.build());
			} else {
				mp.setAudioStreamType(AudioManager.STREAM_MUSIC);
			}
			mp.setLooping(loop);

			if (bytes != null) {
				if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
					mp.setDataSource(new ByteArrayMediaDataSource(bytes));
				} else {
					mp.release();
					inst.failPlayback("Bytes MediaDataSource requires Android 6+");
					return false;
				}
			} else if (isAsset) {
				Context ctx = MainActivity.getAppContext();
				if (ctx == null) {
					mp.release();
					inst.failPlayback("Android Context not ready");
					return false;
				}
				try {
					AssetFileDescriptor afd = ctx.getAssets().openFd(path);
					try {
						mp.setDataSource(afd.getFileDescriptor(), afd.getStartOffset(), afd.getLength());
					} finally {
						try { afd.close(); } catch (Throwable ignored) {}
					}
				} catch (IOException compressedEx) {
					// APK assets compressed with Deflate-9 cannot use openFd directly; cache uncompressed once
					File cached = inst.extractCompressedAssetToCache(ctx, path);
					mp.setDataSource(cached.getAbsolutePath());
				}
			} else {
				File f = new File(path);
				if (!f.exists() || !f.canRead()) {
					mp.release();
					inst.failPlayback("Video file not found: " + path);
					return false;
				}
				mp.setDataSource(path);
			}

			mp.setOnVideoSizeChangedListener(new MediaPlayer.OnVideoSizeChangedListener() {
				@Override
				public void onVideoSizeChanged(MediaPlayer player, int width, int height) {
					if (inst.disposed || inst.usingSoftwareFallback) return;
					if (width > 0 && height > 0 && (width != inst.videoWidth || height != inst.videoHeight)) {
						inst.videoWidth = width;
						inst.videoHeight = height;
						inst.sizeDirty = true;
					}
				}
			});

			mp.setOnPreparedListener(new MediaPlayer.OnPreparedListener() {
				@Override
				public void onPrepared(MediaPlayer player) {
					synchronized (inst.lock) {
						if (inst.disposed || inst.usingSoftwareFallback || inst.mediaPlayer != player) return;
						int w = player.getVideoWidth();
						int h = player.getVideoHeight();
						if (w > 0 && h > 0 && (w != inst.videoWidth || h != inst.videoHeight)) {
							inst.videoWidth = w;
							inst.videoHeight = h;
							inst.sizeDirty = true;
						}
						try {
							int dur = player.getDuration();
							if (dur > 0) inst.durationMs = dur;
						} catch (Throwable ignored) {}
						inst.prepared = true;
						Log.i(TAG, "onPrepared handle=" + inst.id + " size=" + inst.videoWidth + "x" + inst.videoHeight + " durMs=" + inst.durationMs + " hasSurf=" + (inst.surface != null));
						if (inst.surface != null && !inst.surfaceAttachedToMp) {
							try {
								player.setSurface(inst.surface);
								inst.surfaceAttachedToMp = true;
							} catch (Throwable t) {
								Log.w(TAG, "setSurface in onPrepared warning: " + t.getMessage());
							}
						}
						inst.applyVolumeLocked();
						if (inst.pendingSeekMs >= 0L) {
							try { player.seekTo((int) inst.pendingSeekMs); } catch (Throwable ignored) {}
							inst.pendingSeekMs = -1L;
						}
						if (inst.playRequested && !inst.paused && !inst.stopped) {
							try {
								player.start();
								inst.applyRateLocked();
							} catch (Throwable t) {
								Log.w(TAG, "MediaPlayer start failed in onPrepared: " + t.getMessage());
								inst.startSoftwareFallback("start failed: " + t.getMessage());
							}
						}
					}
				}
			});

			mp.setOnCompletionListener(new MediaPlayer.OnCompletionListener() {
				@Override
				public void onCompletion(MediaPlayer player) {
					synchronized (inst.lock) {
						if (inst.disposed || inst.usingSoftwareFallback || inst.mediaPlayer != player) return;
						if (inst.looping && !inst.stopped) {
							try {
								player.seekTo(0);
								player.start();
								return;
							} catch (Throwable ignored) {}
						}
						inst.ended = true;
					}
				}
			});

			mp.setOnErrorListener(new MediaPlayer.OnErrorListener() {
				@Override
				public boolean onError(MediaPlayer player, int what, int extra) {
					if (inst.disposed) return true;
					inst.startSoftwareFallback("MediaPlayer error what=" + what + " extra=" + extra);
					return true;
				}
			});

			synchronized (inst.lock) {
				if (inst.disposed) {
					mp.release();
					return false;
				}
				inst.mediaPlayer = mp;
				if (inst.surface != null) {
					mp.setSurface(inst.surface);
					inst.surfaceAttachedToMp = true;
				}
			}

			mp.prepareAsync();
			return true;
		} catch (Throwable t) {
			Log.w(TAG, "Tier 1 MediaPlayer setup exception (" + t.getMessage() + "), trying Tier 2 software fallback");
			inst.startSoftwareFallback("setup exception: " + t.getMessage());
			return true;
		}
	}

	public static boolean play(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return false;
		synchronized (inst.lock) {
			if (!inst.paused && inst.playRequested && !inst.stopped && !inst.ended
					&& !inst.usingSoftwareFallback && inst.mediaPlayer != null && inst.prepared) {
				try {
					if (inst.mediaPlayer.isPlaying()) return true;
				} catch (Throwable ignored) {}
			}
			inst.playRequested = true;
			inst.paused = false;
			inst.stopped = false;
			inst.ended = false;
			if (!inst.usingSoftwareFallback && inst.mediaPlayer != null && inst.prepared) {
				try {
					inst.applyVolumeLocked();
					if (!inst.mediaPlayer.isPlaying()) {
						inst.mediaPlayer.start();
					}
					inst.applyRateLocked();
				} catch (Throwable t) {
					inst.startSoftwareFallback("play failed: " + t.getMessage());
				}
			}
		}
		return true;
	}

	public static void pause(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return;
		synchronized (inst.lock) {
			if (inst.paused) return;
			inst.paused = true;
			if (!inst.usingSoftwareFallback && inst.mediaPlayer != null && inst.prepared) {
				try {
					if (inst.mediaPlayer.isPlaying()) inst.mediaPlayer.pause();
				} catch (Throwable ignored) {}
			}
		}
	}

	public static void resume(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return;
		synchronized (inst.lock) {
			// Match libvlc_media_player_set_pause(0): strictly no-op when not paused
			// (many Lua mods call video.resume() every frame inside onUpdate/onUpdatePost).
			if (!inst.paused) return;
			inst.paused = false;
			inst.playRequested = true;
			if (!inst.usingSoftwareFallback && inst.mediaPlayer != null && inst.prepared && !inst.stopped) {
				try {
					if (!inst.mediaPlayer.isPlaying()) inst.mediaPlayer.start();
					inst.applyRateLocked();
				} catch (Throwable ignored) {}
			}
		}
	}

	public static void stop(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return;
		synchronized (inst.lock) {
			inst.stopped = true;
			inst.playRequested = false;
			inst.paused = false;
			if (!inst.usingSoftwareFallback && inst.mediaPlayer != null && inst.prepared) {
				try {
					if (inst.mediaPlayer.isPlaying()) inst.mediaPlayer.pause();
					inst.mediaPlayer.seekTo(0);
				} catch (Throwable ignored) {}
			}
		}
		if (inst.usingSoftwareFallback) {
			inst.stopSoftwareThread();
		}
	}

	public static void setVolume(int handle, float vol) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return;
		synchronized (inst.lock) {
			inst.volume = Math.max(0.0f, Math.min(1.0f, vol));
			inst.applyVolumeLocked();
		}
	}

	public static void setRate(int handle, float spd) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return;
		synchronized (inst.lock) {
			inst.rate = Math.max(0.1f, Math.min(4.0f, spd));
			inst.applyRateLocked();
		}
	}

	public static void setTimeMs(int handle, int timeMs) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return;
		long target = Math.max(0, timeMs);
		synchronized (inst.lock) {
			if (inst.usingSoftwareFallback) {
				inst.swSeekRequestMs = target;
			} else if (inst.mediaPlayer != null && inst.prepared) {
				try {
					if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
						inst.mediaPlayer.seekTo(target, MediaPlayer.SEEK_CLOSEST);
					} else {
						inst.mediaPlayer.seekTo((int) target);
					}
				} catch (Throwable ignored) {}
			} else {
				inst.pendingSeekMs = target;
			}
		}
	}

	public static int getTimeMs(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return 0;
		if (inst.usingSoftwareFallback) return (int) inst.swPositionMs;
		synchronized (inst.lock) {
			if (inst.mediaPlayer != null && inst.prepared) {
				try { return Math.max(0, inst.mediaPlayer.getCurrentPosition()); }
				catch (Throwable ignored) {}
			}
		}
		return 0;
	}

	public static int getDurationMs(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return 0;
		return (int) Math.max(0L, inst.durationMs);
	}

	public static int getWidth(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		return (inst != null) ? inst.videoWidth : 0;
	}

	public static int getHeight(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		return (inst != null) ? inst.videoHeight : 0;
	}

	public static String getLastError(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		return (inst != null && inst.lastError != null) ? inst.lastError : "";
	}

	public static int pollState(int handle) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return 0;

		// Ensure SurfaceTexture exists once EGL is current
		if (inst.surface == null) {
			inst.ensureSurfaceOnGlThread();
		}

		int flags = 0;
		if (inst.opening) flags |= FLAG_OPENING;
		if (inst.prepared) flags |= FLAG_PREPARED;
		if (inst.paused) flags |= FLAG_PAUSED;
		if (inst.stopped) flags |= FLAG_STOPPED;
		if (inst.ended) flags |= FLAG_ENDED;
		if (inst.hasError) flags |= FLAG_ERROR;
		if (inst.sizeDirty) {
			flags |= FLAG_SIZE_DIRTY;
			inst.sizeDirty = false;
		}
		if (inst.prepared && inst.playRequested && !inst.paused && !inst.stopped && !inst.ended) {
			flags |= FLAG_PLAYING;
		}
		return flags;
	}

	/**
	 * Zero-copy GPU blit from Android SurfaceTexture (GL_TEXTURE_EXTERNAL_OES) into OpenFL's RectangleTexture.
	 * MUST be called on the OpenGL render thread. Saves & restores all modified GLES2 state cleanly.
	 * Returns true if a new frame was blitted into targetGlTexId.
	 */
	public static boolean updateTexture(int handle, int targetGlTexId, int targetWidth, int targetHeight) {
		VideoInstance inst = INSTANCES.get(handle);
		if (inst == null || inst.disposed) return false;
		if (!inst.ensureSurfaceOnGlThread()) return false;
		if (!inst.frameAvailable.compareAndSet(true, false)) return false;
		if (targetGlTexId <= 0 || targetWidth <= 0 || targetHeight <= 0) {
			// Consume frame so SurfaceTexture queue never stalls
			try { inst.surfaceTexture.updateTexImage(); } catch (Throwable ignored) {}
			return false;
		}
		if (!ensureBlitProgramOnGlThread()) return false;

		try {
			inst.surfaceTexture.updateTexImage();
			inst.surfaceTexture.getTransformMatrix(inst.stMatrix);
		} catch (Throwable t) {
			Log.w(TAG, "updateTexImage warning: " + t.getMessage());
			return false;
		}

		// Save ALL GLES2 state touched by our blit pass so OpenFL Context3D's state cache remains 100% consistent
		final int[] prevFbo = sPrevFbo;
		final int[] prevProg = sPrevProg;
		final int[] prevViewport = sPrevViewport;
		final int[] prevActiveTex = sPrevActiveTex;
		final int[] prevTex2D = sPrevTex2D;
		final int[] prevArrayBuf = sPrevArrayBuf;
		final int[] prevElemBuf = sPrevElemBuf;
		final int[] prevPosEnabled = sPrevPosEnabled;
		final int[] prevTexEnabled = sPrevTexEnabled;
		final boolean[] prevColorMask = sPrevColorMask;

		GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, prevFbo, 0);
		GLES20.glGetIntegerv(GLES20.GL_CURRENT_PROGRAM, prevProg, 0);
		GLES20.glGetIntegerv(GLES20.GL_VIEWPORT, prevViewport, 0);
		GLES20.glGetIntegerv(GLES20.GL_ACTIVE_TEXTURE, prevActiveTex, 0);
		GLES20.glGetIntegerv(GLES20.GL_ARRAY_BUFFER_BINDING, prevArrayBuf, 0);
		GLES20.glGetIntegerv(GLES20.GL_ELEMENT_ARRAY_BUFFER_BINDING, prevElemBuf, 0);
		GLES20.glGetBooleanv(GLES20.GL_COLOR_WRITEMASK, prevColorMask, 0);
		boolean prevScissor = GLES20.glIsEnabled(GLES20.GL_SCISSOR_TEST);
		boolean prevBlend = GLES20.glIsEnabled(GLES20.GL_BLEND);
		boolean prevCull = GLES20.glIsEnabled(GLES20.GL_CULL_FACE);
		boolean prevDepth = GLES20.glIsEnabled(GLES20.GL_DEPTH_TEST);
		boolean prevStencil = GLES20.glIsEnabled(GLES20.GL_STENCIL_TEST);
		if (sPosLoc >= 0) GLES20.glGetVertexAttribiv(sPosLoc, GLES20.GL_VERTEX_ATTRIB_ARRAY_ENABLED, prevPosEnabled, 0);
		if (sTexLoc >= 0) GLES20.glGetVertexAttribiv(sTexLoc, GLES20.GL_VERTEX_ATTRIB_ARRAY_ENABLED, prevTexEnabled, 0);

		GLES20.glActiveTexture(GLES20.GL_TEXTURE0);
		GLES20.glGetIntegerv(GLES20.GL_TEXTURE_BINDING_2D, prevTex2D, 0);

		// OpenFL allocates RectangleTexture with GL_BGRA_EXT on OpenGL ES (EXT_texture_format_BGRA8888),
		// which is NOT FBO color-renderable on Adreno/Mali GPUs (returns GL_FRAMEBUFFER_INCOMPLETE_ATTACHMENT
		// and silently discards all blits!). Re-specify target storage once as standard GL_RGBA so the FBO
		// is 100% color-renderable and samples with exact RGBA channel order.
		if (inst.configuredTexId != targetGlTexId || inst.configuredTexW != targetWidth
			|| inst.configuredTexH != targetHeight || inst.configuredGlCtx != sGlContextHandle) {
			GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, targetGlTexId);
			GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, targetWidth, targetHeight, 0,
				GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null);
			GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
			GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
			GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
			GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
			GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0);
			inst.configuredTexId = targetGlTexId;
			inst.configuredTexW = targetWidth;
			inst.configuredTexH = targetHeight;
			inst.configuredGlCtx = sGlContextHandle;
		}

		// Bind target FBO & verify attachment completeness before drawing OES quad
		GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, sBlitFbo);
		GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, targetGlTexId, 0);
		int fboStatus = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER);
		if (fboStatus != GLES20.GL_FRAMEBUFFER_COMPLETE) {
			// Retry once after explicitly re-specifying GL_RGBA storage in case OpenFL re-uploaded the texture
			GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, 0, 0);
			GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, targetGlTexId);
			GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, targetWidth, targetHeight, 0,
				GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null);
			GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0);
			GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, targetGlTexId, 0);
			fboStatus = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER);
		}
		boolean blitted = false;
		if (fboStatus == GLES20.GL_FRAMEBUFFER_COMPLETE) {
			GLES20.glViewport(0, 0, targetWidth, targetHeight);
			GLES20.glDisable(GLES20.GL_SCISSOR_TEST);
			GLES20.glDisable(GLES20.GL_BLEND);
			GLES20.glDisable(GLES20.GL_CULL_FACE);
			GLES20.glDisable(GLES20.GL_DEPTH_TEST);
			GLES20.glDisable(GLES20.GL_STENCIL_TEST);
			GLES20.glColorMask(true, true, true, true);

			GLES20.glUseProgram(sBlitProgram);
			GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, inst.oesTexId);
			GLES20.glUniform1i(sSamplerLoc, 0);
			GLES20.glUniformMatrix4fv(sStMatrixLoc, 1, false, inst.stMatrix, 0);

			GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, sBlitVbo);
			GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, 0);
			if (sPosLoc >= 0) {
				GLES20.glEnableVertexAttribArray(sPosLoc);
				GLES20.glVertexAttribPointer(sPosLoc, 2, GLES20.GL_FLOAT, false, 16, 0);
			}
			if (sTexLoc >= 0) {
				GLES20.glEnableVertexAttribArray(sTexLoc);
				GLES20.glVertexAttribPointer(sTexLoc, 2, GLES20.GL_FLOAT, false, 16, 8);
			}

			GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4);
			GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, 0);
			blitted = true;
			if (!inst.loggedFirstBlit) {
				inst.loggedFirstBlit = true;
				Log.i(TAG, "First frame blitted OK handle=" + inst.id + " tex=" + targetGlTexId + " (" + targetWidth + "x" + targetHeight + ")");
			}
		} else {
			Log.e(TAG, "Blit FBO incomplete: 0x" + Integer.toHexString(fboStatus)
				+ " tex=" + targetGlTexId + " (" + targetWidth + "x" + targetHeight + ")");
		}

		// Detach color attachment & restore ALL saved GLES2 state
		GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, 0, 0);
		GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, prevFbo[0]);

		if (sPosLoc >= 0 && prevPosEnabled[0] == 0) GLES20.glDisableVertexAttribArray(sPosLoc);
		if (sTexLoc >= 0 && prevTexEnabled[0] == 0) GLES20.glDisableVertexAttribArray(sTexLoc);
		GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, prevArrayBuf[0]);
		GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, prevElemBuf[0]);
		GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, prevTex2D[0]);
		GLES20.glActiveTexture(prevActiveTex[0]);
		GLES20.glUseProgram(prevProg[0]);
		GLES20.glViewport(prevViewport[0], prevViewport[1], prevViewport[2], prevViewport[3]);
		GLES20.glColorMask(prevColorMask[0], prevColorMask[1], prevColorMask[2], prevColorMask[3]);
		if (prevScissor) GLES20.glEnable(GLES20.GL_SCISSOR_TEST); else GLES20.glDisable(GLES20.GL_SCISSOR_TEST);
		if (prevBlend) GLES20.glEnable(GLES20.GL_BLEND); else GLES20.glDisable(GLES20.GL_BLEND);
		if (prevCull) GLES20.glEnable(GLES20.GL_CULL_FACE); else GLES20.glDisable(GLES20.GL_CULL_FACE);
		if (prevDepth) GLES20.glEnable(GLES20.GL_DEPTH_TEST); else GLES20.glDisable(GLES20.GL_DEPTH_TEST);
		if (prevStencil) GLES20.glEnable(GLES20.GL_STENCIL_TEST); else GLES20.glDisable(GLES20.GL_STENCIL_TEST);

		return blitted;
	}

	public static void dispose(int handle) {
		VideoInstance inst = INSTANCES.remove(handle);
		if (inst == null) return;
		inst.disposed = true;
		inst.stopSoftwareThread();
		synchronized (inst.lock) {
			inst.releaseMediaPlayerLocked();
			inst.sourceBytes = null;
		}
		if (inst.surface != null) {
			try { inst.surface.release(); } catch (Throwable ignored) {}
			inst.surface = null;
		}
		if (inst.surfaceTexture != null) {
			try { inst.surfaceTexture.setOnFrameAvailableListener(null); } catch (Throwable ignored) {}
			try { inst.surfaceTexture.release(); } catch (Throwable ignored) {}
			inst.surfaceTexture = null;
		}
		if (inst.oesTexId != 0) {
			if (EGL14.eglGetCurrentContext() != EGL14.EGL_NO_CONTEXT) {
				try {
					int[] tex = new int[] { inst.oesTexId };
					GLES20.glDeleteTextures(1, tex, 0);
				} catch (Throwable ignored) {}
			}
			inst.oesTexId = 0;
		}
	}
}
