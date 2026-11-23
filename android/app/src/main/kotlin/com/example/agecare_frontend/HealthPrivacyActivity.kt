package com.example.agecare_frontend

import android.app.Activity
import android.os.Bundle
import android.widget.ScrollView
import android.widget.TextView

class HealthPrivacyActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val margin = (24 * resources.displayMetrics.density).toInt()
        val notice = TextView(this).apply {
            setText(R.string.health_privacy_notice)
            textSize = 20f
            setPadding(margin, margin, margin, margin)
        }
        setContentView(ScrollView(this).apply { addView(notice) })
    }
}
