package com.mohit.phoneremote;

import android.app.Activity;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * Phone Remote — tiny WebView wrapper around the PhoneRemote web page
 * served by PhoneRemote.exe on the PC.
 *
 * Behaviour:
 *  - Pehli baar: address daalne ki screen (http://IP:PORT)
 *  - Address save ho jaye to app khulte hi seedha page load
 *  - Page load fail (PC band / IP badal gaya) to dobara address screen
 */
public class MainActivity extends Activity {

    private static final int FILE_CHOOSER = 1001;
    private static final String BG = "#0e1116";

    private FrameLayout root;
    private WebView web;
    private SharedPreferences prefs;
    private ValueCallback<Uri[]> fileCallback;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("remote", MODE_PRIVATE);

        root = new FrameLayout(this);
        root.setBackgroundColor(Color.parseColor(BG));
        setContentView(root);

        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        // system bars ka rang — nav bar transparent (peeche content dikhe), icons safed
        try {
            getWindow().setStatusBarColor(Color.parseColor("#0E1116"));
            getWindow().setNavigationBarColor(Color.TRANSPARENT);
        } catch (Exception ignored) { }
        if (Build.VERSION.SDK_INT >= 29) {
            try { getWindow().setNavigationBarDividerColor(Color.TRANSPARENT); } catch (Exception ignored) { }
        }

        String saved = prefs.getString("url", "");
        if (saved == null || saved.isEmpty()) {
            showSetup();
        } else {
            open(saved);
        }
    }

    private int dp(float v) {
        return (int) (v * getResources().getDisplayMetrics().density);
    }

    private void showSetup() {
        if (web != null) {
            web.destroy();
            web = null;
        }
        hideBars();

        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setPadding(dp(28), dp(28), dp(28), dp(28));

        TextView title = new TextView(this);
        title.setText("PC Controller");
        title.setTextColor(Color.parseColor("#dbe6f5"));
        title.setTextSize(26);
        title.setGravity(Gravity.CENTER);
        box.addView(title);

        TextView hint = new TextView(this);
        hint.setText("PC ka address daalo\n(jaise 192.168.1.5:8765)");
        hint.setTextColor(Color.parseColor("#8aa0b8"));
        hint.setTextSize(15);
        hint.setGravity(Gravity.CENTER);
        hint.setPadding(0, dp(10), 0, dp(22));
        box.addView(hint);

        final EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        input.setTextColor(Color.WHITE);
        input.setHintTextColor(Color.parseColor("#5b6b7d"));
        input.setHint("http://192.168.1.5:8765");
        String last = prefs.getString("url", "");
        if (last != null && !last.isEmpty()) {
            input.setText(last);
        }
        GradientDrawable fieldBg = new GradientDrawable();
        fieldBg.setColor(Color.parseColor("#151b23"));
        fieldBg.setCornerRadius(dp(14));
        input.setBackground(fieldBg);
        input.setPadding(dp(16), dp(14), dp(16), dp(14));
        LinearLayout.LayoutParams fieldParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        box.addView(input, fieldParams);

        // clipboard me address ho to khud bhar do (saved nahi hai tab)
        if (input.getText().length() == 0) {
            try {
                ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
                if (cm != null && cm.hasPrimaryClip() && cm.getPrimaryClip().getItemCount() > 0) {
                    CharSequence cs = cm.getPrimaryClip().getItemAt(0).coerceToText(this);
                    String clip = cs == null ? "" : cs.toString().trim();
                    if (clip.length() > 6 && clip.length() < 120
                            && (clip.matches("[0-9]{1,3}(\\.[0-9]{1,3}){3}(:[0-9]{2,5})?")
                                || clip.matches("https?://\\S+"))) {
                        input.setText(clip);
                    }
                }
            } catch (Exception ignored) { }
        }

        Button connect = new Button(this);
        connect.setText("CONNECT");
        connect.setTextSize(16);
        connect.setTextColor(Color.parseColor("#0b1016"));
        GradientDrawable btnBg = new GradientDrawable();
        btnBg.setColor(Color.parseColor("#7fd1c8"));
        btnBg.setCornerRadius(dp(14));
        connect.setBackground(btnBg);
        LinearLayout.LayoutParams btnParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(52));
        btnParams.topMargin = dp(18);
        connect.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                String url = input.getText().toString().trim();
                if (url.isEmpty()) {
                    return;
                }
                if (!url.startsWith("http://") && !url.startsWith("https://")) {
                    url = "http://" + url;
                }
                prefs.edit().putString("url", url).apply();
                open(url);
            }
        });
        box.addView(connect, btnParams);

        TextView foot = new TextView(this);
        foot.setText("Address badalne ke liye: page load na ho to ye screen\napne aap aa jayegi — ya app ko band karke kholo.");
        foot.setTextColor(Color.parseColor("#5b6b7d"));
        foot.setTextSize(12);
        foot.setGravity(Gravity.CENTER);
        foot.setPadding(0, dp(20), 0, 0);
        box.addView(foot);

        root.removeAllViews();
        root.addView(box, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
    }

    private void open(String url) {
        web = new WebView(this);
        web.setBackgroundColor(Color.parseColor(BG));

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setUseWideViewPort(true);
        s.setLoadWithOverviewMode(true);
        s.setAllowFileAccess(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setCacheMode(WebSettings.LOAD_DEFAULT);

        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                hideBars();
            }

            @Override
            public void onReceivedError(WebView view, int errorCode, String description, String failingUrl) {
                // PC band hai ya IP badal gaya -> address screen wapas
                showSetup();
            }
        });

        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback,
                                             FileChooserParams params) {
                if (fileCallback != null) {
                    fileCallback.onReceiveValue(null);
                }
                fileCallback = callback;
                try {
                    Intent intent = params.createIntent();
                    intent.addCategory(Intent.CATEGORY_OPENABLE);
                    startActivityForResult(intent, FILE_CHOOSER);
                    return true;
                } catch (Exception e) {
                    fileCallback = null;
                    return false;
                }
            }
        });

        hideBars();
        root.removeAllViews();
        root.addView(web, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        web.loadUrl(url);
    }

    private void hideBars() {
        // Nav bar transparent overlay: 3 buttons (back/home/recents) hamesha visible,
        // unke peeche app ka content dikhta rahe. Status bar normal (header kat na jaye).
        View decor = getWindow().getDecorView();
        decor.setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                        | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode == FILE_CHOOSER) {
            if (fileCallback != null) {
                fileCallback.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(resultCode, data));
                fileCallback = null;
            }
            return;
        }
        super.onActivityResult(requestCode, resultCode, data);
    }

    @Override
    public void onBackPressed() {
        if (web != null && web.canGoBack()) {
            web.goBack();
            return;
        }
        // pehla back: address screen (naya address daalne ke liye), dusra back: exit
        if (web != null) {
            showSetup();
            return;
        }
        super.onBackPressed();
    }

    @Override
    public boolean dispatchKeyEvent(android.view.KeyEvent event) {
        int kc = event.getKeyCode();
        if (kc == android.view.KeyEvent.KEYCODE_VOLUME_UP || kc == android.view.KeyEvent.KEYCODE_VOLUME_DOWN) {
            // Phone ke volume button se PC ka volume (Windows media key) badlo
            if (event.getAction() == android.view.KeyEvent.ACTION_DOWN && web != null) {
                final int dir = (kc == android.view.KeyEvent.KEYCODE_VOLUME_UP) ? 1 : -1;
                web.post(new Runnable() {
                    @Override public void run() {
                        web.evaluateJavascript("window.hwVol&&window.hwVol(" + dir + ")", null);
                    }
                });
            }
            return true;   // phone ka apna volume change mat karo
        }
        return super.dispatchKeyEvent(event);
    }

    @Override
    protected void onDestroy() {
        if (web != null) {
            web.destroy();
            web = null;
        }
        super.onDestroy();
    }
}
