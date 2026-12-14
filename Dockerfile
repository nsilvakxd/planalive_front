FROM ubuntu:24.04 AS build
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils zip libglu1-mesa && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch 3.44.8 https://github.com/flutter/flutter.git /opt/flutter

ENV PATH="/opt/flutter/bin:${PATH}"
ENV TAR_OPTIONS="--no-same-owner"

WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

COPY . .
ARG PLANALIVE_API_URL

RUN case "$PLANALIVE_API_URL" in https://?*) ;; *) echo "Defina PLANALIVE_API_URL com a URL HTTPS do backend." >&2; exit 1 ;; esac \
    && flutter build web --release --no-pub --dart-define=PLANALIVE_API_URL="${PLANALIVE_API_URL%/}"

FROM nginx:alpine
ENV PORT=8080 NGINX_ENVSUBST_FILTER="^PORT$"

COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/build/web /usr/share/nginx/html

EXPOSE 8080