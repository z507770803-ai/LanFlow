
-keep class com.lanflow.app.models.** { *; }

-keep class com.lanflow.app.service.models.** { *; }

# Gson serializes the observation and its run identity by field name.
-keep class com.lanflow.app.ServiceStateMachine$Observation { *; }
-keep class com.lanflow.app.common.RunId { *; }
