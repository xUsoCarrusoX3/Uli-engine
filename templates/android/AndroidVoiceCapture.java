package com.ulisegas.ulisegasengine;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.os.Build;
import android.util.Base64;
import android.util.Log;

import java.util.concurrent.ConcurrentLinkedQueue;

/**
 * Low-latency 16 kHz mono IMA-ADPCM microphone capture for Uli Engine Voice Chat on Android.
 * Uses standard MIC source (NEVER VOICE_COMMUNICATION) so Android keeps Hi-Fi stereo media routing
 * instead of downgrading game audio to tinny mono call/SCO quality.
 */
public class AndroidVoiceCapture {
	private static final String TAG = "UliVoiceCapture";
	private static final int SAMPLE_RATE = 16000;
	private static final int FRAME_SAMPLES = 320; // 20 ms @ 16 kHz
	private static final int MAX_QUEUED_FRAMES = 10;

	private static final int[] IMA_STEP_TABLE = new int[] {
		7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
		34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143,
		157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
		724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
		3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
		15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
	};

	private static final int[] IMA_INDEX_TABLE = new int[] {
		-1, -1, -1, -1, 2, 4, 6, 8,
		-1, -1, -1, -1, 2, 4, 6, 8
	};

	private static final Object lock = new Object();
	private static volatile boolean running = false;
	private static volatile float currentLevel = 0.0f;
	private static volatile float micGain = 1.0f;
	private static volatile String lastError = "";

	public static void setMicGain(float gain) {
		if (Float.isNaN(gain) || Float.isInfinite(gain)) gain = 1.0f;
		if (gain < 0.5f) gain = 0.5f;
		else if (gain > 3.0f) gain = 3.0f;
		micGain = gain;
	}

	private static short applyMicGainAndLimiter(double rawSample, float gain) {
		double x = (rawSample / 32768.0) * (double) gain;
		final double knee = 0.52;
		final double ceilVal = 0.86;
		double ax = Math.abs(x);
		if (ax > knee) {
			double excess = (ax - knee) / (ceilVal - knee);
			double shaped = knee + (ceilVal - knee) * Math.tanh(excess);
			x = (x < 0.0) ? -shaped : shaped;
		}
		int v = (int) Math.round(x * 32767.0);
		if (v > 32767) v = 32767;
		else if (v < -32768) v = -32768;
		return (short) v;
	}
	private static Thread captureThread = null;
	private static AudioRecord audioRecord = null;
	private static final ConcurrentLinkedQueue<String> frameQueue = new ConcurrentLinkedQueue<String>();
	private static volatile boolean nativeBridgeOk = true;

	private static native void nativePushFrame(byte[] data, int len);
	private static native void nativeClearFrames();

	public static boolean hasPermission() {
		Context ctx = MainActivity.getAppContext();
		if (ctx == null) return false;
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true;
		return ctx.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
	}

	public static void requestPermission() {
		MainActivity.requestRecordAudioPermission();
	}

	public static boolean consumePermissionJustGranted() {
		return MainActivity.consumeRecordAudioJustGranted();
	}

	public static boolean consumePermissionDenied() {
		return MainActivity.consumeRecordAudioDenied();
	}

	public static boolean isCapturing() {
		return running;
	}

	public static int getCurrentLevelByte() {
		int v = Math.round(currentLevel * 255.0f);
		return v < 0 ? 0 : (v > 255 ? 255 : v);
	}

	public static String getLastError() {
		return lastError != null ? lastError : "";
	}

	public static boolean startCapture() {
		synchronized (lock) {
			if (running) return true;
			lastError = "";
			if (!hasPermission()) {
				lastError = "Microphone permission required";
				return false;
			}
			int minBuf = AudioRecord.getMinBufferSize(
				SAMPLE_RATE,
				AudioFormat.CHANNEL_IN_MONO,
				AudioFormat.ENCODING_PCM_16BIT
			);
			if (minBuf <= 0) minBuf = FRAME_SAMPLES * 4;
			int bufBytes = Math.max(minBuf, FRAME_SAMPLES * 2 * 4);

			AudioRecord rec = null;
			// Strictly prefer MIC (and VOICE_RECOGNITION fallback) — NEVER VOICE_COMMUNICATION,
			// which switches Android HAL/Bluetooth into call mode and ruins game audio quality!
			int[] sources = new int[] { MediaRecorder.AudioSource.MIC, MediaRecorder.AudioSource.VOICE_RECOGNITION };
			for (int src : sources) {
				try {
					AudioRecord cand = new AudioRecord(
						src,
						SAMPLE_RATE,
						AudioFormat.CHANNEL_IN_MONO,
						AudioFormat.ENCODING_PCM_16BIT,
						bufBytes
					);
					if (cand.getState() == AudioRecord.STATE_INITIALIZED) {
						rec = cand;
						break;
					}
					cand.release();
				} catch (Throwable t) {
					Log.w(TAG, "AudioRecord source " + src + " failed: " + t.getMessage());
				}
			}
			if (rec == null) {
				lastError = "Could not initialize microphone";
				return false;
			}

			try {
				rec.startRecording();
			} catch (Throwable t) {
				try { rec.release(); } catch (Throwable ignored) {}
				lastError = "startRecording failed: " + t.getMessage();
				return false;
			}

			audioRecord = rec;
			frameQueue.clear();
			if (nativeBridgeOk) {
				try { nativeClearFrames(); } catch (UnsatisfiedLinkError ignored) { nativeBridgeOk = false; }
			}
			currentLevel = 0.0f;
			running = true;

			final AudioRecord activeRec = rec;
			captureThread = new Thread(new Runnable() {
				@Override
				public void run() {
					short[] pcm = new short[FRAME_SAMPLES];
					byte[] adpcmOut = new byte[4 + (FRAME_SAMPLES / 2)]; // 164 bytes
					int pred = 0;
					int stepIdx = 0;
					int hangoverFrames = 0;
					float hpPrevIn = 0.0f;
					float hpPrevOut = 0.0f;

					while (running) {
						int offset = 0;
						while (running && offset < FRAME_SAMPLES) {
							int n = activeRec.read(pcm, offset, FRAME_SAMPLES - offset);
							if (n <= 0) {
								try { Thread.sleep(4); } catch (InterruptedException ignored) {}
								break;
							}
							offset += n;
						}
						if (!running || offset < FRAME_SAMPLES) continue;

						// Gentle 1st-order DC/rumble high-pass (~95 Hz @ 16 kHz) + soft-limited mic boost (0.5x..3.0x) + RMS voice level
						float gain = micGain;
						double sumSq = 0.0;
						for (int i = 0; i < FRAME_SAMPLES; i++) {
							float x = pcm[i];
							float y = x - hpPrevIn + 0.96f * hpPrevOut;
							hpPrevIn = x;
							hpPrevOut = y;
							short limited = applyMicGainAndLimiter(y, gain);
							pcm[i] = limited;
							double s = limited / 32768.0;
							sumSq += s * s;
						}
						float rms = (float) Math.sqrt(sumSq / FRAME_SAMPLES);
						float norm = Math.min(1.0f, rms * 6.5f);
						currentLevel = currentLevel * 0.45f + norm * 0.55f;

						// Gentle noise gate + 360ms hangover tail (18 frames) so word endings never clip
						if (norm >= 0.075f) {
							hangoverFrames = 18;
						} else if (hangoverFrames > 0) {
							hangoverFrames--;
						} else {
							currentLevel *= 0.65f;
							continue;
						}

						int lvlByte = Math.max(1, Math.min(255, Math.round(currentLevel * 255.0f)));
						// Encode 320 PCM16 samples -> 164-byte IMA-ADPCM packet (stateless per packet for packet-loss resilience!)
						pred = pcm[0];
						adpcmOut[0] = (byte) (pred & 0xFF);
						adpcmOut[1] = (byte) ((pred >> 8) & 0xFF);
						adpcmOut[2] = (byte) (stepIdx & 0xFF);
						adpcmOut[3] = (byte) (lvlByte & 0xFF);

						int outIdx = 4;
						for (int i = 0; i < FRAME_SAMPLES; i += 2) {
							int n0 = encodeNibble(pcm[i], pred, stepIdx);
							pred = applyNibblePred(n0, pred, stepIdx);
							stepIdx = nextStepIndex(n0, stepIdx);

							int n1 = encodeNibble(pcm[i + 1], pred, stepIdx);
							pred = applyNibblePred(n1, pred, stepIdx);
							stepIdx = nextStepIndex(n1, stepIdx);

							adpcmOut[outIdx++] = (byte) ((n0 & 0x0F) | ((n1 & 0x0F) << 4));
						}

						if (nativeBridgeOk) {
							try {
								nativePushFrame(adpcmOut, adpcmOut.length);
								continue;
							} catch (UnsatisfiedLinkError ignored) {
								nativeBridgeOk = false;
							}
						}
						while (frameQueue.size() >= MAX_QUEUED_FRAMES) {
							frameQueue.poll();
						}
						frameQueue.offer(Base64.encodeToString(adpcmOut, Base64.NO_WRAP));
					}
				}
			}, "UliVoiceCaptureThread");
			captureThread.setPriority(Thread.MAX_PRIORITY - 1);
			captureThread.start();
			return true;
		}
	}

	public static void stopCapture() {
		synchronized (lock) {
			running = false;
			currentLevel = 0.0f;
			frameQueue.clear();
			if (nativeBridgeOk) {
				try { nativeClearFrames(); } catch (UnsatisfiedLinkError ignored) {}
			}
			if (audioRecord != null) {
				try { audioRecord.stop(); } catch (Throwable ignored) {}
				try { audioRecord.release(); } catch (Throwable ignored) {}
				audioRecord = null;
			}
			captureThread = null;
		}
	}

	public static String pollEncodedFrame() {
		String s = frameQueue.poll();
		return s != null ? s : "";
	}

	private static int encodeNibble(int sample, int pred, int stepIdx) {
		int step = IMA_STEP_TABLE[stepIdx];
		int diff = sample - pred;
		int code = 0;
		if (diff < 0) {
			code = 8;
			diff = -diff;
		}
		if (diff >= step) {
			code |= 4;
			diff -= step;
		}
		if (diff >= (step >> 1)) {
			code |= 2;
			diff -= (step >> 1);
		}
		if (diff >= (step >> 2)) {
			code |= 1;
		}
		return code;
	}

	private static int applyNibblePred(int code, int pred, int stepIdx) {
		int step = IMA_STEP_TABLE[stepIdx];
		int delta = step >> 3;
		if ((code & 4) != 0) delta += step;
		if ((code & 2) != 0) delta += (step >> 1);
		if ((code & 1) != 0) delta += (step >> 2);
		int p = ((code & 8) != 0) ? (pred - delta) : (pred + delta);
		if (p > 32767) p = 32767;
		else if (p < -32768) p = -32768;
		return p;
	}

	private static int nextStepIndex(int code, int stepIdx) {
		int idx = stepIdx + IMA_INDEX_TABLE[code & 0x0F];
		if (idx < 0) idx = 0;
		else if (idx > 88) idx = 88;
		return idx;
	}
}

