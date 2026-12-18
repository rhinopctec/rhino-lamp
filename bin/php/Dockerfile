# syntax=docker/dockerfile:1
# Apache + PHP for Rhino LAMP. Default PHP 8.5 on Debian 13 (trixie).
ARG PHP_VERSION=8.5
FROM php:${PHP_VERSION}-apache-trixie

ARG INSTALL_XDEBUG=false
ENV APACHE_DOCUMENT_ROOT=/var/www/html
# Proxies allowed to set the visitor IP (besides Cloudflare's edge); see apache/remoteip.conf
ENV TRUSTED_PROXIES=172.16.0.0/12

# Extension installer: resolves build deps per PHP version and removes them afterwards
COPY --from=mlocati/php-extension-installer:latest /usr/bin/install-php-extensions /usr/local/bin/

# Built into the official image already: ctype curl dom fileinfo filter hash iconv json
# libxml mbstring openssl pdo pdo_sqlite phar posix readline session simplexml sodium
# sqlite3 tokenizer xml xmlreader xmlwriter zlib (and opcache on PHP 8.5+)
RUN install-php-extensions \
        apcu \
        bcmath \
        calendar \
        exif \
        gd \
        gettext \
        gmp \
        igbinary \
        imagick \
        intl \
        ldap \
        mysqli \
        opcache \
        pcntl \
        pdo_mysql \
        pdo_pgsql \
        pgsql \
        redis \
        soap \
        sockets \
        uuid \
        xsl \
        zip \
        @composer \
 && if [ "$INSTALL_XDEBUG" = "true" ]; then install-php-extensions xdebug; fi

# Runtime tools (composer needs git/unzip; curl is used by the healthcheck)
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl git unzip \
 && rm -rf /var/lib/apt/lists/*

# Production php.ini as the base; overrides live in config/php/php.ini
RUN cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"

# Apache modules and hardening
COPY apache/security.conf /etc/apache2/conf-available/zz-rhino-security.conf
COPY apache/remoteip.conf /etc/apache2/conf-available/zz-rhino-remoteip.conf
COPY apache/cloudflare-ips.txt /etc/apache2/cloudflare-ips.txt
RUN a2enmod rewrite headers ssl proxy proxy_http remoteip expires deflate \
 && a2enconf zz-rhino-security zz-rhino-remoteip \
 && mkdir -p /etc/apache2/ssl

COPY --chmod=0755 healthz.php /opt/rhino/healthz.php
COPY --chmod=0755 rhino-sessions /usr/local/bin/rhino-sessions
WORKDIR /var/www/html
CMD ["sh", "-c", "rhino-sessions; exec apache2-foreground"]
