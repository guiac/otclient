package com.otclient

import android.os.Bundle
import android.view.MotionEvent
import android.view.ViewGroup
import android.view.WindowManager.LayoutParams
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.github.otclient.databinding.ActivityMainBinding
import com.google.androidgamesdk.GameActivity

class MainActivity : GameActivity() {

    private lateinit var androidManager: AndroidManager

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // GameActivity replaces the manifest's mode; without this a keyboard left open comes back over the login window
        window.setSoftInputMode(LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN or LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        // the game draws under the bars and the keyboard; AndroidManager decides how far it slides up while typing
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val binding = ActivityMainBinding.inflate(layoutInflater)
        findViewById<ViewGroup>(contentViewId).addView(binding.root)

        androidManager = AndroidManager(
            context = this,
            editText = binding.editText,
            previewContainer = binding.keyboardPreviewContainer,
            previewText = binding.inputPreviewText,
            pasteButton = binding.pasteButton,
            copyButton = binding.copyButton,
            gameView = mSurfaceView,
        ).apply {
            nativeInit()
            nativeSetAudioEnabled(true)
        }

        // Track keyboard visibility and height for toolbar positioning
        var lastImeVisible = false
        var lastImeBottom = 0
        ViewCompat.setOnApplyWindowInsetsListener(window.decorView) { view, insets ->
            val imeInsets = insets.getInsets(WindowInsetsCompat.Type.ime())
            val imeVisible = imeInsets.bottom > 0
            if (imeVisible != lastImeVisible || imeInsets.bottom != lastImeBottom) {
                lastImeVisible = imeVisible
                lastImeBottom = imeInsets.bottom
                androidManager.onImeVisibilityChanged(imeVisible, imeInsets.bottom)
            }
            ViewCompat.onApplyWindowInsets(view, insets)
        }

        hideSystemBars()
    }

    override fun onResume() {
        super.onResume()
        androidManager.nativeSetAudioEnabled(true)
    }

    override fun onPause() {
        androidManager.nativeSetAudioEnabled(false)
        super.onPause()
    }

    override fun onDestroy() {
        androidManager.nativeSetAudioEnabled(false)
        super.onDestroy()
    }

    // Touches arrive in window coordinates: while the keyboard keeps the game lifted, they must move down with it
    override fun onTouchEvent(event: MotionEvent): Boolean {
        event.offsetLocation(0f, -mSurfaceView.translationY)
        return super.onTouchEvent(event)
    }

    private fun hideSystemBars() {
        val windowInsetsController = WindowCompat.getInsetsController(window, window.decorView)
        windowInsetsController.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        windowInsetsController.hide(WindowInsetsCompat.Type.systemBars())
    }

    companion object {
        init {
            System.loadLibrary("otclient")
        }
    }
}
