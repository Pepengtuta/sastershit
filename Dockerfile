FROM php:8.4-apache

# Enable Apache mod_rewrite and force mpm_prefork only (prevents AH00534)
RUN rm -f /etc/apache2/mods-enabled/mpm_event.* /etc/apache2/mods-enabled/mpm_worker.* \
    && a2enmod mpm_prefork rewrite \
    && sed -i 's/AllowOverride None/AllowOverride All/g' /etc/apache2/apache2.conf \
    && apache2ctl -t

# Install MySQLi + unzip/git for Composer
RUN apt-get update && apt-get install -y --no-install-recommends unzip \
    && docker-php-ext-install mysqli pdo_mysql \
    && rm -rf /var/lib/apt/lists/*

# PHP upload limits matching config/app_config.php (50M videos)
RUN printf "upload_max_filesize = 64M\npost_max_size = 64M\nmemory_limit = 256M\n" > /usr/local/etc/php/conf.d/custom-limits.ini

# Default PORT=80; Railway overrides $PORT at runtime
ENV PORT=80
RUN sed -i 's/80/${PORT}/g' /etc/apache2/sites-available/000-default.conf /etc/apache2/ports.conf

WORKDIR /var/www/html

# Install Composer dependencies (vlucas/phpdotenv)
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-interaction --optimize-autoloader

# Copy application source
COPY . /var/www/html/
RUN mkdir -p /var/www/html/public/uploads \
    && chown -R www-data:www-data /var/www/html/public/uploads

EXPOSE 80

CMD ["sh", "-c", "rm -f /etc/apache2/mods-enabled/mpm_event.* /etc/apache2/mods-enabled/mpm_worker.* && exec apache2-foreground"]

