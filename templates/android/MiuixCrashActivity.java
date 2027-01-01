package com.ulisegas.ulisegasengine;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.text.Editable;
import android.text.InputFilter;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import org.json.JSONObject;

public class MiuixCrashActivity extends Activity {
	public static final String EXTRA_TITLE = "crash_title";
	public static final String EXTRA_ERROR = "crash_error";
	public static final String EXTRA_PATH = "crash_path";
	public static final String EXTRA_SERVER_URL = "connected_server_url";

	@Override
	protected void onCreate(Bundle savedInstanceState) {
		super.onCreate(savedInstanceState);
		setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
		applyFullscreen();

		int bgTop = Color.parseColor("#181D34");
		int bgBottom = Color.parseColor("#0F1222");
		int headerBg = Color.parseColor("#1F2644");
		int panelColor = Color.parseColor("#171C32");
		int fieldColor = Color.parseColor("#0E1222");
		int borderColor = Color.parseColor("#313B60");
		int textPrimary = Color.parseColor("#F3F6FF");
		int textSecondary = Color.parseColor("#A3AECB");
		int labelAccent = Color.parseColor("#93C5FD");

		final String rawTitle = safeStr(getIntent().getStringExtra(EXTRA_TITLE), "Recovered Crash Report");
		final String cleanTitle = stripEnginePrefix(rawTitle);
		final String errorText = safeStr(getIntent().getStringExtra(EXTRA_ERROR), "Unknown error");
		final String dumpPath = safeStr(getIntent().getStringExtra(EXTRA_PATH), "");
		String srvExtra = safeStr(getIntent().getStringExtra(EXTRA_SERVER_URL), "");
		if (srvExtra.isEmpty()) {
			try {
				srvExtra = safeStr(getSharedPreferences("uli_online_cfg", Context.MODE_PRIVATE).getString("connected_server_url", ""), "");
			} catch (Exception ignored) {}
		}
		final String reportBaseUrl = srvExtra.replaceAll("/+$", "");

		String verName = "5.7.2";
		try { verName = getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception ignored) {}
		final String finalVerName = verName;

		LinearLayout root = new LinearLayout(this);
		root.setOrientation(LinearLayout.VERTICAL);
		root.setBackground(gradRect(bgTop, bgBottom, 0, 0, 0));
		root.setPadding(dp(18), dp(14), dp(18), dp(14));

		// Colorful crafted header bar — title flush-left (no CRASH badge, no Uli Engine, no Native SIGSEGV)
		LinearLayout headerBox = new LinearLayout(this);
		headerBox.setOrientation(LinearLayout.VERTICAL);
		headerBox.setBackground(roundRect(headerBg, dp(10), borderColor, dp(1)));
		headerBox.setPadding(dp(16), dp(10), dp(16), dp(10));
		root.addView(headerBox, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

		TextView titleTv = new TextView(this);
		titleTv.setText(cleanTitle);
		titleTv.setTextColor(textPrimary);
		titleTv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17);
		titleTv.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
		headerBox.addView(titleTv);

		TextView subTv = new TextView(this);
		String subLine = "v" + finalVerName + "  |  Android " + Build.VERSION.RELEASE + " (" + Build.MODEL + ")";
		if (!dumpPath.isEmpty()) subLine += "  |  " + dumpPath;
		subTv.setText(subLine);
		subTv.setTextColor(textSecondary);
		subTv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
		subTv.setSingleLine(true);
		LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
		subLp.setMargins(0, dp(2), 0, 0);
		headerBox.addView(subTv, subLp);

		// Subtle FNF indigo-to-sky accent stripe under header
		View accentStrip = new View(this);
		GradientDrawable stripGrad = new GradientDrawable(
			GradientDrawable.Orientation.LEFT_RIGHT,
			new int[] { Color.parseColor("#6366F1"), Color.parseColor("#38BDF8"), Color.parseColor("#EC4899") }
		);
		stripGrad.setCornerRadius(dp(2));
		accentStrip.setBackground(stripGrad);
		LinearLayout.LayoutParams stripLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(3));
		stripLp.setMargins(dp(4), dp(8), dp(4), dp(10));
		root.addView(accentStrip, stripLp);

		// 2-COLUMN BODY (Left 58% = Log, Right 42% = Note + Colorful Action Buttons)
		LinearLayout bodyRow = new LinearLayout(this);
		bodyRow.setOrientation(LinearLayout.HORIZONTAL);
		root.addView(bodyRow, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

		// LEFT COLUMN: Crash Log
		LinearLayout leftCol = new LinearLayout(this);
		leftCol.setOrientation(LinearLayout.VERTICAL);
		leftCol.setBackground(roundRect(panelColor, dp(10), borderColor, dp(1)));
		leftCol.setPadding(dp(12), dp(10), dp(12), dp(10));
		bodyRow.addView(leftCol, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 0.58f));

		TextView traceLbl = new TextView(this);
		traceLbl.setText("Crash Log");
		traceLbl.setTextColor(labelAccent);
		traceLbl.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
		traceLbl.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
		leftCol.addView(traceLbl);

		ScrollView scroll = new ScrollView(this);
		scroll.setBackground(roundRect(fieldColor, dp(8), Color.parseColor("#273050"), dp(1)));
		scroll.setPadding(dp(10), dp(8), dp(10), dp(8));
		LinearLayout.LayoutParams scrollLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
		scrollLp.setMargins(0, dp(6), 0, 0);
		leftCol.addView(scroll, scrollLp);

		TextView logTv = new TextView(this);
		logTv.setText(errorText);
		logTv.setTextColor(Color.parseColor("#E3E9F8"));
		logTv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
		logTv.setTypeface(Typeface.MONOSPACE);
		logTv.setTextIsSelectable(true);
		logTv.setLineSpacing(dp(2), 1.06f);
		scroll.addView(logTv, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

		// RIGHT COLUMN: Report bug note + colorful crafted buttons
		LinearLayout rightCol = new LinearLayout(this);
		rightCol.setOrientation(LinearLayout.VERTICAL);
		rightCol.setBackground(roundRect(panelColor, dp(10), borderColor, dp(1)));
		rightCol.setPadding(dp(12), dp(10), dp(12), dp(10));
		LinearLayout.LayoutParams rightLp = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 0.42f);
		rightLp.setMargins(dp(12), 0, 0, 0);
		bodyRow.addView(rightCol, rightLp);

		LinearLayout commentHdr = new LinearLayout(this);
		commentHdr.setOrientation(LinearLayout.HORIZONTAL);
		rightCol.addView(commentHdr, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

		TextView commentLbl = new TextView(this);
		commentLbl.setText("Report bug: Step to reproduce (optional)");
		commentLbl.setTextColor(labelAccent);
		commentLbl.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
		commentLbl.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
		commentHdr.addView(commentLbl, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

		final TextView charCountTv = new TextView(this);
		charCountTv.setText("0/500");
		charCountTv.setTextColor(textSecondary);
		charCountTv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 10);
		commentHdr.addView(charCountTv);

		final EditText commentInput = new EditText(this);
		commentInput.setHint("Write what you were doing before it crashed...");
		commentInput.setHintTextColor(Color.parseColor("#657094"));
		commentInput.setTextColor(textPrimary);
		commentInput.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
		commentInput.setGravity(Gravity.TOP | Gravity.START);
		commentInput.setFilters(new InputFilter[] { new InputFilter.LengthFilter(500) });
		commentInput.setBackground(roundRect(fieldColor, dp(8), Color.parseColor("#35416A"), dp(1)));
		commentInput.setPadding(dp(10), dp(8), dp(10), dp(8));
		commentInput.addTextChangedListener(new TextWatcher() {
			@Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
			@Override public void onTextChanged(CharSequence s, int start, int before, int count) {
				charCountTv.setText((s != null ? s.length() : 0) + "/500");
			}
			@Override public void afterTextChanged(Editable s) {}
		});
		LinearLayout.LayoutParams inpLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
		inpLp.setMargins(0, dp(6), 0, dp(10));
		rightCol.addView(commentInput, inpLp);

		// Primary action button (emerald gradient)
		final TextView reportBtn = makeStyledButton("Send Report", Color.parseColor("#24B86B"), Color.parseColor("#188E50"), Color.WHITE, 13, Color.parseColor("#3AD183"));
		reportBtn.setOnClickListener(new View.OnClickListener() {
			@Override
			public void onClick(View v) {
				reportBtn.setEnabled(false);
				reportBtn.setText("Sending...");
				final String userComment = commentInput.getText() != null ? commentInput.getText().toString().trim() : "";
				new Thread(new Runnable() {
					@Override
					public void run() {
						String statusMsg = "Could not send report.";
						boolean sentOk = false;
						try {
							JSONObject body = new JSONObject();
							body.put("version", "v" + finalVerName);
							body.put("platform", "Android " + Build.VERSION.RELEASE + " (" + Build.MODEL + ")");
							body.put("comment", userComment.length() > 500 ? userComment.substring(0, 500) : userComment);
							body.put("crashLog", errorText.length() > 6000 ? errorText.substring(0, 6000) : errorText);

							if (reportBaseUrl.isEmpty()) {
								statusMsg = "No server configured to send report.";
							} else {
								HttpURLConnection conn = (HttpURLConnection) new URL(reportBaseUrl + "/api/bug-report").openConnection();
								conn.setRequestMethod("POST");
								conn.setConnectTimeout(12000);
								conn.setReadTimeout(12000);
								conn.setDoOutput(true);
								conn.setRequestProperty("Content-Type", "application/json; charset=utf-8");
								byte[] raw = body.toString().getBytes("UTF-8");
								OutputStream os = conn.getOutputStream();
								os.write(raw);
								os.flush();
								os.close();
								int code = conn.getResponseCode();
								conn.disconnect();
								if (code >= 200 && code < 300) {
									sentOk = true;
									statusMsg = "Report sent. Thanks!";
								} else if (code == 429) {
									statusMsg = "Too many reports. Try again later.";
								} else {
									statusMsg = "Server returned HTTP " + code;
								}
							}
						} catch (Exception ex) {
							statusMsg = "No connection to send the report.";
						}
						final boolean finalOk = sentOk;
						final String finalMsg = statusMsg;
						runOnUiThread(new Runnable() {
							@Override
							public void run() {
								Toast.makeText(MiuixCrashActivity.this, finalMsg, Toast.LENGTH_LONG).show();
								if (finalOk) {
									reportBtn.setText("Report Sent");
									reportBtn.setBackground(roundRect(Color.parseColor("#1D4130"), dp(9), Color.parseColor("#2E6D4E"), dp(1)));
								} else {
									reportBtn.setEnabled(true);
									reportBtn.setText("Send Report");
								}
							}
						});
					}
				}).start();
			}
		});
		rightCol.addView(reportBtn, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(40)));

		// Row 2: Copy Log
		LinearLayout midRow = new LinearLayout(this);
		midRow.setOrientation(LinearLayout.HORIZONTAL);
		LinearLayout.LayoutParams midLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(38));
		midLp.setMargins(0, dp(8), 0, 0);
		rightCol.addView(midRow, midLp);

		TextView copyBtn = makeStyledButton("Copy Log", Color.parseColor("#313B5E"), Color.parseColor("#242C47"), textPrimary, 12, Color.parseColor("#475585"));
		copyBtn.setOnClickListener(new View.OnClickListener() {
			@Override
			public void onClick(View v) {
				ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
				if (cm != null) {
					cm.setPrimaryClip(ClipData.newPlainText("Crash Report", errorText));
					Toast.makeText(MiuixCrashActivity.this, "Log copied to clipboard", Toast.LENGTH_SHORT).show();
				}
			}
		});
		midRow.addView(copyBtn, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

		// Row 3: OK
		TextView closeBtn = makeStyledButton("OK", Color.parseColor("#3B2537"), Color.parseColor("#2B1B28"), Color.parseColor("#F0C2D0"), 11, Color.parseColor("#633B53"));
		closeBtn.setOnClickListener(new View.OnClickListener() {
			@Override
			public void onClick(View v) {
				finishAffinity();
				Runtime.getRuntime().exit(0);
			}
		});
		LinearLayout.LayoutParams clsLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(34));
		clsLp.setMargins(0, dp(8), 0, 0);
		rightCol.addView(closeBtn, clsLp);

		setContentView(root);
	}

	private String stripEnginePrefix(String s) {
		if (s == null) return "Recovered Crash Report";
		String out = s.trim();
		String[] prefixes = new String[] {
			"Uli Engine - ", "Uli Engine – ", "Uli Engine — ", "Uli Engine • ", "Uli Engine: ",
			"Ulisegas Engine - ", "Ulisegas Engine – ", "Ulisegas Engine • "
		};
		for (String p : prefixes) {
			if (out.startsWith(p)) {
				out = out.substring(p.length()).trim();
				break;
			}
		}
		if (out.isEmpty() || out.equalsIgnoreCase("Uli Engine")) return "Recovered Crash Report";
		return out;
	}

	private TextView makeStyledButton(String label, int topColor, int botColor, int fgColor, int spSize, int strokeColor) {
		TextView tv = new TextView(this);
		tv.setText(label);
		tv.setTextColor(fgColor);
		tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, spSize);
		tv.setTypeface(Typeface.create(Typeface.DEFAULT, Typeface.BOLD));
		tv.setGravity(Gravity.CENTER);
		tv.setBackground(gradRect(topColor, botColor, dp(9), strokeColor, strokeColor != 0 ? dp(1) : 0));
		tv.setClickable(true);
		tv.setFocusable(true);
		return tv;
	}

	private GradientDrawable gradRect(int topColor, int botColor, int radiusPx, int strokeColor, int strokePx) {
		GradientDrawable gd = new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, new int[] { topColor, botColor });
		if (radiusPx > 0) gd.setCornerRadius(radiusPx);
		if (strokePx > 0) gd.setStroke(strokePx, strokeColor);
		return gd;
	}

	private GradientDrawable roundRect(int fillColor, int radiusPx, int strokeColor, int strokePx) {
		GradientDrawable gd = new GradientDrawable();
		gd.setColor(fillColor);
		gd.setCornerRadius(radiusPx);
		if (strokePx > 0) gd.setStroke(strokePx, strokeColor);
		return gd;
	}

	private int dp(int v) {
		return (int) TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics());
	}

	private String safeStr(String s, String fallback) {
		return (s == null || s.trim().isEmpty()) ? fallback : s;
	}

	private void applyFullscreen() {
		if (Build.VERSION.SDK_INT >= 28) {
			WindowManager.LayoutParams lp = getWindow().getAttributes();
			lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
			getWindow().setAttributes(lp);
		}
		getWindow().getDecorView().setSystemUiVisibility(
			View.SYSTEM_UI_FLAG_LAYOUT_STABLE
			| View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
			| View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
			| View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
			| View.SYSTEM_UI_FLAG_FULLSCREEN
			| View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
		);
	}
}
