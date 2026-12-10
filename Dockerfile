# Reproducible Flutter + Android SDK environment for CI and APK builds.
FROM ghcr.io/cirruslabs/android-sdk:36

# Pin the same Flutter release the project uses; cirruslabs/flutter stops at
# 3.44 (Dart 3.12), which is too old for freezed 4 in pubspec.lock.
ARG FLUTTER_VERSION=3.47.9
ENV FLUTTER_HOME=/opt/flutter
ENV PATH=$FLUTTER_HOME/bin:$PATH

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
 && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
    | tar -xJ -C /opt \
 && git config --global --add safe.directory "$FLUTTER_HOME" \
 && flutter --version

WORKDIR /app

# Resolve dependencies first so source edits reuse this layer.
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

COPY . .

# A host-only Java path (e.g. Android Studio's JBR) must not break container builds.
# Keep Gradle within the memory a CI container actually has.
RUN sed -i \
      -e '/^org\.gradle\.java\.home=/d' \
      -e 's/-Xmx[0-9]*[gGmM]/-Xmx3g/' \
      -e 's/MaxMetaspaceSize=[0-9]*[gGmM]/MaxMetaspaceSize=1g/' \
      android/gradle.properties \
 && printf 'kotlin.daemon.jvmargs=-Xmx1g\n' >> android/gradle.properties
ENV GRADLE_OPTS=-Dorg.gradle.daemon=false

# Default check; pass your own command to build or test something else.
CMD ["sh", "-c", "flutter analyze && flutter test"]
