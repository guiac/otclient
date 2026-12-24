package com.otclient

import android.content.Context
import android.util.AttributeSet
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.InputConnection
import android.view.inputmethod.EditorInfo

class FakeEditText : View, View.OnKeyListener {
    // stays null until the soft keyboard opens: a hardware key pressed before that must not crash the game
    private var ic: InputConnection? = null

    init {
        isFocusableInTouchMode = true
        isFocusable = true
        setOnKeyListener(this)
    }

    constructor(context: Context?) : this(context, null)

    constructor(context: Context?, attrs: AttributeSet?) : this(context, attrs, -1)

    constructor(context: Context?, attrs: AttributeSet?, defStyleAttr: Int) : this(context, attrs, defStyleAttr, -1)

    constructor(context: Context?, attrs: AttributeSet?, defStyleAttr: Int, defStyleRes: Int) : super(context, attrs, defStyleAttr, defStyleRes)

    fun commitText(text: String) {
        val connection = ic ?: NativeInputConnection(this, true).also { ic = it }
        connection.commitText(text, 1)
    }

    override fun onCheckIsTextEditor(): Boolean {
        return true
    }

    // This handles the hardware keyboard input
    override fun onKey(v: View, keyCode: Int, event: KeyEvent): Boolean {
        if (event.isPrintingKey || keyCode == KeyEvent.KEYCODE_SPACE) {
            if (event.action == KeyEvent.ACTION_DOWN) {
                commitText(event.unicodeChar.toChar().toString())
            }
            return true
        }
        if (event.action == KeyEvent.ACTION_DOWN) {
            onNativeKeyDown(keyCode)
            return true
        } else if (event.action == KeyEvent.ACTION_UP) {
            onNativeKeyUp(keyCode)
            return true
        }
        return false
    }

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection {
        return NativeInputConnection(this, true).also { ic = it }
    }

    external fun onNativeKeyDown(keyCode: Int)
    external fun onNativeKeyUp(keyCode: Int)
}