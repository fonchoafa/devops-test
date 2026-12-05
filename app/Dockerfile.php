# PHP-FPM sidecar. Build: docker build -f app/Dockerfile.php -t php-app app
FROM php:8.3-fpm-alpine

# PDO MySQL driver for Cloud SQL
RUN docker-php-ext-install pdo_mysql \
 && mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"

COPY php/zzz-app.conf /usr/local/etc/php-fpm.d/zzz-app.conf
COPY src/ /var/www/html/

EXPOSE 9000
# php-fpm is the default CMD of the base image