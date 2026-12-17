##### syntax=nobidev/dockerfile
FROM nginx:1.31.11 AS otel
ARG OTEL_VERSION=0.1.2
RUN <<-EOF
   set -e
   . /etc/os-release
   echo "deb [signed-by=/etc/apt/keyrings/nginx-archive-keyring.gpg] https://nginx.org/packages/mainline/debian/ ${VERSION_CODENAME} nginx" > /etc/apt/sources.list.d/nginx.list
   apt-get update
   apt-get install -y --no-install-recommends nginx-module-otel=${NGINX_VERSION}+${OTEL_VERSION}-${PKG_RELEASE}
   mkdir -p /out && cp /usr/lib/nginx/modules/ngx_otel_module.so /out/
EOF

FROM nginx:1.31.11 AS geoip2
ARG GEOIP2_MODULE_VERSION=3.4
RUN <<-EOF
   set -e
   apt-get update
   apt-get install -y --no-install-recommends curl ca-certificates build-essential libpcre2-dev zlib1g-dev libssl-dev libmaxminddb-dev
   mkdir -p /build && cd /build
   curl -fsSL https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz | tar xz
   curl -fsSL https://github.com/leev/ngx_http_geoip2_module/archive/refs/tags/${GEOIP2_MODULE_VERSION}.tar.gz | tar xz
   cd nginx-${NGINX_VERSION}
   ./configure --with-compat --with-stream --add-dynamic-module=../ngx_http_geoip2_module-${GEOIP2_MODULE_VERSION}
   make modules
   mkdir -p /out && cp objs/ngx_http_geoip2_module.so objs/ngx_stream_geoip2_module.so /out/
EOF

FROM geoip2 AS geoip-db
ARG GEOIP_DB=on
ARG GEOIP_DB_DATE=
RUN --mount=type=secret,id=maxmind_account,env=MAXMIND_ACCOUNT_ID \
    --mount=type=secret,id=maxmind_license,env=MAXMIND_LICENSE_KEY <<-EOF
   set -e
   echo "GeoLite2 download: GEOIP_DB=${GEOIP_DB} GEOIP_DB_DATE=${GEOIP_DB_DATE}"
   mkdir -p /out/GeoIP && rm -rf /out/GeoIP/*
   if [ "${GEOIP_DB}" = "on" ]; then
     if [ -z "${MAXMIND_ACCOUNT_ID}" ] || [ -z "${MAXMIND_LICENSE_KEY}" ]; then
       echo "Missing MaxMind secrets (maxmind_account, maxmind_license): pass them with --secret, or build with --build-arg GEOIP_DB=off" >&2
       exit 1
     fi
     curl -fsSL -u "${MAXMIND_ACCOUNT_ID}:${MAXMIND_LICENSE_KEY}" -o /tmp/geoip.tar.gz \
       "https://download.maxmind.com/geoip/databases/GeoLite2-Country/download?suffix=tar.gz"
     tar xzf /tmp/geoip.tar.gz --strip-components=1 -C /out/GeoIP --wildcards '*.mmdb'
   fi
EOF

FROM nginx:1.31.11
RUN <<-EOF
   apt-get update
   apt-get install -y curl dnsutils netcat-openbsd iputils-ping libbrotli-dev libc-ares2 libmaxminddb0
EOF
COPY --from=geoip2 /out/*.so /usr/lib/nginx/modules/
ARG GEOIP_DB=on
ARG GEOIP_DB_DATE=
RUN --mount=type=bind,from=geoip-db,source=/out/GeoIP,target=/tmp/GeoIP <<-EOF
   set -e
   echo "GeoLite2 install: GEOIP_DB=${GEOIP_DB} GEOIP_DB_DATE=${GEOIP_DB_DATE}"
   mkdir -p /usr/share/GeoIP
   cp -a /tmp/GeoIP/. /usr/share/GeoIP/
EOF
# 
WORKDIR /etc/nginx
RUN curl https://getmic.ro | bash
RUN mv ./micro /usr/local/bin
COPY conf.d conf.d
COPY nginx.conf nginx.conf
RUN rm -f /etc/nginx/modules && mkdir -p /etc/nginx/modules
COPY --from=otel /out/ngx_otel_module.so modules/
COPY modules-available modules-available
RUN mkdir -p modules-enabled && ln -sf /etc/nginx/modules-available/nginx.conf modules-enabled/nginx.conf
COPY routes.d routes.d
COPY sites-available sites-available
COPY sites-enabled sites-enabled
COPY snippets snippets
COPY templates templates
COPY upstreams.d upstreams.d
COPY init.sh /
RUN ln -sf /dev/stdout /var/log/nginx/error.log
RUN rm -rf /etc/nginx/sites-enabled/default /etc/nginx/conf.d/default.conf
RUN chmod -R 700 /init.sh
LABEL maintainer="Devops"
EXPOSE 80
CMD ["/init.sh", "nginx"]
