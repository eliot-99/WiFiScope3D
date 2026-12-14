#!/bin/bash
# Manual APK build (Gradle daemon cannot run in this VM):
# Flutter AOT (frontend_server + gen_snapshot) + aapt2 + kotlinc-embeddable + d8.
set -e
cd "$(dirname "$0")"
SDK="$HOME/workspace/tools/android-build/sdk"
JDK="$HOME/workspace/tools/android-build/jdk"
FLUTTER="$HOME/workspace/tools/flutter"
GRADLE_LIB="$HOME/workspace/tools/android-build/gradle-8.11.1/lib"
export PATH="$JDK/bin:$FLUTTER/bin:$PATH"
BT="$SDK/build-tools/34.0.0"; AJAR="$SDK/platforms/android-34/android.jar"
M=build/manual; mkdir -p $M/classes $M/dex $M/lib/arm64-v8a dist

flutter build bundle --release >/dev/null
$FLUTTER/bin/cache/dart-sdk/bin/dartaotruntime \
  $FLUTTER/bin/cache/artifacts/engine/linux-x64/frontend_server_aot.dart.snapshot \
  --sdk-root $FLUTTER/bin/cache/artifacts/engine/common/flutter_patched_sdk_product/ \
  --target=flutter --aot --tfa -Ddart.vm.product=true \
  --packages=.dart_tool/package_config.json --output-dill=build/app.dill lib/main.dart >/dev/null
$FLUTTER/bin/cache/artifacts/engine/android-arm64-release/linux-x64/gen_snapshot \
  --deterministic --snapshot_kind=app-aot-elf \
  --elf=$M/lib/arm64-v8a/libapp.so build/app.dill
ENG=$(cat $FLUTTER/bin/internal/engine.version)
[ -f $M/engine.jar ] || curl -sfL -o $M/engine.jar \
  "https://storage.googleapis.com/download.flutter.io/io/flutter/arm64_v8a_release/1.0.0-$ENG/arm64_v8a_release-1.0.0-$ENG.jar"
(cd $M && unzip -oq engine.jar)

# AndroidX deps: FULL transitive closure incl. emoji2/profileinstaller/vectordrawable/
# lifecycle+activity+savedstate-ktx/core-viewtree (v1.0.2, same fix as RadarMitra v1.0.2:
# v1.0.1 still lacked these + GeneratedPluginRegistrant + merged startup manifest)
mkdir -p $M/deps2
for a in "androidx/activity/activity/1.8.2/activity-1.8.2.aar" "androidx/lifecycle/lifecycle-common/2.7.0/lifecycle-common-2.7.0.jar" "androidx/lifecycle/lifecycle-runtime/2.7.0/lifecycle-runtime-2.7.0.aar" "androidx/lifecycle/lifecycle-viewmodel/2.7.0/lifecycle-viewmodel-2.7.0.aar" "androidx/lifecycle/lifecycle-viewmodel-savedstate/2.7.0/lifecycle-viewmodel-savedstate-2.7.0.aar" "androidx/savedstate/savedstate/1.2.1/savedstate-1.2.1.aar" "androidx/core/core/1.12.0/core-1.12.0.aar" "androidx/annotation/annotation-jvm/1.7.0/annotation-jvm-1.7.0.jar" "androidx/collection/collection-jvm/1.4.0/collection-jvm-1.4.0.jar" "androidx/versionedparcelable/versionedparcelable/1.1.1/versionedparcelable-1.1.1.aar" "androidx/customview/customview/1.1.0/customview-1.1.0.aar" "androidx/loader/loader/1.1.0/loader-1.1.0.aar" "androidx/cursoradapter/cursoradapter/1.0.0/cursoradapter-1.0.0.aar" "androidx/drawerlayout/drawerlayout/1.1.1/drawerlayout-1.1.1.aar" "androidx/viewpager/viewpager/1.0.0/viewpager-1.0.0.aar" "androidx/arch/core/core-common/2.2.0/core-common-2.2.0.jar" "androidx/arch/core/core-runtime/2.2.0/core-runtime-2.2.0.aar" "androidx/concurrent/concurrent-futures/1.1.0/concurrent-futures-1.1.0.jar" "androidx/lifecycle/lifecycle-livedata-core/2.7.0/lifecycle-livedata-core-2.7.0.aar" "androidx/lifecycle/lifecycle-process/2.7.0/lifecycle-process-2.7.0.aar" "androidx/fragment/fragment/1.6.2/fragment-1.6.2.aar" "androidx/interpolator/interpolator/1.0.0/interpolator-1.0.0.aar" "androidx/tracing/tracing/1.2.0/tracing-1.2.0.aar" "androidx/window/window/1.2.0/window-1.2.0.aar" "androidx/window/window-java/1.2.0/window-java-1.2.0.aar" "androidx/core/core-ktx/1.12.0/core-ktx-1.12.0.aar" "androidx/startup/startup-runtime/1.1.1/startup-runtime-1.1.1.aar" "androidx/emoji2/emoji2/1.3.0/emoji2-1.3.0.aar" "androidx/emoji2/emoji2-views-helper/1.3.0/emoji2-views-helper-1.3.0.aar" "androidx/profileinstaller/profileinstaller/1.3.1/profileinstaller-1.3.1.aar" "androidx/vectordrawable/vectordrawable/1.1.0/vectordrawable-1.1.0.aar" "androidx/vectordrawable/vectordrawable-animated/1.1.0/vectordrawable-animated-1.1.0.aar" "androidx/annotation/annotation-experimental/1.3.1/annotation-experimental-1.3.1.aar" "androidx/collection/collection-ktx/1.4.0/collection-ktx-1.4.0.jar" "androidx/lifecycle/lifecycle-runtime-ktx/2.7.0/lifecycle-runtime-ktx-2.7.0.aar" "androidx/lifecycle/lifecycle-viewmodel-ktx/2.7.0/lifecycle-viewmodel-ktx-2.7.0.aar" "androidx/activity/activity-ktx/1.8.2/activity-ktx-1.8.2.aar" "androidx/savedstate/savedstate-ktx/1.2.1/savedstate-ktx-1.2.1.aar" "androidx/customview/customview-poolingcontainer/1.0.0/customview-poolingcontainer-1.0.0.aar" "androidx/core/core-viewtree/1.0.0/core-viewtree-1.0.0.aar"; do
  f="$M/deps2/$(basename $a)"
  [ -s "$f" ] || curl -sfL -o "$f" "https://dl.google.com/dl/android/maven2/$a"
done
[ -s $M/deps2/kotlinx-coroutines-android-1.6.4.jar ] || curl -sfL -o $M/deps2/kotlinx-coroutines-android-1.6.4.jar "https://repo1.maven.org/maven2/org/jetbrains/kotlinx/kotlinx-coroutines-android/1.6.4/kotlinx-coroutines-android-1.6.4.jar"
[ -s $M/deps2/listenablefuture-1.0.jar ] || curl -sfL -o $M/deps2/listenablefuture-1.0.jar "https://repo1.maven.org/maven2/com/google/guava/listenablefuture/1.0/listenablefuture-1.0.jar"
rm -rf $M/deps-classes $M/aar $M/gen $M/classes $M/dex
mkdir -p $M/deps-classes $M/gen $M/classes $M/dex
DEP_JARS=""
for aar in $M/deps2/*.aar; do
  n=$(basename $aar .aar); mkdir -p $M/aar/$n
  (cd $M/aar/$n && unzip -oq ../../deps2/$n.aar)
  cp $M/aar/$n/classes.jar $M/deps-classes/$n.jar
  DEP_JARS="$DEP_JARS:$M/deps-classes/$n.jar"
done
for jar in $M/deps2/*.jar; do DEP_JARS="$DEP_JARS:$jar"; done

# Compile MainActivity.kt
KOTLIN_JAR=$(ls $GRADLE_LIB/kotlin-compiler-embeddable-*.jar | head -1)
STDLIB=$GRADLE_LIB/kotlin-stdlib-2.0.20.jar
java -cp "$KOTLIN_JAR:$STDLIB:$GRADLE_LIB/annotations-24.0.1.jar:$GRADLE_LIB/trove4j-1.0.20200330.jar:$GRADLE_LIB/kotlinx-coroutines-core-jvm-1.6.4.jar" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler \
  -classpath "$AJAR:$STDLIB$DEP_JARS:$FLUTTER/bin/cache/artifacts/engine/android-arm64-release/flutter.jar" -jvm-target 1.8 -no-stdlib -no-reflect \
  -d $M/classes \
  android/app/src/main/kotlin/com/wifiscope/wifiscope3d/MainActivity.kt 2>/dev/null || \
java -cp "$KOTLIN_JAR:$STDLIB:$GRADLE_LIB/annotations-24.0.1.jar:$GRADLE_LIB/trove4j-1.0.20200330.jar:$GRADLE_LIB/kotlinx-coroutines-core-jvm-1.6.4.jar" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler \
  -classpath "$AJAR:$STDLIB$DEP_JARS:$FLUTTER/bin/cache/artifacts/engine/android-arm64-release/flutter.jar" -jvm-target 1.8 -no-stdlib -no-reflect \
  -d $M/classes \
  android/app/src/main/kotlin/com/wifiscope/wifiscope3d/MainActivity.kt

# Resources + manifest + AndroidX R classes (missing R = startup crash)
$BT/aapt2 compile --dir android/app/src/main/res -o $M/res.zip
RES_ZIPS="$M/res.zip"; EXTRA_PKGS=""
for d in $M/aar/*/res; do
  [ -d "$d" ] || continue
  n=$(basename $(dirname $d))
  pkg=$(grep -o 'package="[^"]*"' $M/aar/$n/AndroidManifest.xml 2>/dev/null | head -1 | cut -d'"' -f2)
  if [ -n "$(find $d -type f | head -1)" ]; then
    $BT/aapt2 compile --dir "$d" -o $M/res-$n.zip && RES_ZIPS="$RES_ZIPS $M/res-$n.zip"
    [ -n "$pkg" ] && EXTRA_PKGS="$EXTRA_PKGS:$pkg"
  fi
done
EXTRA_PKGS=$(echo "$EXTRA_PKGS" | sed 's/^://')
VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d+ -f1)
VCODE=$(grep '^version:' pubspec.yaml | awk '{print $2}' | cut -d+ -f2)
$BT/aapt2 link -o $M/base.apk -I "$AJAR" --manifest android/app/src/main/AndroidManifest.xml \
  --java $M/gen --extra-packages "$EXTRA_PKGS" \
  --min-sdk-version 26 --target-sdk-version 34 --version-code "$VCODE" --version-name "$VERSION" \
  --auto-add-overlay $RES_ZIPS
javac -cp "$AJAR:$FLUTTER/bin/cache/artifacts/engine/android-arm64-release/flutter.jar$DEP_JARS" -d $M/classes $(find $M/gen -name '*.java') android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java

# Dex: app+R classes + flutter.jar + kotlin stdlib + full AndroidX
(cd $M/classes && jar cf ../app-classes.jar .)
$BT/d8 --release --min-api 26 --lib "$AJAR" --output $M/dex \
  $M/app-classes.jar \
  $FLUTTER/bin/cache/artifacts/engine/android-arm64-release/flutter.jar \
  "$STDLIB" $M/deps-classes/*.jar $M/deps2/*.jar

# Assemble final APK
cp $M/base.apk $M/unsigned.apk
mkdir -p $M/stage/assets
cp -r build/flutter_assets $M/stage/assets/
cp $FLUTTER/bin/cache/artifacts/engine/linux-x64/icudtl.dat $M/stage/assets/flutter_assets/
cp $M/dex/classes*.dex $M/stage/
mkdir -p $M/stage/lib/arm64-v8a
cp $M/lib/arm64-v8a/libapp.so $M/stage/lib/arm64-v8a/
cp $M/lib/arm64-v8a/libflutter.so $M/stage/lib/arm64-v8a/ 2>/dev/null || cp $M/engine.jar $M/stage/lib/arm64-v8a/
(cd $M/stage && zip -qr ../unsigned.apk classes*.dex && zip -qr0 ../unsigned.apk assets lib)
$BT/zipalign -f -p 4 $M/unsigned.apk $M/aligned.apk
[ -f $M/key.jks ] || keytool -genkeypair -keystore $M/key.jks -storepass wifiscope -keypass wifiscope \
  -alias wifiscope -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=WiFiScope" >/dev/null 2>&1
$BT/apksigner sign --min-sdk-version 26 --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true --ks $M/key.jks --ks-pass pass:wifiscope --key-pass pass:wifiscope \
  --out dist/WiFiScope3D-v$VERSION.apk $M/aligned.apk
$BT/apksigner verify dist/WiFiScope3D-v$VERSION.apk && echo SIGNED-OK
ls -lh dist/WiFiScope3D-v$VERSION.apk
sha256sum dist/WiFiScope3D-v$VERSION.apk
