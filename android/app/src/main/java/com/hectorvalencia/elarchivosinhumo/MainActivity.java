package com.hectorvalencia.elarchivosinhumo;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Message;
import android.speech.tts.TextToSpeech;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import java.util.Locale;

/**
 * Archivo Epstein: Verdad Documentada v2.1 FLUIDA — © 2026 Héctor Valencia.
 * WebView con la app en assets (index.html + hv-intro.js v22.4):
 * funciona sin internet. Los enlaces a fuentes oficiales salen al
 * navegador del teléfono. Voz: speechSynthesis del WebView y, si el
 * teléfono no lo trae, puente a la voz nativa de Android (es-MX).
 */
public class MainActivity extends Activity {
    private WebView web;
    private WebView child;
    private TextToSpeech tts;
    private boolean ttsReady = false;

    public class TtsBridge {
        @JavascriptInterface
        public void speak(String text) {
            if (tts != null && ttsReady && text != null) {
                tts.setSpeechRate(0.97f);
                tts.setPitch(1.02f);
                tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "archivo-epstein");
            }
        }
        @JavascriptInterface
        public void speakQueued(String text) {
            // Frases cortas en cola: pausas de respiración, sin solapar voces.
            if (tts != null && ttsReady && text != null) {
                tts.setSpeechRate(0.97f);
                tts.setPitch(1.02f);
                tts.speak(text, TextToSpeech.QUEUE_ADD, null,
                        "archivo-epstein-" + System.nanoTime());
            }
        }
        @JavascriptInterface
        public void cancel() {
            if (tts != null) tts.stop();
        }
    }

    private WebViewClient client() {
        return new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri url = request.getUrl();
                String scheme = url.getScheme();
                if ("file".equals(scheme) || "blob".equals(scheme)
                        || "data".equals(scheme) || "about".equals(scheme)) {
                    return false;
                }
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, url));
                } catch (Exception ignored) {
                    // Sin app que abra el enlace: la app sigue en su pantalla.
                }
                return true;
            }
            @Override
            public void onPageFinished(WebView view, String url) {
                // Si el WebView no trae speechSynthesis, usa la voz nativa.
                view.evaluateJavascript(
                    "if(!window.speechSynthesis){window.SpeechSynthesisUtterance=function(t){this.text=t;this.lang='es-MX';this.rate=1};"
                    + "window.speechSynthesis={speak:function(u){AndroidTts.speak(u.text||'')},"
                    + "cancel:function(){AndroidTts.cancel()},getVoices:function(){return[]}}}", null);
            }
        };
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        tts = new TextToSpeech(this, status -> {
            if (status == TextToSpeech.SUCCESS) {
                int r = tts.setLanguage(new Locale("es", "MX"));
                if (r == TextToSpeech.LANG_MISSING_DATA || r == TextToSpeech.LANG_NOT_SUPPORTED) {
                    // Respaldo latino antes que castellano de España.
                    r = tts.setLanguage(new Locale("es", "US"));
                    if (r == TextToSpeech.LANG_MISSING_DATA || r == TextToSpeech.LANG_NOT_SUPPORTED) {
                        tts.setLanguage(new Locale("es", "ES"));
                    }
                }
                tts.setSpeechRate(0.97f);
                tts.setPitch(1.02f);
                ttsReady = true;
            }
        });
        web = new WebView(this);
        web.setLayerType(android.view.View.LAYER_TYPE_HARDWARE, null);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setLoadWithOverviewMode(true);
        settings.setUseWideViewPort(true);
        settings.setSupportMultipleWindows(true);
        settings.setJavaScriptCanOpenWindowsAutomatically(true);
        web.addJavascriptInterface(new TtsBridge(), "AndroidTts");
        web.setWebViewClient(client());
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onCreateWindow(WebView view, boolean isDialog,
                                          boolean isUserGesture, Message resultMsg) {
                // Resumen imprimible (window.open): ventana hija con Volver.
                child = new WebView(MainActivity.this);
                child.getSettings().setJavaScriptEnabled(true);
                child.setWebViewClient(client());
                setContentView(child);
                WebView.WebViewTransport transport = (WebView.WebViewTransport) resultMsg.obj;
                transport.setWebView(child);
                resultMsg.sendToTarget();
                return true;
            }
        });
        setContentView(web);
        if (savedInstanceState == null) {
            web.loadUrl("file:///android_asset/index.html");
        } else {
            web.restoreState(savedInstanceState);
        }
    }

    @Override
    protected void onPause() {
        if (tts != null) tts.stop();
        if (web != null) web.onPause();
        super.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (web != null) web.onResume();
    }

    @Override
    protected void onDestroy() {
        if (tts != null) { tts.stop(); tts.shutdown(); }
        super.onDestroy();
    }

    @Override
    protected void onSaveInstanceState(Bundle outState) {
        super.onSaveInstanceState(outState);
        if (web != null) web.saveState(outState);
    }

    @Override
    public void onBackPressed() {
        if (child != null) {
            setContentView(web);
            child.destroy();
            child = null;
        } else if (web != null && web.canGoBack()) {
            web.goBack();
        } else {
            super.onBackPressed();
        }
    }
}
