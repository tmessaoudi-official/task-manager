# Glance starts these by their name. Its own rule keeps the class but not the constructor, so that in a release build a
# tick on the widget did nothing (SPK-008).
-keep class * implements androidx.glance.appwidget.action.ActionCallback { <init>(); }
