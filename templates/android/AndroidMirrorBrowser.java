package com.ulisegas.ulisegasengine;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.Message;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.CookieManager;
import android.webkit.DownloadListener;
import android.webkit.URLUtil;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.Locale;

/**
 * Visible in-app Android WebView dialog for user-initiated archive downloads from external mirrors
 * (e.g. MediaFire). Captures the browser's download URL + cookies once the user taps Download,
 * closes the WebView immediately, and streams the archive directly into the app's private .gb_tmp
 * directory (never touching /sdcard/Download). Uses no headless, stealth, or bypass logic.
 */
public class AndroidMirrorBrowser {
	private static final String TAG = "UliMirror";
	private static final Handler MAIN = new Handler(Looper.getMainLooper());
	private static final long MAX_DOWNLOAD_BYTES = 2L * 1024L * 1024L * 1024L;
	private static final int MAX_REDIRECTS = 8;

	private static Dialog sDialog;
	private static WebView sWebView;
	private static WebView sPopupProbe;
	private static Runnable sPopupCleanup;
	private static Thread sDownloadThread;
	private static volatile boolean sCancelled = false;

	private static volatile String sState = "idle"; // idle | waiting | downloading | done | error | closed
	private static volatile String sFile = "";
	private static volatile String sPath = "";
	private static volatile String sError = "";
	private static volatile String sDownloadUrl = "";
	private static volatile String sSourceUrl = "";
	private static volatile long sGot = 0L;
	private static volatile long sTotal = 0L;
	private static volatile int sSessionGen = 0;

	public static boolean openSession(final String rawUrl, final String downloadDir) {
		final String cleanUrl = sanitizeHttpUrl(rawUrl);
		if (cleanUrl.isEmpty() || downloadDir == null || downloadDir.trim().isEmpty()) {
			setStatus("error", "", "", "Invalid URL or download directory", 0L, 0L);
			return false;
		}
		Context ctx = MainActivity.getAppContext();
		if (!(ctx instanceof Activity)) {
			setStatus("error", "", "", "Activity unavailable", 0L, 0L);
			return false;
		}
		final Activity act = (Activity) ctx;
		if (act.isFinishing()) {
			setStatus("error", "", "", "Activity closing", 0L, 0L);
			return false;
		}

		final int gen = ++sSessionGen;
		sCancelled = false;
		setStatus("waiting", "", "", "", 0L, 0L);
		Log.i(TAG, "openSession host=" + safeHost(cleanUrl));

		MAIN.post(new Runnable() {
			@Override
			public void run() {
				if (gen != sSessionGen) return;
				dismissDialogOnMain();
				if (act.isFinishing()) {
					setStatus("error", "", "", "Activity closing", 0L, 0L);
					return;
				}
				try {
					buildAndShowDialog(act, cleanUrl, downloadDir.trim(), gen);
				} catch (Throwable t) {
					setStatus("error", "", "", "WebView error: " + safeMsg(t), 0L, 0L);
				}
			}
		});
		return true;
	}

	public static void closeSession() {
		sSessionGen++;
		sCancelled = true;
		MAIN.post(new Runnable() {
			@Override
			public void run() {
				dismissDialogOnMain();
			}
		});
		setStatus("idle", "", "", "", 0L, 0L);
		sDownloadUrl = "";
		sSourceUrl = "";
	}

	public static String pollStatusJson() {
		String st = sState;
		StringBuilder sb = new StringBuilder(160);
		sb.append("{\"state\":\"").append(jsonEsc(st)).append("\"");
		if ("downloading".equals(st)) {
			sb.append(",\"file\":\"").append(jsonEsc(sFile)).append("\"");
			sb.append(",\"got\":").append(sGot);
			sb.append(",\"total\":").append(sTotal);
			sb.append(",\"downloadUrl\":\"").append(jsonEsc(sDownloadUrl)).append("\"");
			sb.append(",\"sourceUrl\":\"").append(jsonEsc(sSourceUrl)).append("\"");
		} else if ("done".equals(st)) {
			sb.append(",\"file\":\"").append(jsonEsc(sFile)).append("\"");
			sb.append(",\"path\":\"").append(jsonEsc(sPath)).append("\"");
			sb.append(",\"downloadUrl\":\"").append(jsonEsc(sDownloadUrl)).append("\"");
			sb.append(",\"sourceUrl\":\"").append(jsonEsc(sSourceUrl)).append("\"");
		} else if ("error".equals(st)) {
			sb.append(",\"msg\":\"").append(jsonEsc(sError)).append("\"");
		}
		sb.append("}");
		return sb.toString();
	}

	private static void setStatus(String state, String file, String path, String err, long got, long total) {
		sFile = file != null ? file : "";
		sPath = path != null ? path : "";
		sError = err != null ? err : "";
		sGot = Math.max(0L, got);
		sTotal = Math.max(0L, total);
		sState = state != null ? state : "idle";
	}

	private static void buildAndShowDialog(final Activity act, final String startUrl, final String downloadDir, final int gen) {
		final Dialog dlg = new Dialog(act, android.R.style.Theme_DeviceDefault_NoActionBar);
		dlg.requestWindowFeature(Window.FEATURE_NO_TITLE);
		dlg.setCanceledOnTouchOutside(false);

		LinearLayout root = new LinearLayout(act);
		root.setOrientation(LinearLayout.VERTICAL);
		GradientDrawable bg = new GradientDrawable();
		bg.setColor(0xF5121622);
		bg.setCornerRadius(dp(act, 16));
		bg.setStroke(dp(act, 1), 0x44FFFFFF);
		root.setBackground(bg);
		if (Build.VERSION.SDK_INT >= 21) {
			root.setClipToOutline(true);
		}

		// Top bar: host label + close button
		LinearLayout bar = new LinearLayout(act);
		bar.setOrientation(LinearLayout.HORIZONTAL);
		bar.setGravity(Gravity.CENTER_VERTICAL);
		bar.setPadding(dp(act, 14), dp(act, 8), dp(act, 10), dp(act, 8));
		bar.setBackgroundColor(0xFF1A2030);

		final TextView titleTxt = new TextView(act);
		String host = safeHost(startUrl);
		titleTxt.setText(!host.isEmpty() ? host : "Mirror Browser");
		titleTxt.setTextColor(0xFFF1F5F9);
		titleTxt.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
		titleTxt.setSingleLine(true);

		final int btnSz = dp(act, 32);
		final int btnGap = dp(act, 6);

		TextView backBtn = makeTopBarButton(act, "<");
		LinearLayout.LayoutParams bp = new LinearLayout.LayoutParams(btnSz, btnSz);
		bp.rightMargin = btnGap;
		bar.addView(backBtn, bp);

		TextView reloadBtn = makeTopBarButton(act, "R");
		LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(btnSz, btnSz);
		rp.rightMargin = dp(act, 10);
		bar.addView(reloadBtn, rp);

		LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
		bar.addView(titleTxt, tp);

		TextView closeBtn = makeTopBarButton(act, "X");
		LinearLayout.LayoutParams cp = new LinearLayout.LayoutParams(btnSz, btnSz);
		bar.addView(closeBtn, cp);
		root.addView(bar, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

		final ProgressBar loadBar = new ProgressBar(act, null, android.R.attr.progressBarStyleHorizontal);
		loadBar.setMax(100);
		loadBar.setProgress(10);
		root.addView(loadBar, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(act, 3)));

		final WebView wv = new WebView(act);
		WebSettings ws = wv.getSettings();
		ws.setJavaScriptEnabled(true);
		ws.setDomStorageEnabled(true);
		ws.setAllowFileAccess(false);
		ws.setAllowContentAccess(false);
		if (Build.VERSION.SDK_INT >= 16) {
			ws.setAllowFileAccessFromFileURLs(false);
			ws.setAllowUniversalAccessFromFileURLs(false);
		}
		if (Build.VERSION.SDK_INT >= 21) {
			ws.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
		}
		ws.setLoadWithOverviewMode(true);
		ws.setUseWideViewPort(true);
		ws.setSupportZoom(true);
		ws.setBuiltInZoomControls(true);
		ws.setDisplayZoomControls(false);
		ws.setSupportMultipleWindows(true);
		ws.setJavaScriptCanOpenWindowsAutomatically(false);

		final CookieManager cm = CookieManager.getInstance();
		cm.setAcceptCookie(true);
		if (Build.VERSION.SDK_INT >= 21) {
			cm.setAcceptThirdPartyCookies(wv, true);
		}

		wv.setWebChromeClient(new WebChromeClient() {
			@Override
			public void onProgressChanged(WebView view, int newProgress) {
				loadBar.setProgress(newProgress);
				loadBar.setVisibility(newProgress >= 100 ? View.GONE : View.VISIBLE);
			}

			@Override
			public void onReceivedTitle(WebView view, String title) {
				if (title != null && !title.trim().isEmpty()) {
					titleTxt.setText(title.trim());
				}
			}

			@Override
			public boolean onCreateWindow(WebView view, boolean isDialog, boolean isUserGesture, Message resultMsg) {
				if (gen != sSessionGen || resultMsg == null || !(resultMsg.obj instanceof WebView.WebViewTransport)) {
					return false;
				}
				destroyPopupProbeOnMain();
				final WebView probe = new WebView(act);
				WebSettings ps = probe.getSettings();
				ps.setJavaScriptEnabled(true);
				ps.setAllowFileAccess(false);
				ps.setAllowContentAccess(false);
				if (Build.VERSION.SDK_INT >= 16) {
					ps.setAllowFileAccessFromFileURLs(false);
					ps.setAllowUniversalAccessFromFileURLs(false);
				}
				if (Build.VERSION.SDK_INT >= 21) {
					ps.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
				}
				final boolean[] handled = {false};
				final Runnable autoClean = new Runnable() {
					@Override
					public void run() {
						if (sPopupProbe == probe) {
							destroyPopupProbeOnMain();
						}
					}
				};
				probe.setWebViewClient(new WebViewClient() {
					private boolean routePopupUrl(String rawPopupUrl) {
						if (rawPopupUrl == null) return true;
						String low = rawPopupUrl.trim().toLowerCase(Locale.ROOT);
						if (low.isEmpty() || "about:blank".equals(low)) return false;
						if (handled[0]) return true;
						handled[0] = true;
						if ((low.startsWith("https://") || low.startsWith("http://")) && isSameSite(rawPopupUrl, startUrl) && !isPopunderRedirect(rawPopupUrl, startUrl)) {
							final String target = rawPopupUrl.trim();
							Log.i(TAG, "popup -> same-site load host=" + safeHost(target));
							MAIN.post(new Runnable() {
								@Override
								public void run() {
									if (gen == sSessionGen && sWebView == wv) {
										wv.loadUrl(target);
									}
									if (sPopupProbe == probe) destroyPopupProbeOnMain();
								}
							});
						} else {
							Log.i(TAG, "popup blocked host=" + safeHost(rawPopupUrl));
							MAIN.post(autoClean);
						}
						return true;
					}

					@Override
					public boolean shouldOverrideUrlLoading(WebView pv, WebResourceRequest req) {
						if (Build.VERSION.SDK_INT >= 21 && req != null && req.getUrl() != null) {
							return routePopupUrl(req.getUrl().toString());
						}
						return true;
					}

					@Override
					@SuppressWarnings("deprecation")
					public boolean shouldOverrideUrlLoading(WebView pv, String url) {
						return routePopupUrl(url);
					}

					@Override
					public void onPageStarted(WebView pv, String url, android.graphics.Bitmap favicon) {
						if (routePopupUrl(url)) {
							try { pv.stopLoading(); } catch (Throwable ignored) {}
						}
					}
				});
				sPopupProbe = probe;
				sPopupCleanup = autoClean;
				MAIN.postDelayed(autoClean, 4000L);
				WebView.WebViewTransport transport = (WebView.WebViewTransport) resultMsg.obj;
				transport.setWebView(probe);
				resultMsg.sendToTarget();
				return true;
			}
		});

		wv.setWebViewClient(new WebViewClient() {
			@Override
			public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
				Log.i(TAG, "pageStarted host=" + safeHost(url));
			}

			@Override
			public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
				if (Build.VERSION.SDK_INT >= 23 && request != null && request.isForMainFrame()) {
					CharSequence desc = error != null ? error.getDescription() : "";
					Log.w(TAG, "pageError host=" + safeHost(request.getUrl() != null ? request.getUrl().toString() : "") + " err=" + desc);
				}
			}

			@Override
			public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
				if (Build.VERSION.SDK_INT >= 21 && request != null && request.getUrl() != null) {
					return handleNavUrl(request.getUrl().toString());
				}
				return false;
			}

			@Override
			@SuppressWarnings("deprecation")
			public boolean shouldOverrideUrlLoading(WebView view, String url) {
				return handleNavUrl(url);
			}

			private boolean handleNavUrl(String url) {
				if (url == null) return true;
				String low = url.trim().toLowerCase(Locale.ROOT);
				if (!(low.startsWith("https://") || low.startsWith("http://"))) {
					Log.i(TAG, "nav blocked scheme=" + url.substring(0, Math.min(url.length(), 24)));
					return true;
				}
				if (isPopunderRedirect(url, startUrl)) {
					Log.i(TAG, "nav blocked popunder host=" + safeHost(url));
					return true;
				}
				if (isSameSite(url, startUrl)) {
					String pathLow = url.toLowerCase(Locale.ROOT);
					if (pathLow.contains("/dl/") || pathLow.contains("/download")) {
						sSourceUrl = sanitizeHttpUrl(url);
					}
				}
				return false;
			}
		});

		wv.setDownloadListener(new DownloadListener() {
			@Override
			public void onDownloadStart(String dlUrl, String userAgent, String contentDisposition, String mimeType, long contentLength) {
				if (gen != sSessionGen) return;
				String cleanDl = sanitizeHttpUrl(dlUrl);
				if (cleanDl.isEmpty()) {
					Log.w(TAG, "download blocked invalid url");
					setStatus("error", "", "", "Blocked unsupported download URL.", 0L, 0L);
					dismissDialogOnMain();
					return;
				}
				String guessed = URLUtil.guessFileName(cleanDl, contentDisposition, mimeType);
				String safeName = sanitizeFileName(guessed);
				Log.i(TAG, "onDownloadStart file=" + safeName + " bytes=" + contentLength + " host=" + safeHost(cleanDl));
				if (!isSupportedArchive(safeName)) {
					Log.w(TAG, "download blocked unsupported ext=" + safeName);
					setStatus("error", "", "", "Blocked unsupported file: " + safeName + " (only mod archives allowed).", 0L, 0L);
					return;
				}
				String cookies = "";
				try { cookies = cm.getCookie(cleanDl); } catch (Throwable ignored) {}
				if (cookies == null) cookies = "";
				String referer = "";
				try { referer = wv.getUrl(); } catch (Throwable ignored) {}
				if (referer == null) referer = startUrl;

				// Close WebView immediately so the download continues natively inside Uli Engine.
				sDownloadUrl = cleanDl;
				if (sSourceUrl.isEmpty() && isSameSite(referer, startUrl)) {
					sSourceUrl = sanitizeHttpUrl(referer);
				}
				setStatus("downloading", safeName, "", "", 0L, Math.max(0L, contentLength));
				dismissDialogOnMain();
				startStreamDownload(cleanDl, safeName, downloadDir, cookies, userAgent, referer, contentLength, gen);
			}
		});

		backBtn.setOnClickListener(new View.OnClickListener() {
			@Override
			public void onClick(View v) {
				if (wv.canGoBack()) wv.goBack();
			}
		});

		reloadBtn.setOnClickListener(new View.OnClickListener() {
			@Override
			public void onClick(View v) {
				String cur = wv.getUrl();
				if (cur != null && !cur.isEmpty() && !"about:blank".equals(cur) && !isPopunderRedirect(cur, startUrl)) {
					wv.reload();
				} else {
					wv.loadUrl(startUrl);
				}
			}
		});

		closeBtn.setOnClickListener(new View.OnClickListener() {
			@Override
			public void onClick(View v) {
				if ("waiting".equals(sState)) {
					setStatus("closed", "", "", "", 0L, 0L);
				}
				dismissDialogOnMain();
			}
		});

		dlg.setOnCancelListener(new android.content.DialogInterface.OnCancelListener() {
			@Override
			public void onCancel(android.content.DialogInterface dialog) {
				if ("waiting".equals(sState)) {
					setStatus("closed", "", "", "", 0L, 0L);
				}
				destroyWebViewOnMain();
				sDialog = null;
			}
		});

		root.addView(wv, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
		dlg.setContentView(root);

		Window win = dlg.getWindow();
		if (win != null) {
			win.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
			int sw = act.getResources().getDisplayMetrics().widthPixels;
			int sh = act.getResources().getDisplayMetrics().heightPixels;
			win.setLayout((int) (sw * 0.92f), (int) (sh * 0.88f));
			win.setFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED, WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED);
		}

		sDialog = dlg;
		sWebView = wv;
		dlg.show();
		wv.loadUrl(startUrl);
	}

	private static void dismissDialogOnMain() {
		try {
			destroyWebViewOnMain();
			Dialog d = sDialog;
			sDialog = null;
			if (d != null) {
				d.setOnCancelListener(null);
				if (d.isShowing()) d.dismiss();
			}
		} catch (Throwable ignored) {
			sDialog = null;
		}
	}

	private static void destroyWebViewOnMain() {
		destroyPopupProbeOnMain();
		WebView wv = sWebView;
		sWebView = null;
		if (wv == null) return;
		try {
			wv.stopLoading();
			wv.setWebChromeClient(null);
			wv.setWebViewClient(null);
			wv.setDownloadListener(null);
			wv.loadUrl("about:blank");
			wv.clearHistory();
			ViewGroup parent = (ViewGroup) wv.getParent();
			if (parent != null) parent.removeView(wv);
			wv.removeAllViews();
			wv.onPause();
			wv.destroy();
		} catch (Throwable ignored) {}
	}

	private static void destroyPopupProbeOnMain() {
		Runnable r = sPopupCleanup;
		sPopupCleanup = null;
		if (r != null) {
			try { MAIN.removeCallbacks(r); } catch (Throwable ignored) {}
		}
		WebView pv = sPopupProbe;
		sPopupProbe = null;
		if (pv == null) return;
		try {
			pv.stopLoading();
			pv.setWebChromeClient(null);
			pv.setWebViewClient(null);
			pv.setDownloadListener(null);
			pv.loadUrl("about:blank");
			pv.removeAllViews();
			pv.onPause();
			pv.destroy();
		} catch (Throwable ignored) {}
	}

	private static TextView makeTopBarButton(Activity act, String label) {
		TextView btn = new TextView(act);
		btn.setText(label);
		btn.setTextColor(Color.WHITE);
		btn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
		btn.setGravity(Gravity.CENTER);
		GradientDrawable bg = new GradientDrawable();
		bg.setColor(0x33FFFFFF);
		bg.setCornerRadius(dp(act, 10));
		btn.setBackground(bg);
		return btn;
	}

	private static String safeHost(String url) {
		if (url == null || url.isEmpty()) return "";
		try {
			String h = Uri.parse(url).getHost();
			return h != null ? h.toLowerCase(Locale.ROOT) : "";
		} catch (Throwable ignored) {
			return "";
		}
	}

	private static String baseDomain(String url) {
		String h = safeHost(url);
		if (h.isEmpty()) return "";
		if (h.startsWith("www.")) h = h.substring(4);
		String[] parts = h.split("\\.");
		int n = parts.length;
		if (n <= 2) return h;
		String prev = parts[n - 2];
		String last = parts[n - 1];
		if (last.length() == 2 && ("co".equals(prev) || "com".equals(prev) || "org".equals(prev) || "net".equals(prev) || "gov".equals(prev) || "edu".equals(prev)) && n >= 3) {
			return parts[n - 3] + "." + prev + "." + last;
		}
		return prev + "." + last;
	}

	private static boolean isSameSite(String urlA, String urlB) {
		String a = baseDomain(urlA);
		String b = baseDomain(urlB);
		return !a.isEmpty() && a.equals(b);
	}

	private static boolean isPopunderRedirect(String url, String startUrl) {
		if (url == null || isSameSite(url, startUrl)) return false;
		String low = url.toLowerCase(Locale.ROOT);
		return low.contains("/fp.rb?") || low.contains("/fp.engine?") || (low.contains("abr=") && low.contains("curl="));
	}

	private static void startStreamDownload(
		final String initialUrl,
		final String fileName,
		final String downloadDir,
		final String initialCookies,
		final String userAgent,
		final String referer,
		final long hintedTotal,
		final int gen
	) {
		Thread t = new Thread(new Runnable() {
			@Override
			public void run() {
				HttpURLConnection conn = null;
				InputStream in = null;
				FileOutputStream out = null;
				File dest = null;
				try {
					File dir = new File(downloadDir);
					if (!dir.exists() && !dir.mkdirs()) {
						throw new Exception("Cannot create temp download folder.");
					}
					String curUrl = initialUrl;
					String cookies = initialCookies;
					int redirects = 0;
					while (true) {
						if (sCancelled || gen != sSessionGen) return;
						URL u = new URL(curUrl);
						String proto = u.getProtocol().toLowerCase(Locale.ROOT);
						if (!"https".equals(proto) && !"http".equals(proto)) {
							throw new Exception("Blocked non-HTTP redirect.");
						}
						conn = (HttpURLConnection) u.openConnection();
						conn.setInstanceFollowRedirects(false);
						conn.setConnectTimeout(20000);
						conn.setReadTimeout(30000);
						if (userAgent != null && !userAgent.isEmpty()) conn.setRequestProperty("User-Agent", userAgent);
						if (referer != null && !referer.isEmpty()) conn.setRequestProperty("Referer", referer);
						if (cookies != null && !cookies.isEmpty()) conn.setRequestProperty("Cookie", cookies);
						conn.connect();
						int code = conn.getResponseCode();
						if (code >= 300 && code < 400) {
							String loc = conn.getHeaderField("Location");
							conn.disconnect();
							conn = null;
							if (loc == null || loc.isEmpty() || ++redirects > MAX_REDIRECTS) {
								throw new Exception("Too many redirects.");
							}
							curUrl = new URL(u, loc).toString();
							try {
								String rc = CookieManager.getInstance().getCookie(curUrl);
								if (rc != null && !rc.isEmpty()) cookies = rc;
							} catch (Throwable ignored) {}
							continue;
						}
						if (code < 200 || code >= 300) {
							throw new Exception("HTTP " + code);
						}
						break;
					}

					String cd = conn.getHeaderField("Content-Disposition");
					String mt = conn.getContentType();
					String finalName = fileName;
					if (cd != null && !cd.isEmpty()) {
						String g2 = sanitizeFileName(URLUtil.guessFileName(curUrl, cd, mt));
						if (isSupportedArchive(g2)) finalName = g2;
					}
					if (!isSupportedArchive(finalName)) {
						throw new Exception("Blocked unsupported file: " + finalName);
					}
					long total = (Build.VERSION.SDK_INT >= 24) ? conn.getContentLengthLong() : (long) conn.getContentLength();
					if (total <= 0L && hintedTotal > 0L) total = hintedTotal;
					if (total > MAX_DOWNLOAD_BYTES) {
						throw new Exception("Archive exceeds 2 GB limit.");
					}

					dest = new File(dir, finalName);
					in = conn.getInputStream();
					out = new FileOutputStream(dest);
					byte[] buf = new byte[262144];
					long got = 0L;
					long lastEmit = 0L;
					int n;
					while ((n = in.read(buf)) >= 0) {
						if (sCancelled || gen != sSessionGen) {
							try { out.close(); } catch (Throwable ignored) {}
							out = null;
							if (dest.exists()) dest.delete();
							return;
						}
						if (n == 0) continue;
						got += n;
						if (got > MAX_DOWNLOAD_BYTES) {
							throw new Exception("Archive exceeds 2 GB limit.");
						}
						out.write(buf, 0, n);
						long now = System.currentTimeMillis();
						if (now - lastEmit >= 120L) {
							lastEmit = now;
							setStatus("downloading", finalName, "", "", got, total);
						}
					}
					out.flush();
					out.close();
					out = null;
					in.close();
					in = null;
					conn.disconnect();
					conn = null;
					if (gen == sSessionGen && !sCancelled) {
						Log.i(TAG, "download done file=" + finalName + " bytes=" + got);
						setStatus("done", finalName, dest.getAbsolutePath(), "", got, got);
					}
				} catch (Throwable t) {
					Log.w(TAG, "download error: " + safeMsg(t));
					if (out != null) try { out.close(); } catch (Throwable ignored) {}
					if (dest != null && dest.exists()) try { dest.delete(); } catch (Throwable ignored) {}
					if (gen == sSessionGen && !sCancelled) {
						setStatus("error", "", "", safeMsg(t), 0L, 0L);
					}
				} finally {
					if (in != null) try { in.close(); } catch (Throwable ignored) {}
					if (out != null) try { out.close(); } catch (Throwable ignored) {}
					if (conn != null) try { conn.disconnect(); } catch (Throwable ignored) {}
					if (sDownloadThread == Thread.currentThread()) sDownloadThread = null;
				}
			}
		}, "UliMirrorDl");
		t.setDaemon(true);
		sDownloadThread = t;
		t.start();
	}

	private static String sanitizeHttpUrl(String raw) {
		if (raw == null) return "";
		String s = raw.trim();
		if (s.isEmpty() || s.length() > 2048) return "";
		String low = s.toLowerCase(Locale.ROOT);
		if (!low.startsWith("https://") && !low.startsWith("http://")) return "";
		return s;
	}

	private static String sanitizeFileName(String raw) {
		String s = raw == null ? "" : raw.trim();
		s = s.replace('\\', '/');
		int idx = s.lastIndexOf('/');
		if (idx >= 0) s = s.substring(idx + 1);
		s = s.replaceAll("[\\x00-\\x1F\\x7F<>:\"|?*]", "_");
		while (s.startsWith(".")) s = s.substring(1);
		if (s.length() > 120) {
			int dot = s.lastIndexOf('.');
			if (dot > 0 && s.length() - dot <= 8) {
				s = s.substring(0, 112) + s.substring(dot);
			} else {
				s = s.substring(0, 120);
			}
		}
		return s.isEmpty() ? "mod.zip" : s;
	}

	private static boolean isSupportedArchive(String fileName) {
		if (fileName == null) return false;
		String low = fileName.toLowerCase(Locale.ROOT).trim();
		return low.endsWith(".zip") || low.endsWith(".7z") || low.endsWith(".tar") || low.endsWith(".tgz") || low.endsWith(".tar.gz") || low.endsWith(".rar");
	}

	private static String jsonEsc(String s) {
		if (s == null) return "";
		StringBuilder sb = new StringBuilder(s.length() + 8);
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			if (c == '\\') sb.append("\\\\");
			else if (c == '"') sb.append("\\\"");
			else if (c == '\n') sb.append("\\n");
			else if (c == '\r') sb.append("\\r");
			else if (c == '\t') sb.append("\\t");
			else if (c < 0x20) sb.append(' ');
			else sb.append(c);
		}
		return sb.toString();
	}

	private static String safeMsg(Throwable t) {
		if (t == null) return "Unknown error";
		String m = t.getMessage();
		return (m != null && !m.trim().isEmpty()) ? m.trim() : t.getClass().getSimpleName();
	}

	private static int dp(Context ctx, float v) {
		return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, ctx.getResources().getDisplayMetrics()));
	}
}
