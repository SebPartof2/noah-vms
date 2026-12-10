# This Dockerfile is used to create the base phpVMS image for Docker in production.
# It is based on https://serversideup.net/open-source/docker-php/.
FROM composer:latest AS vendor

LABEL org.opencontainers.image.description="The official phpVMS image"

COPY composer.json composer.json
COPY composer.lock composer.lock

COPY app/Database app/Database

RUN composer install \
    --ignore-platform-reqs \
    --no-interaction \
    --no-plugins \
    --no-scripts \
    --prefer-dist

# fpm-nginx, not plain fpm: the image serves HTTP on 8080 itself, so a reverse
# proxy (Dokploy's Traefik) can front it without a separate Caddy/nginx container.
# Pinned so a rebuild cannot silently move to a new serversideup major.
FROM serversideup/php:8.3-fpm-nginx-v5.0.2

ARG WWWUSER=1000
ARG WWWGROUP=1000

# Switch to root so we can do root things
USER root

# Install missing extensions with root permissions
RUN install-php-extensions intl bcmath

# Install mariadb client (required for backups)
RUN apt-get update; \
        apt-get upgrade -yqq; \
        apt-get install -yqq --no-install-recommends --show-progress \
        mariadb-client

# Deal with permissions. serversideup's helpers, not usermod/groupmod: the
# fpm-nginx image writes /etc/nginx/nginx.conf at startup, so nginx's own files
# must follow www-data to its new UID/GID or the container exits on boot.
RUN docker-php-serversideup-set-id www-data $WWWUSER:$WWWGROUP \
    && docker-php-serversideup-set-file-permissions --owner $WWWUSER:$WWWGROUP --service fpm-nginx

# Drop back to our unprivileged user
USER www-data

# Copy application files
COPY --chown=www-data:www-data . /var/www/html

COPY --chmod=755 ./resources/docker/run-dump-autoload.sh /etc/entrypoint.d/20-run-dump-autoload.sh

# Copy deps from the composer build stage
COPY --chown=www-data:www-data --from=vendor /app/vendor/ /var/www/html/vendor/
