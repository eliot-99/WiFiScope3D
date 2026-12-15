# WiFiScope 3D
Router signal diye live 3D data — native Kotlin Android app (v1.1; Flutter version phone e khulchilo na).
Live AP scan (RSSI/band/channel/RTT), interactive 3D signal volume heatmap,
realistic room floor plan (walls/doors/furniture attenuation), walk-scan samples
with IDW interpolation, dead-zone detection.
Honest limit: phones don't expose CSI to apps; field is RSSI+RTT+sample based.
Website: https://wifiscope3d.saptarshi0333.workers.dev • Developer: Saptarshi Ghosh
Build: cd native && bash build.sh (aapt2 + kotlinc + d8, no Gradle/Flutter)
