package com.lanflow.app.service.models

data class NotificationParams(
    val title: String = "LanFlow",
    val stopText: String = "STOP",
    val onlyStatisticsProxy: Boolean = false,
    val showStopAction: Boolean = true,
)
