# The OpenHabits web app: the Flutter app built for browsers, served next to
# the server. It forwards /api/ to the server, so the browser only ever talks
# to this one address. Build from the repo root:
#
#   docker build -f apps/client/Dockerfile .

# The built web app is the same on every machine, so it's built once on the
# build machine's own architecture, even when the image is for another one.
FROM --platform=$BUILDPLATFORM debian:bookworm-slim AS build

# There's no published Flutter image for every release, so Flutter is fetched
# by its version tag. Keep this the same as .fvmrc.
ARG FLUTTER_VERSION=3.50.0
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
  && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git /flutter
ENV PATH=/flutter/bin:$PATH
RUN flutter config --no-analytics --no-cli-animations >/dev/null \
  && flutter precache --web

WORKDIR /app
# Dependencies first, so changing the app's code doesn't fetch them again.
COPY pubspec.yaml pubspec.lock ./
COPY packages/core/pubspec.yaml packages/core/
COPY apps/server/pubspec.yaml apps/server/
COPY apps/client/pubspec.yaml apps/client/
RUN flutter pub get --directory apps/client

COPY packages/core packages/core
COPY apps/server apps/server
COPY apps/client apps/client
WORKDIR /app/apps/client
# --no-web-resources-cdn: everything the page needs is in the image, so it
# works on a home network with no internet connection.
RUN flutter build web --release --no-web-resources-cdn

FROM nginxinc/nginx-unprivileged:1.29-alpine
COPY --from=build /app/apps/client/build/web/ /usr/share/nginx/html/
# The official image fills in ${...} from the environment when it starts.
COPY apps/client/web_server.conf.template /etc/nginx/templates/default.conf.template

# The port this listens on, and where the OpenHabits server is.
ENV OPENHABITS_WEB_PORT=8081
ENV OPENHABITS_SERVER=http://127.0.0.1:8080
EXPOSE 8081
HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
  CMD wget -q -O /dev/null "http://127.0.0.1:${OPENHABITS_WEB_PORT}/" || exit 1
