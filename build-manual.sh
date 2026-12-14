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

# AndroidX deps (FlutterActivity supertypes)
mkdir -p $M/deps-classes
DEP_JARS=""
for aar in $M/deps/*.aar; do
  n=$(basename $aar .aar); mkdir -p $M/aar/$n
  (cd $M/aar/$n && unzip -oq ../../deps/$n.aar)
  cp $M/aar/$n/classes.jar $M/deps-classes/$n.jar
  DEP_JARS="$DEP_JARS:$M/deps-classes/$n.jar"
done
for jar in $M/deps/*.jar; do DEP_JARS="$DEP_JARS:$jar"; done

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

# Dex: app classes + flutter.jar + kotlin stdlib
(cd $M/classes && jar cf ../app-classes.jar .)
$BT/d8 --release --min-api 26 --lib "$AJAR" --output $M/dex \
  $M/app-classes.jar \
  $FLUTTER/bin/cache/artifacts/engine/android-arm64-release/flutter.jar \
  "$STDLIB" $M/deps-classes/*.jar $M/deps/*.jar

# Resources + manifest
$BT/aapt2 compile --dir android/app/src/main/res -o $M/res.zip
RES_ZIPS="$M/res.zip"
for d in $M/aar/*/res; do
  [ -d "$d" ] || continue
  n=$(basename $(dirname $d))
  $BT/aapt2 compile --dir "$d" -o $M/res-$n.zip 2>/dev/null && RES_ZIPS="$RES_ZIPS $M/res-$n.zip" || true
done
$BT/aapt2 link -o $M/base.apk -I "$AJAR" --manifest android/app/src/main/AndroidManifest.xml \
  --min-sdk-version 26 --target-sdk-version 34 --version-code 1 --version-name 1.0 \
  --auto-add-overlay $RES_ZIPS

# Assemble final APK
cp $M/base.apk $M/unsigned.apk
mkdir -p $M/stage/assets
cp -r build/flutter_assets $M/stage/assets/
cp $FLUTTER/bin/cache/artifacts/engine/linux-x64/icudtl.dat $M/stage/assets/flutter_assets/
cp $M/dex/classes*.dex $M/stage/
mkdir -p $M/stage/lib/arm64-v8a
cp $M/lib/arm64-v8a/libapp.so $M/stage/lib/arm64-v8a/
cp $M/lib/arm64-v8a/libflutter.so $M/stage/lib/arm64-v8a/ 2>/dev/null || cp $M/engine.jar $M/stage/lib/arm64-v8a/
(cd $M/stage && zip -qr ../unsigned.apk classes*.dex assets lib)
$BT/zipalign -f 4 $M/unsigned.apk $M/aligned.apk
[ -f $M/key.jks ] || keytool -genkeypair -keystore $M/key.jks -storepass wifiscope -keypass wifiscope \
  -alias wifiscope -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=WiFiScope" >/dev/null 2>&1
$BT/apksigner sign --ks $M/key.jks --ks-pass pass:wifiscope --key-pass pass:wifiscope \
  --out dist/WiFiScope3D-v1.0.apk $M/aligned.apk
$BT/apksigner verify dist/WiFiScope3D-v1.0.apk && echo SIGNED-OK
ls -la dist/
