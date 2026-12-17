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

FROM nginx:1.31.11
RUN <<-EOF
   apt-get update
   apt-get install -y curl dnsutils netcat-openbsd iputils-ping libbrotli-dev libc-ares2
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
RUN chmod -R 700 /init.sh
RUN rm -rf /etc/nginx/sites-enabled/default /etc/nginx/conf.d/default.conf
LABEL maintainer="Devops"
EXPOSE 80
CMD ["/init.sh", "nginx"]
