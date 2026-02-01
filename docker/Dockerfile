ARG PHP_VERSION
FROM wordpress:php${PHP_VERSION}-apache
ARG PHP_VERSION
ARG IONCUBE_ARCH
ARG EXTRA_EXTENSIONS
# Extensions
ADD https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/
RUN chmod +x /usr/local/bin/install-php-extensions && \
    install-php-extensions bcmath exif gd intl mysqli pdo_mysql zip opcache soap ${EXTRA_EXTENSIONS}
    
# Enable Apache Caching Modules
RUN a2enmod headers expires rewrite
# IonCube
RUN apt-get update && apt-get install -y wget unzip git && rm -rf /var/lib/apt/lists/*
RUN cd /tmp \
    && wget https://downloads.ioncube.com/loader_downloads/ioncube_loaders_lin_${IONCUBE_ARCH}.tar.gz \
    && tar -zxvf ioncube_loaders_lin_${IONCUBE_ARCH}.tar.gz \
    && mkdir -p /usr/local/ioncube \
    && if [ -f "ioncube/ioncube_loader_lin_${PHP_VERSION}.so" ]; then \
        cp ioncube/ioncube_loader_lin_${PHP_VERSION}.so /usr/local/ioncube/; \
        echo "zend_extension = /usr/local/ioncube/ioncube_loader_lin_${PHP_VERSION}.so" > /usr/local/etc/php/conf.d/00-ioncube.ini; \
    else \
        echo "⚠️  IonCube skipped for PHP ${PHP_VERSION}"; \
    fi \
    && rm -rf /tmp/ioncube*
# Config
RUN echo "upload_max_filesize = 512M" > /usr/local/etc/php/conf.d/uploads.ini \
    && echo "post_max_size = 512M" >> /usr/local/etc/php/conf.d/uploads.ini \
    && echo "memory_limit = 512M" >> /usr/local/etc/php/conf.d/uploads.ini
