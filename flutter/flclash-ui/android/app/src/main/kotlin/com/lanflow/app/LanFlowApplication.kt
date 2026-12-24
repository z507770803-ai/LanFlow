package com.lanflow.app

import android.app.Application
import android.content.Context
import com.lanflow.app.common.GlobalState

class LanFlowApplication : Application() {
    override fun attachBaseContext(base: Context?) {
        super.attachBaseContext(base)
        GlobalState.init(this)
    }

    override fun onCreate() {
        super.onCreate()
        UsageCollector.launch()
    }
}
