# Keep all of DeskReach's own code: the Mac starts Server by name (app_process … Server), and the
# system starts the keyboard service by name, so the shrinker can't see that they're used.
-keep class com.mymaclab.deskreach.** { *; }
