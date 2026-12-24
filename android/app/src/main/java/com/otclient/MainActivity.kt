package com.otclient

import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ViewGroup
import android.view.WindowManager.LayoutParams
import androidx.activity.OnBackPressedCallback
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.github.otclient.databinding.ActivityMainBinding
import com.google.androidgamesdk.GameActivity

class MainActivity : GameActivity() {

    private lateinit var androidManager: AndroidManager
    private lateinit var editText: FakeEditText

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // GameActivity replaces the manifest's mode; without this a keyboard left open comes back over the login window
        window.setSoftInputMode(LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN or LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        window.addFlags(LayoutParams.FLAG_KEEP_SCREEN_ON) // a sleeping screen pauses the app: it would stop the first download and drop the player
        // the game draws under the bars and the keyboard; AndroidManager decides how far it slides up while typing
        WindowCompat.setDecorFitsSystemWindows(window, false)
        // the strip around the camera gets the dark colour of the phone screen (game_celular) instead of black, and the game stays out of it
        window.attributes = window.attributes.apply {
            layoutInDisplayCutoutMode = LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
        // known before the first frame, so the game surface is born with its final size instead of shrinking while it starts
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay.cutout?.let { keepOutOfCutout(it.safeInsetLeft, it.safeInsetTop, it.safeInsetRight) }
        }
        window.setBackgroundDrawable(ColorDrawable(Color.rgb(0x12, 0x0D, 0x10)))
        val binding = ActivityMainBinding.inflate(layoutInflater)
        findViewById<ViewGroup>(contentViewId).addView(binding.root)
        editText = binding.editText
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() = sendBack()
        })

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
            val cutout = insets.getInsets(WindowInsetsCompat.Type.displayCutout())
            keepOutOfCutout(cutout.left, cutout.top, cutout.right)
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

    // Touches arrive in window coordinates: the game starts after the camera strip and is lifted by the keyboard
    override fun onTouchEvent(event: MotionEvent): Boolean {
        event.offsetLocation(-mSurfaceView.left.toFloat(), -mSurfaceView.top - mSurfaceView.translationY)
        return super.onTouchEvent(event)
    }

    // Back never leaves the game by accident: it is the Escape key, which closes the window that is open
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode != KeyEvent.KEYCODE_BACK)
            return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_UP && !event.isCanceled)
            sendBack()
        return true
    }

    private fun sendBack() {
        editText.onNativeKeyDown(KeyEvent.KEYCODE_BACK)
        editText.onNativeKeyUp(KeyEvent.KEYCODE_BACK)
    }

    private fun keepOutOfCutout(left: Int, top: Int, right: Int) {
        val content = findViewById<ViewGroup>(contentViewId)
        if (content.paddingLeft != left || content.paddingTop != top || content.paddingRight != right) {
            Log.d("OTClientMobile", "cutout: left=$left top=$top right=$right")
            content.setPadding(left, top, right, 0)
        }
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
